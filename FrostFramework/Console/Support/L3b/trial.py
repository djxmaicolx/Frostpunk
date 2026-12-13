'Shared controller for the experimental console.'
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

from update import (PACKAGE, PROTECTED, atomic_bytes, bridge_lock, digest, exists,
                    game_closed, json_bytes, mkdir_safe, read_json, regular,
                    require, safe_path, verify_game, write_json)


def load_transport(fw):
    path = safe_path(fw, 'Bridge/frosttransport.py')
    spec = importlib.util.spec_from_file_location('frosttransport', path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def valid_run(fw, state):
    require(state.get('framework') == str(fw), 'Journal belongs to another installation')
    run = Path(state['run_dir'])
    require(run.parent == fw / 'Runtime/L3b/Runs' and run.is_dir() and
            run.resolve() == run and not run.is_symlink(), 'Unexpected evidence directory')
    return run


def restore_options(fw, state):
    run = valid_run(fw, state)
    saved = run / 'Options.before.lua'
    path = safe_path(fw, 'Bootstrap/options.lua')
    require(regular(saved) and digest(saved) == state['options_before_sha256'],
            'Options backup has changed')
    require(regular(path), 'Current options file is not a regular file')
    current = digest(path)
    if current == state['options_before_sha256']:
        state['options_restored'] = True
        return
    require(current == state['options_trial_sha256'],
            'Another operation changed the options. Both versions have been kept for review.')
    atomic_bytes(path, saved.read_bytes(), state['options_mode'])
    require(digest(path) == state['options_before_sha256'], 'Could not restore the options')
    state['options_restored'] = True


def retire_descriptor(fw, state):
    run = valid_run(fw, state)
    active = safe_path(fw, 'Runtime/L3b/active.json')
    if not exists(active):
        return
    descriptor = read_json(active)
    require(descriptor.get('run') == state['run'] and
            Path(descriptor.get('log_path', '')) == run / 'Frames.log',
            'Keeping the descriptor from a different test.')
    require(not exists(fw / 'Bridge/pending.flag'), 'A pending request prevents removal of the descriptor')
    preserved = run / 'Descriptor.retired.json'
    if exists(preserved):
        require(regular(preserved) and preserved.read_bytes() == active.read_bytes(),
                'Archived descriptor differs')
    else:
        atomic_bytes(preserved, active.read_bytes())
    active.unlink()
    state['descriptor_retired'] = True


def lua_config(config):


    def quoted(value):
        return '"' + ''.join('\\%03d' % b for b in str(value).encode('utf-8')) + '"'
    return '{' + ','.join(k + '=' + quoted(v) for k, v in sorted(config.items())) + '}'


def read_frames(module, path, run_id):
    require(regular(path) and path.stat().st_size <= 16 * 1024 * 1024, 'Missing or oversized log')
    decoder = module.FrameDecoder(run=run_id)
    decoder.feed(path.read_bytes())
    require(decoder.error is None, 'Invalid native stream · ' + str(decoder.error))
    require(not decoder.partial, 'Frame still incomplete')
    return decoder.records


def check_registration(module, frames_path, config, run_id):
    records = read_frames(module, frames_path, run_id)
    require(records and records[0].event == 'REGISTERED', 'Missing initial REGISTERED event')
    first = records[0]
    for field in ('pid', 'process_start', 'image_sha256', 'build_id'):
        require(first.fields[field] == config[field], 'Registration identity mismatch · ' + field)
    attached = [r for r in records if r.event == 'ATTACHED' and r.channel == 'PROTOCOL']
    require(len(attached) == 1, 'Expected one Bridge connection')
    session = attached[0].session
    require(str(uuid.UUID(session)).upper() == session, 'Invalid session')
    ready = [r for r in records if r.event == 'READY' and r.channel == 'PROTOCOL' and
             r.session == session and r.origin.startswith('STARTUP:')]
    require(len(ready) == 1, 'No verified startup READY event was captured')
    require(attached[0].fields['startup_coverage'] == 'COMPLETE', 'Incomplete startup capture')
    return session, records


def run_trial(fw, app, support, bundle, lib, game_hashes, config_hash, *, interactive=None):
    'Run a single check with no gameplay, forced exits or automatic retries.'
    module = load_transport(fw)
    client = runpy.run_path(str(fw / 'Bridge/frostcmd'))
    runs = mkdir_safe(fw, 'Runtime/L3b/Runs')
    run_id = str(uuid.uuid4()).upper()
    run = runs / run_id
    run.mkdir(mode=0o700)
    run = run.resolve()
    run_lib = run / 'libFrostLogger.dylib'
    shutil.copy2(lib, run_lib)
    require(digest(run_lib) == digest(lib), 'Library changed during copying')
    options = safe_path(fw, 'Bootstrap/options.lua')
    require(regular(options) and digest(options) in bundle['options_baselines'],
            'Missing, unsafe or unrecognized options')
    before_options = options.read_bytes()

    trial_options = b'-- B7-L3b experimental trial; restored by update.py.\nFFBootstrapOptions = { bridge = true, native_logger = true }\n'
    atomic_bytes(run / 'Options.before.lua', before_options)
    script = run / 'Registration.lua'
    atomic_bytes(script, b'-- Configuration is completed before trigger.\n')
    state = {'schema': 1, 'framework': str(fw), 'build_id': bundle['build_id'],
             'run': run_id, 'run_dir': str(run), 'status': 'PREPARING', 'checks': [],
             'options_before_sha256': digest(options),
             'options_trial_sha256': __import__('hashlib').sha256(trial_options).hexdigest(),
             'options_mode': options.stat().st_mode & 0o777,
             'mode': 'CONSOLE' if interactive is not None else 'NOMINAL_TEST',
             'dylib_sha256': digest(run_lib), 'game_before': game_hashes,
             'config_before': config_hash, 'options_restored': False}
    journal = fw / 'Runtime/L3b/TrialState.json'
    write_json(journal, state)
    p = None
    success = False
    descriptor_path = fw / 'Runtime/L3b/active.json'
    frames_path = run / 'Frames.log'
    diag_path = run / 'Native.log'
    trigger = run / 'execute.flag'
    try:
        with bridge_lock(fw):
            game_closed()
            require(not exists(fw / 'Bridge/pending.flag') and not exists(descriptor_path),
                    'Unexpected request or descriptor before launch')
            require(digest(options) == state['options_before_sha256'], 'Options changed before the test')
            atomic_bytes(options, trial_options, state['options_mode'])
        env = {k:v for k,v in os.environ.items() if not k.startswith('DYLD_') and
               not k.startswith('FF_L3B_') and k != 'FF_NATIVE_DESCRIPTOR'}
        env.update(DYLD_INSERT_LIBRARIES=str(run_lib), FF_L3B_LOG=str(frames_path),
                   FF_L3B_DIAGNOSTIC=str(diag_path), FF_L3B_SCRIPT=str(script), FF_L3B_TRIGGER=str(trigger))
        with (run / 'GameOutput.log').open('xb') as output:
            p = subprocess.Popen([str(app / 'Contents/MacOS/Frostpunk')], cwd=str(app.parent),
                                 env=env, stdout=output, stderr=subprocess.STDOUT,
                                 start_new_session=interactive is not None)
        state.update(pid=p.pid, status='WAITING_MENU')
        write_json(journal, state)
        print('\nEvidence ·', run, flush=True)
        print('Frostpunk started for this test without -devconsole or LLDB.', flush=True)
        input('When the main menu appears, return here and press Enter. Stay at the menu · ')
        require(p.poll() is None, 'The game closed before registration')
        require(regular(diag_path), 'No diagnostics from the library')
        diag = diag_path.read_text(encoding='utf-8', errors='replace')
        require(f'PID={p.pid}' in diag.splitlines() and 'MAIN QUEUE SERVICED' in diag,
                'Constructor or main queue not observed. Keep Native.log')
        identity = client['live_identity']()
        require(identity[0] == str(p.pid), 'The PID differs from the process that was started')
        config = {'run': run_id, 'pid': str(p.pid), 'process_start': identity[1],
                  'image_sha256': PROTECTED['Contents/MacOS/Frostpunk'],
                  'build_id': bundle['build_id'], 'profile': 'NATIVE'}
        template = (fw / 'Native/Registration.lua').read_text(encoding='utf-8')
        require(template.count('__FF_CONFIG__') == 1, 'Unrecognized registration template')
        atomic_bytes(script, template.replace('__FF_CONFIG__', lua_config(config)).encode('utf-8'))
        state.update(status='REGISTERING', process_start=identity[1], registration_sha256=digest(script))
        write_json(journal, state)
        fd = os.open(trigger, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        os.close(fd)
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            require(p.poll() is None, 'The game closed during registration')
            diag = diag_path.read_text(encoding='utf-8', errors='replace')
            if '=== FROSTLOGGER L3B REGISTERED ===' in diag:
                break
            require(not any(s in diag for s in ('ABORT:', 'REGISTRATION FAILED', 'TRIGGER TIMEOUT')),
                    'Native registration rejected. Check Native.log')
            time.sleep(0.25)
        else:
            raise RuntimeError('Registration timed out after 30 seconds')
        require('LUA STACK RESTORED' in diag, 'Could not verify stack restoration after registration')
        require(client['live_identity']() == identity, 'Process changed during registration')
        session, records = check_registration(module, frames_path, config, run_id)
        state.update(status='RUNNING_CHECKS', session=session)
        state['checks'].append({'name': 'registration_and_startup_ready', 'status': 'PASS',
                                'frames': len(records), 'scope': 'original event deferred to native registration'})
        descriptor = {'schema': 1, 'native': True, 'run': run_id, 'pid': p.pid,
                      'process_start': config['process_start'],
                      'image_sha256': config['image_sha256'], 'build_id': bundle['build_id'],
                      'log_path': str(frames_path)}
        with bridge_lock(fw):
            require(not exists(descriptor_path) and not exists(fw / 'Bridge/pending.flag'),
                    'Channel busy before publishing the descriptor')
            atomic_bytes(descriptor_path, json_bytes(descriptor))
        write_json(run / 'Descriptor.json', descriptor)
        write_json(journal, state)

        if interactive is not None:
            state['status'] = 'CONSOLE_ACTIVE'
            write_json(journal, state)
            outcome = interactive(framework=fw, app=app, process=p, descriptor=descriptor_path,
                                  run=run, state=state)
            require(isinstance(outcome, dict), 'Invalid console session result')
            state['console'] = outcome
            success = bool(outcome.get('cleanup_safe')) and not exists(fw / 'Bridge/pending.flag')
            state['status'] = 'CONSOLE_CLOSED' if success else 'CONSOLE_REVIEW_REQUIRED'
            return 0 if success else 2

        command_env = dict(os.environ, FF_NATIVE_DESCRIPTOR=str(descriptor_path), PYTHONDONTWRITEBYTECODE='1')

        cases = [
            ('hello', 'frostctl', 'hello', 0),
            ('success_output', 'frostcmd', 'print("L3B_OUTPUT_OK", nil, 7, nil)', 0),
            ('compile_error', 'frostcmd', 'local =', 1),
            ('runtime_multiline_error', 'frostcmd', 'error("L3B_EXPECTED_" .. string.rep("X",320) .. "\\nSECOND_LINE",0)', 1),
            ('output_not_protocol', 'frostcmd', 'print("[FFBRIDGE] ACK ' + session + ' 00000000-0000-0000-0000-000000000001"); print("L3B_LINE1\\nL3B_LINE2")', 0),
            ('more_than_32_events', 'frostcmd', 'for i=1,33 do print("L3B_EVENT",i) end', 0),
            ('stop_restoration', 'frostctl', 'stop', 0),
        ]
        for name, tool, arg, expected_rc in cases:
            require(p.poll() is None and client['live_identity']() == identity,
                    'Process changed before ' + name)
            start_count = len(read_frames(module, frames_path, run_id))
            command = [sys.executable, str(fw / 'Bridge' / tool), '--native-descriptor', str(descriptor_path), arg]
            started = time.monotonic()
            result = subprocess.run(command, env=command_env, capture_output=True, timeout=60)
            (run / (name + '.stdout.txt')).write_bytes(result.stdout)
            (run / (name + '.stderr.txt')).write_bytes(result.stderr)
            item = {'name': name, 'expected_exit': expected_rc, 'exit': result.returncode,
                    'seconds': round(time.monotonic() - started, 4), 'status': 'PENDING'}
            state['checks'].append(item)
            write_json(journal, state)
            require(result.returncode == expected_rc,
                    name + ' failed. Check stdout and stderr. The command will not run again.')
            require(not exists(fw / 'Bridge/pending.flag'), name + ' left an unresolved request')
            new = read_frames(module, frames_path, run_id)[start_count:]
            if name == 'success_output':
                require(any(r.channel == 'OUTPUT' and r.body == b'L3B_OUTPUT_OK\tnil\t7\tnil' for r in new),
                        'Output or nil argument count was lost')
            elif name == 'compile_error':
                require(any(r.event == 'ERROR' and r.phase == 'COMPILE' for r in new), 'Missing build step')
            elif name == 'runtime_multiline_error':
                expected = b'L3B_EXPECTED_' + b'X' * 320 + b'\nSECOND_LINE'
                require(any(r.event == 'ERROR' and r.phase == 'EXECUTE' and r.body == expected for r in new),
                        'Long or multiline error mismatch')
            elif name == 'output_not_protocol':
                require(any(r.channel == 'OUTPUT' and r.body.startswith(b'[FFBRIDGE] ACK ') for r in new) and
                        any(r.channel == 'OUTPUT' and r.body == b'L3B_LINE1\nL3B_LINE2' for r in new),
                        'Simulated or multiline output was lost')
            elif name == 'more_than_32_events':
                require(len([r for r in new if r.channel == 'OUTPUT' and r.body.startswith(b'L3B_EVENT\t')]) == 33,
                        'Fewer than 33 small events received')
            elif name == 'stop_restoration':
                require(any(r.event == 'ACK' and r.phase == 'STOP' and r.fields.get('restored') == '1' for r in new) and
                        any(r.event == 'STOPPED' and r.fields.get('cause') == 'request' and
                            r.fields.get('restored') == '1' for r in new), 'Removal unconfirmed after STOP')
            item['status'] = 'PASS'
            write_json(journal, state)
            print('PASS:', name, flush=True)
        success = True
        state['status'] = 'PASS'
        print('\nL3b r1 test complete. Quit Frostpunk from the menu.', flush=True)
        return 0
    except BaseException as error:
        state['status'] = 'FAILED'
        state['error'] = str(error)
        if exists(fw / 'Bridge/pending.flag'):
            state['pending_preserved'] = True
        raise
    finally:


        cleanup_errors = []
        for operation in (lambda: restore_options(fw, state),
                          lambda: retire_descriptor(fw, state) if success else None):
            try:
                operation()
            except Exception as error:
                cleanup_errors.append(str(error))
        try:
            after = verify_game(app)
            state['game_after'] = after
            state['game_hashes_unchanged'] = after == game_hashes
            state['config_unchanged'] = digest(support / 'config.bin') == config_hash
            require(state['game_hashes_unchanged'] and state['config_unchanged'], 'Protected files changed')
        except Exception as error:
            cleanup_errors.append(str(error))
        if cleanup_errors:
            state['cleanup_errors'] = cleanup_errors
            state['status'] = 'RECOVERY_REQUIRED'
        state['process_still_running'] = bool(p is not None and p.poll() is None)
        write_json(journal, state)
        write_json(run / 'Result.json', state)
        provisional = interactive is not None and state['process_still_running']
        state['evidence_snapshot_scope'] = 'LIVE_PROVISIONAL' if provisional else 'POST_EXIT' if interactive is not None else 'CONTROLLER_END'
        archive = run.parent / (run.name + ('-Live-Provisional-Evidence' if provisional else '-Evidence'))


        state['evidence_zip'] = str(archive) + '.zip'
        write_json(journal, state)
        write_json(run / 'Result.json', state)
        if interactive is None:
            shutil.make_archive(str(archive), 'zip', root_dir=run.parent, base_dir=run.name)
        else:


            import zipfile
            names = ('Result.json', 'Native.log', 'Frames.log', 'Descriptor.json',
                     'Descriptor.retired.json', 'Options.before.lua', 'ConsoleSession.json',
                     'ConsoleUI.log', 'ConsoleBuild.json', 'OverlayBuild.log', 'PanelRequests.log')
            with zipfile.ZipFile(str(archive) + '.zip', 'w', compression=zipfile.ZIP_DEFLATED) as z:
                for name in names:
                    path = run / name
                    if regular(path):
                        z.write(path, run.name + '/' + name)
        print('Report ·', run / 'Result.json', flush=True)
        print('Provisional ZIP while the game was running ·' if provisional else 'ZIP for sharing ·', str(archive) + '.zip', flush=True)
        if cleanup_errors:
            raise RuntimeError('Test requires review · ' + '; '.join(cleanup_errors))
