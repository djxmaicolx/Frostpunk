#!/usr/bin/env python3
'Development session with the game console and FrostShell.'
from __future__ import annotations

import argparse
import contextlib
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import stat
import subprocess
import sys
import time
import uuid

sys.dont_write_bytecode = True
import activation as act

HERE = Path(__file__).resolve().parent
RUNTIME = 'Runtime/Developer/AutoDevConsole'
sys.path.insert(0,str(HERE.parent/'AppEntry'))
import universal_log


def finish_log(reader, output):
    framework = HERE.parents[1]
    if (framework/'Logs/Diagnostics.flag').is_file():
        return act.make_archive(reader, output)
    return framework/'Logs/FrostFramework.log'



def components():
    session, reader, codec, terminal, baseline = act.load_support()
    install = act.load_module('ff_developer_install_support', HERE / 'Support/InstallSupport.py')
    return session, reader, codec, terminal, baseline, install


def verify_backend(framework, install):
    reference = act.read_json_bytes((HERE / 'BackendReference.json').read_bytes())
    entries = reference.get('files')
    act.require(reference.get('schema') == 1 and isinstance(entries, dict) and len(entries) == 9,
                'Incompatible framework reference.')
    for relative, expected in entries.items():
        path = install.safe_path(framework, relative)
        act.require(install.regular(path) and install.digest(path) == expected['sha256'] and
                    stat.S_IMODE(path.stat().st_mode) == expected['mode'],
                    'Framework source differs from the reference · ' + relative)
    return reference


def private_directory(install, framework, relative):
    path = install.mkdir_safe(framework, relative)
    metadata = path.stat()
    act.require(path.resolve() == path and metadata.st_uid == os.geteuid() and
                stat.S_IMODE(metadata.st_mode) == 0o700,
                'Developer directory must be private (0700) · ' + str(path))
    return path


@contextlib.contextmanager
def startup_lock(install, framework):
    directory = private_directory(install, framework, RUNTIME)
    path = install.safe_path(framework, RUNTIME + '/session.lock')
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        metadata = os.fstat(fd)
        act.require(stat.S_ISREG(metadata.st_mode) and metadata.st_uid == os.geteuid() and
                    metadata.st_nlink == 1 and stat.S_IMODE(metadata.st_mode) == 0o600,
                    'Incompatible session lock.')
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError('A development session is already running.') from error
        yield directory
    finally:
        os.close(fd)


def new_run(install, reader, framework, mode):
    runs = private_directory(install, framework, RUNTIME + '/Runs')
    output = runs / str(uuid.uuid4()).upper()
    output.mkdir(mode=0o700)
    reader.write_json(output / 'Package.json', {
        'version': act.VERSION, 'mode': mode,
        'manifest_sha256': reader.sha((HERE / 'Manifest.json').read_bytes()),
        'host_sha256': reader.sha(Path(__file__).read_bytes()),
        'activation_support_sha256': reader.sha((HERE / 'activation.py').read_bytes())})
    return output


@contextlib.contextmanager
def client_environment(environment):

    before = dict(os.environ)
    try:
        os.environ.clear()
        os.environ.update(environment)
        yield
    finally:
        os.environ.clear()
        os.environ.update(before)


def bridge_client(framework):

    return runpy.run_path(str(framework / 'Bridge/frostcmd'))


def bridge_ready(framework, expected_pid=None):
    client = bridge_client(framework)
    pid, started = client['live_identity']()
    act.require(expected_pid is None or int(pid) == expected_pid,
                'FrostBridge belongs to a different process.')
    session = client['get_session']()
    act.require(client['live_identity']() == (pid, started), 'Process changed during connection.')
    return client, {'pid': int(pid), 'process_start': started, 'session': session,
                    'transport': 'EXISTING_HTML_CLIENT'}


def capture_mailbox(framework, reader, output, label):
    'Back up mailbox contents without evaluating them.'
    act.require(label in {'Before', 'Blocked'}, 'Invalid mailbox label.')
    bridge = framework / 'Bridge'
    act.require(framework.resolve() == framework and bridge.resolve() == bridge,
                'Bridge path is a symbolic link.')
    record = {'schema': 1, 'label': label, 'files': {}, 'lua_evaluated': False}
    for name in ('request.lua', 'pending.flag'):
        path = bridge / name
        try:
            if not os.path.lexists(path):
                record['files'][name] = {'status': 'ABSENT'}
                continue
            metadata = path.lstat()
            act.require(stat.S_ISREG(metadata.st_mode) and metadata.st_uid == os.geteuid()
                        and metadata.st_nlink == 1,
                        'Mailbox must be a regular file owned by you and free of links · ' + name)
            snapshot, raw = reader.read_file(path, keep=True, limit=reader.MAX_SMALL)
            act.require(snapshot['before'] == reader.metadata(metadata),
                        'Mailbox changed before backup · ' + name)
            backup = output / ('Mailbox.' + label + '.' + name)


            fd = os.open(backup, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(fd, 'wb') as stream:
                stream.write(raw)
                stream.flush()
                os.fsync(stream.fileno())
            saved, saved_raw = reader.read_file(backup, keep=True, limit=reader.MAX_SMALL)
            act.require(saved_raw == raw and saved['sha256'] == snapshot['sha256'],
                        'Mailbox copy mismatch · ' + name)
            record['files'][name] = {'status': 'PRESERVED', 'snapshot': snapshot,
                                      'uid': metadata.st_uid, 'nlink': metadata.st_nlink,
                                      'backup': backup.name}
        except (OSError, ValueError, RuntimeError) as error:
            record['files'][name] = {'status': 'UNAVAILABLE', 'error': str(error)}
    reader.write_json(output / ('Mailbox.' + label + '.json'), record)
    return record


def prepare_mailbox(framework, session, reader, install, output, environment):
    'Prepare the HTML client with the game closed and the Bridge lock held.\n    '
    session.game_closed(environment)
    session.verify_inactive_framework(framework)
    captured = capture_mailbox(framework, reader, output, 'Before')
    request = captured['files']['request.lua']
    flag = captured['files']['pending.flag']
    act.require(flag['status'] == 'ABSENT', 'Keeping pending.flag. Mailbox setup skipped.')
    act.require(request['status'] in {'ABSENT', 'PRESERVED'},
                'Could not preserve request.lua. Mailbox setup skipped.')
    result = {'schema': 1, 'status': 'UNCHANGED', 'classification': 'ABSENT',
              'request_replaced': False, 'replacement_attempted': False,
              'pending_modified': False, 'lua_evaluated': False,
              'snapshot_file': 'Mailbox.Before.json'}
    record_path = output / 'Mailbox.Prepare.json'
    act.require(not os.path.lexists(record_path), 'Mailbox setup report already exists.')
    if request['status'] == 'ABSENT':
        install.write_json(record_path, result)
        return result
    backup = output / request['backup']
    saved, raw = reader.read_file(backup, keep=True, limit=reader.MAX_SMALL)
    act.require(saved['sha256'] == request['snapshot']['sha256'], 'Mailbox backup changed.')
    try:
        text = raw.decode('ascii')
        if text.strip() == '-- Waiting for request':
            result['classification'] = 'HTML_IDLE'
        else:
            transport = runpy.run_path(str(framework / 'Bridge/frosttransport.py'))
            info = transport['parse_request'](text)
            result['classification'] = 'CANONICAL_' + info['action'].upper()
            result['envelope_identity'] = info
    except (UnicodeError, ValueError, RuntimeError) as error:
        result.update(classification='UNRECOGNIZED_DATA', parser_error=str(error))
    if result['classification'] in {'HTML_IDLE', 'CANONICAL_CODE', 'CANONICAL_STOP'}:
        install.write_json(record_path, result)
        return result



    result.update(status='BACKUP_VERIFIED', backup=request['backup'],
                  before_sha256=request['snapshot']['sha256'])
    install.write_json(record_path, result)
    path = install.safe_path(framework, 'Bridge/request.lua')
    try:
        session.game_closed(environment)
        session.verify_inactive_framework(framework)
        now = path.lstat()
        act.require(now.st_uid == request['uid'] and now.st_nlink == request['nlink'],
                    'Mailbox ownership changed. Mailbox preserved.')
        current, current_raw = reader.read_file(path, keep=True, limit=reader.MAX_SMALL)
        act.require(current == request['snapshot'] and current_raw == raw,
                    'Mailbox changed after backup. Mailbox preserved.')
        saved, saved_raw = reader.read_file(backup, keep=True, limit=reader.MAX_SMALL)
        act.require(saved_raw == raw and saved['sha256'] == request['snapshot']['sha256'],
                    'Backup changed. Mailbox preserved.')
        session.game_closed(environment)
        session.verify_inactive_framework(framework)
        idle = b'-- Waiting for request\n'
        result.update(status='REPLACEMENT_STARTING', replacement_attempted=True,
                      request_replaced=None)
        install.write_json(record_path, result)
        install.atomic_bytes(path, idle, request['snapshot']['before']['mode'])
        result['request_replaced'] = True
        after, after_raw = reader.read_file(path, keep=True, limit=reader.MAX_SMALL)
        act.require(after_raw == idle and after['before']['mode'] == request['snapshot']['before']['mode'],
                    'Could not verify the prepared mailbox.')
        result.update(status='PREPARED_FOR_HTML',
                      after_sha256=after['sha256'])
        print('Mailbox ready for FrostShell. Previous contents saved.', flush=True)
        return result
    except (OSError, ValueError, RuntimeError) as error:
        result.update(status='BLOCKED', error=str(error))
        raise
    finally:
        install.write_json(record_path, result)


PROBE_GRACE = 20


def probe_mailbox(framework, reader, client, session, request, token):

    code = client['lua_string']('print("' + token + '")')
    expected = {
        'pending.flag': f'{session} {request}\n',
        'request.lua': ('FFBridgeV01Request = {\n'
                        f'    session = "{session}",\n    id = "{request}",\n'
                        f'    code = {code}\n}}\n')}
    snapshots = {}
    for name, text in expected.items():
        path = framework / 'Bridge' / name
        meta = path.lstat()
        act.require(path.resolve() == path and stat.S_ISREG(meta.st_mode) and meta.st_nlink == 1
                    and meta.st_uid == os.geteuid() and stat.S_IMODE(meta.st_mode) == 0o600,
                    'Unsafe probe mailbox.')
        snapshot, raw = reader.read_file(path, keep=True, limit=1024)
        act.require(snapshot['before'] == reader.metadata(meta) and raw == text.encode('ascii'),
                    'Probe mailbox mismatch.')
        snapshots[name] = snapshot
    return snapshots


def confirmed_probe(lines, session, request, token):

    events = [line for line in lines if line == token or
              (line.startswith('[FFBRIDGE] ') and
               (line.startswith('[FFBRIDGE] READY ') or request in line))]
    return events == [f'[FFBRIDGE] READY {session}', f'[FFBRIDGE] BEGIN {session} {request}',
                      token, f'[FFBRIDGE] ACK {session} {request}']


def wait_late_probe(framework, reader, client, identity, request, token):

    session = identity['session']
    expected = (str(identity['pid']), identity['process_start'])
    support = act.load_support()[0]
    with support.bridge_guard(framework):
        original = probe_mailbox(framework, reader, client, session, request, token)
        deadline = time.monotonic() + PROBE_GRACE
        while True:
            act.require(client['live_identity']() == expected, 'Process changed during probe.')
            lines = client['read_log']()
            if client['get_response'](lines, session, request) is not None:
                act.require(confirmed_probe(lines, session, request, token) and
                            client['live_identity']() == expected and
                            original == probe_mailbox(framework, reader, client, session, request, token),
                            'Late probe confirmation mismatch.')
                client['reconcile_signal'](session, lines)
                universal_log.event(framework, 'Bridge', 'Late probe confirmed without replay · ' + request)
                return True
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.5)


def archived_probe_lines(path, reader, digest, token):

    lines = []
    checksum = hashlib.sha256()
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, 'rb') as stream:
        meta = os.fstat(fd)
        act.require(stat.S_ISREG(meta.st_mode) and meta.st_size <= act.LOG_LIMIT and
                    meta.st_nlink == 1 and meta.st_uid == os.geteuid(), 'Invalid probe log.')
        while True:
            raw = stream.readline(act.LOG_BLOCK + 1)
            if not raw:
                break
            act.require(len(raw) <= act.LOG_BLOCK and stream.tell() <= meta.st_size, 'Invalid probe log size.')
            checksum.update(raw)
            if b'FFBRIDGE' in raw or b'FROST DEVELOPER' in raw:
                lines.extend(line for line in act.parse_log(raw.decode('utf-8'))
                             if line == token or line.startswith('[FFBRIDGE] '))
                act.require(len(lines) <= 1024, 'Ambiguous probe log.')
        act.require(reader.metadata(meta) == reader.metadata(path.lstat()) and checksum.hexdigest() == digest,
                    'Probe log changed.')
    return lines


def recover_closed_probe(framework, support, reader, install, environment):

    flag = framework / 'Bridge/pending.flag'
    if not os.path.lexists(flag):
        return
    try:
        with support.bridge_guard(framework):
            support.game_closed(environment)
            verify_backend(framework, install)
            for name in ('L3b/active.json', 'Console/active.json', 'L3b/TrialState.json'):
                act.require(not os.path.lexists(framework / 'Runtime' / name), 'Native session retained.')
            client = bridge_client(framework)
            session, request = reader.read_file(flag, keep=True, limit=128)[1].decode('ascii').split()
            act.require(all(str(uuid.UUID(v)).upper() == v for v in (session, request)), 'Invalid probe ID.')
            runs = framework / RUNTIME / 'Runs'
            matches = []
            for folder in runs.iterdir():
                if not re.fullmatch(r'[A-F0-9-]{36}', folder.name) or folder.resolve() != folder:
                    continue
                receipt = folder / 'Connection.stdout.txt'
                if receipt.is_file() and not receipt.is_symlink() and receipt.stat().st_size <= 1024:
                    text = reader.read_file(receipt, keep=True, limit=1024)[1].splitlines()
                    if text[:2] == [b'[frostcmd] Request: ' + request.encode(), b'[frostcmd] TIMEOUT']:
                        matches.append(folder)
            act.require(len(matches) == 1, 'No unique startup timeout receipt.')
            folder = matches[0]
            token = 'FROST DEVELOPER ' + folder.name[:8]
            probe = act.read_private_json(reader, folder / 'Connection.json')[1]
            result = act.read_private_json(reader, folder / 'Result.json')[1]
            log = result['console_output']
            act.require(str(uuid.UUID(folder.name)).upper() == result['run'] == folder.name and
                        result['evidence_scope'] == 'POST_EXIT' and result['process_still_running'] is False and
                        result['bridge'] == probe['identity'] and result['bridge']['session'] == session and
                        probe['status'] == 'UNVERIFIED' and probe['returncode'] == 3 and
                        probe['code'] == 'print("' + token + '")' and probe['expected_output'] == token and
                        log['assessment']['status'] == 'FRESH_EXACT_OUTPUT_OBSERVED' and
                        log['assessment']['expected_output'] == token, 'Probe evidence mismatch.')
            original = probe_mailbox(framework, reader, client, session, request, token)
            for name, snapshot in original.items():
                backup = folder / ('Mailbox.Blocked.' + name)
                act.require(reader.read_file(backup, limit=1024)[0]['sha256'] == snapshot['sha256'] and
                            probe['mailbox']['files'][name]['snapshot'] == snapshot, 'Probe backup mismatch.')
            lines = archived_probe_lines(folder / 'ConsoleOutput.After.html', reader,
                                         log['after']['file']['sha256'], token)
            support.game_closed(environment)
            act.require(confirmed_probe(lines, session, request, token) and
                        original == probe_mailbox(framework, reader, client, session, request, token),
                        'Late probe not confirmed.')
            client['reconcile_signal'](session, lines)
            universal_log.event(framework, 'Bridge', 'Closed probe confirmed without replay · ' + request)
    except (OSError, ValueError, RuntimeError, TypeError, KeyError, subprocess.SubprocessError) as error:

        universal_log.event(framework, 'Bridge', 'Pending request retained · ' + str(error), 'WARN')


def connection_probe(framework, reader, output, environment, client, identity):
    'Check the connection with one print request and no retries.'
    token = 'FROST DEVELOPER ' + output.name.split('-')[0]
    code = 'print("' + token + '")'
    act.require(client['live_identity']() == (str(identity['pid']), identity['process_start']),
                'Process changed before the connection check.')
    command = [sys.executable, str(framework / 'Bridge/frostcmd'), '--', code]
    record = {'command': command, 'code': code, 'expected_output': token,
              'attempts': 1, 'automatic_retries': False, 'identity': identity, 'status': 'PENDING'}
    try:
        result = subprocess.run(command, capture_output=True, timeout=30, env=environment)
        reader.write_bytes(output / 'Connection.stdout.txt', result.stdout)
        reader.write_bytes(output / 'Connection.stderr.txt', result.stderr)
        record['returncode'] = result.returncode
        text = result.stdout.decode('utf-8', 'replace')
        if text:
            print(text, end='' if text.endswith('\n') else '\n', flush=True)
        requests = re.findall(r'^\[frostcmd\] Request: ([A-F0-9-]{36})$', text, flags=re.M)
        if not requests and '[frostcmd] ERROR: Unknown request contents; preserve for inspection' in text:
            record['failure_phase'] = 'BEFORE_PUBLICATION_UNKNOWN_MAILBOX'
            raise RuntimeError('FrostShell rejected request.lua before sending. Mailbox saved in the report.')
        if result.returncode == 3 and len(requests) == 1 and '[frostcmd] TIMEOUT' in text.splitlines():
            request = requests[0]
            act.require(str(uuid.UUID(request)).upper() == request, 'Invalid probe ID.')
            if wait_late_probe(framework, reader, client, identity, request, token):
                record.update(status='ACK_AND_EXACT_OUTPUT', request=request, verified=True, late_ack=True)
                return record
        act.require(result.returncode == 0 and len(requests) == 1,
                    'FrostShell could not verify the connection. Request kept without replay.')
        request = requests[0]
        act.require(str(uuid.UUID(request)).upper() == request, 'Invalid request identity.')
        response = client['get_response'](client['read_log'](), identity['session'], request)
        act.require(response is not None and response[0] == 0 and token in response[1],
                    'Connection check did not return the expected output.')
        record.update(status='ACK_AND_EXACT_OUTPUT', request=request, verified=True)
        return record
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        record.update(status='UNVERIFIED', verified=False, error=str(error))
        try:
            record['mailbox'] = capture_mailbox(framework, reader, output, 'Blocked')
        except (OSError, ValueError, RuntimeError) as capture_error:
            record['mailbox_capture_error'] = str(capture_error)
        raise
    finally:
        reader.write_json(output / 'Connection.json', record)


def existing_shell(framework, terminal, should_stop, environment):
    'Use the existing FrostShell with delegated input.'
    path = framework / 'Bridge/frostshell'
    with client_environment(environment):
        namespace = runpy.run_path(str(path))
        entry = namespace['main']
        scope = entry.__globals__
        sentinel = object()
        previous_input = scope.get('input', sentinel)
        previous_argv = sys.argv
        scope['input'] = terminal.CooperativeInput(should_stop=should_stop)
        sys.argv = [str(path)]
        try:
            return entry()
        except terminal.SessionEnded:
            print('\nFrostpunk closed. FrostShell disconnected.', flush=True)
            return 0
        finally:
            sys.argv = previous_argv
            if previous_input is sentinel:
                scope.pop('input', None)
            else:
                scope['input'] = previous_input


def finish_output(reader, output, state, before_html_summary):
    source = act.console_output_path()
    if state['evidence_scope'] != 'POST_EXIT':
        state['console_output']['assessment'] = {'status': 'NOT_CAPTURED_' + state['evidence_scope'],
                                                 'fresh': False, 'exact_output_line_observed': False}
        return
    try:
        after, summary = act.capture_console_output(reader, output, 'After', source)
        collected = datetime.now().astimezone().isoformat()
        state['console_output'].update(after=after, collected_local=collected)
        state['console_output']['assessment'] = act.assess_console_output(
            state['console_output'].get('before', {'status': 'UNAVAILABLE'}), before_html_summary,
            after, summary, state.get('process_launch_local'), collected,
            'FROST DEVELOPER ' + output.name.split('-')[0])
    except (OSError, ValueError) as error:
        state['console_output']['assessment'] = {'status': 'UNAVAILABLE', 'fresh': False,
                                                 'exact_output_line_observed': False, 'error': str(error)}
        state['errors'].append('Post-session record · ' + str(error))


def run_start(session, reader, codec, terminal, baseline, install, game, output, environment):
    state = {'schema': 1, 'kind': 'FROSTFRAMEWORK_DEVELOPER_SESSION', 'version': act.VERSION,
             'profile': 'DEVELOPER', 'run': output.name, 'status': 'PREPARING', 'game_started': False,
             'started_utc': datetime.now(timezone.utc).isoformat(), 'errors': [],
             'game_writes_by_controller': False, 'framework_source_writes_by_controller': False,
             'config_writes_by_controller': False, 'external_panel_created': False,
             'native_observer_finished': False, 'console_output': {'source': str(act.console_output_path())}}
    process, context, log, before_html_summary = None, None, None, None
    try:
        context = session.preflight(reader, codec, baseline, game, output, environment,
                                    allow_developer_output=True)
        app, framework, config, executable, sdl, before = context


        with session.bridge_guard(framework):
            verify_backend(framework, install)
            session.verify_inactive_framework(framework)
            state['mailbox_preparation'] = prepare_mailbox(
                framework, session, reader, install, output, environment)
            library = act.build_native(reader, output, environment, sdl)
            session.game_closed(environment)
            session.verify_inactive_framework(framework)
            prior, before_html_summary = act.capture_console_output(
                reader, output, 'Before', act.console_output_path())
            state['console_output']['before'] = prior
        state['bridge_preparation_lock_released'] = True
        env = dict(environment, LC_ALL='C', LANG='C', DYLD_INSERT_LIBRARIES=str(library),
                   FF_ORIGINAL_CONSOLE_RUN=output.name, FF_ORIGINAL_CONSOLE_DIRECTORY=str(output),
                   FF_ORIGINAL_CONSOLE_EXECUTABLE=str(executable), FF_AUTO_DEVCONSOLE_SDL=str(sdl),
                   FF_AUTO_DEVCONSOLE_PROFILE='DEVELOPER')
        log = (output / 'Game-output.log').open('xb')
        (output / 'Game-output.log').chmod(0o600)
        state['process_launch_local'] = datetime.now().astimezone().isoformat()
        process = subprocess.Popen([str(executable)], cwd=str(game), env=env,
                                   stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        state.update(game_started=True, pid=process.pid, status='WAITING_FOR_MENU')
        read_line = terminal.CooperativeInput(should_stop=lambda: process.poll() is not None)
        print('Frostpunk started with development tools and no console arguments.', flush=True)
        read_line('When the main menu appears, return here and press Enter to open the console · ')
        act.require(process.poll() is None, 'Game closed before the console opened.')
        state['menu_confirmed_by_user'] = True
        act.publish_trigger(reader, output / 'Open.trigger', output.name)
        state['open_request_published'] = True
        opening = act.wait_native(reader, output, process, 'OPEN', sdl)
        state['opening'] = opening
        act.require(opening['status'] == 'ACTIVE', 'Native console startup · ' + opening['reason'])
        act.require(opening['native'].get('profile') == 'DEVELOPER' and
                    opening['bootstrap']['native'].get('profile') == 'DEVELOPER',
                    'Loaded module does not match the development profile.')
        state.update(native_observer_finished=True, status='NATIVE_ACTIVE')
        print('Game console open. Checking the FrostShell connection…', flush=True)


        with client_environment(environment):
            client, identity = bridge_ready(framework, process.pid)
            state['bridge'] = identity
            state['connection'] = connection_probe(framework, reader, output, environment, client, identity)
        state['status'] = 'SHELL_CONNECTED'
        print('\nConnected. You can now use FrostShell in this window.', flush=True)
        print('Return to the game when ready. Type :quit to exit FrostShell and leave Frostpunk running.', flush=True)
        state['shell_exit_code'] = existing_shell(framework, terminal,
            lambda: process.poll() is not None, environment)
        if process.poll() is None:
            print('FrostShell closed. Quit Frostpunk normally to finish this session.', flush=True)
        act.wait_for_normal_exit(process)
        state['status'] = ('SESSION_COMPLETE' if state['shell_exit_code'] == 0 else 'SHELL_REVIEW_REQUIRED')
    except terminal.SessionEnded:
        state['status'] = 'GAME_CLOSED_BEFORE_READY'
        state['errors'].append('Game closed before setup completed.')
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, EOFError, KeyboardInterrupt) as error:
        state['status'] = 'INTERRUPTED' if isinstance(error, KeyboardInterrupt) else 'BLOCKED'
        state['errors'].append(str(error) or type(error).__name__)
        if process is not None and process.poll() is None:
            if not state['native_observer_finished']:
                try:
                    act.publish_trigger(reader, output / 'Abort.trigger', output.name)
                    state['abort_requested'] = True
                except (OSError, ValueError) as abort_error:
                    state['errors'].append('Abort signal · ' + str(abort_error))
            print('Session preserved. Quit Frostpunk normally to finish the report.', flush=True)
            print('Press Ctrl+C again to save pre-exit evidence.', flush=True)
            try:
                act.wait_for_normal_exit(process)
            except KeyboardInterrupt:
                state['errors'].append('Second interruption. Preserving pre-exit evidence.')
    finally:
        state['session_outcome_before_integrity'] = state['status']
        running = bool(process is not None and process.poll() is None)
        state.update(process_still_running=running,
                     game_exit_code=process.returncode if process is not None else None,
                     evidence_scope='PRE_EXIT' if running else 'POST_EXIT' if process is not None else 'PRE_LAUNCH')
        if log is not None:
            log.close()
        finish_output(reader, output, state, before_html_summary)
        if context is not None and not running:
            try:
                app, framework, config, _, _, before = context
                state['integrity'] = session.finish_checks(reader, codec, baseline, app, framework,
                                                          config, output, before)
                checks = state['integrity']
                if not checks['game_files_match_reference'] or not checks['framework_sources_unchanged']:
                    state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
                elif checks['config_unchanged'] is not True:
                    state['status'] = 'CONFIG_REVIEW_REQUIRED'
            except (OSError, ValueError) as error:
                state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
                state['errors'].append('Final integrity check · ' + str(error))
        if process is not None and not running and process.returncode != 0:
            state['status'] = 'GAME_EXIT_REVIEW_REQUIRED'
        reader.write_json(output / 'Result.json', state)
        archive = finish_log(reader, output)
        print('\nStatus · ' + state['status'], flush=True)
        print('Log · ' + str(archive), flush=True)
        for error in state['errors']:
            print('Details · ' + error, flush=True)
    return 0 if state['status'] == 'SESSION_COMPLETE' else 2


def run_connect(framework, reader, terminal, install, environment):
    verify_backend(framework, install)
    output = new_run(install, reader, framework, 'CONNECT')
    with universal_log.track(framework,output,'CONNECT'):
        return connect_session(framework, reader, terminal, install, environment, output)


def connect_session(framework, reader, terminal, install, environment, output):
    state = {'schema': 1, 'kind': 'FROSTFRAMEWORK_DEVELOPER_CONNECTION', 'version': act.VERSION,
             'run': output.name, 'status': 'CONNECTING', 'game_started_by_controller': False, 'errors': []}
    try:
        with client_environment(environment):
            client, identity = bridge_ready(framework)
            state['bridge'] = identity
            state['connection'] = connection_probe(framework, reader, output, environment, client, identity)

        def ended():
            try:
                return client['live_identity']() != (str(identity['pid']), identity['process_start'])
            except (OSError, RuntimeError, subprocess.SubprocessError):
                return True

        state['shell_exit_code'] = existing_shell(framework, terminal, ended, environment)
        state['status'] = 'DISCONNECTED' if state['shell_exit_code'] == 0 else 'SHELL_REVIEW_REQUIRED'
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, EOFError, KeyboardInterrupt) as error:
        state['status'] = 'CONNECTION_FAILED'
        state['errors'].append(str(error) or type(error).__name__)
    finally:
        state['scope'] = 'CONNECTION_ONLY_NO_GAME_LIFECYCLE_OR_INTEGRITY_CLAIM'
        reader.write_json(output / 'Result.json', state)
        archive = finish_log(reader, output)
        print('Status · ' + state['status'], flush=True)
        print('Log · ' + str(archive), flush=True)
        for error in state['errors']:
            print('Details · ' + error, flush=True)
    return 0 if state['status'] == 'DISCONNECTED' else 2


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['start', 'connect'])
    parser.add_argument('--game', type=Path)
    args = parser.parse_args(argv)
    act.require(sys.platform == 'darwin' and os.geteuid() != 0,
                'Run on macOS with your usual account, without sudo.')
    session, reader, codec, terminal, baseline, install = components()
    game = (args.game or HERE.parents[2]).expanduser().absolute()
    framework, app, support = install.platform_paths(game)
    act.require(HERE == framework / 'Developer/AutoDevConsole', 'Install the module before starting it.')
    environment = act.clean_environment(session)
    if args.action == 'connect':
        return run_connect(framework, reader, terminal, install, environment)
    with startup_lock(install, framework):
        session.game_closed(environment)
        output = new_run(install, reader, framework, 'START')
        import integration
        if (framework/'Runtime/Developer/AppEntry/InstallState.json').is_file():
            baseline=integration.load_installed(HERE.parent/'AppEntry').effective_baseline
        with universal_log.track(framework,output,'MANUAL'):
            return run_start(session, reader, codec, terminal, baseline, install, game, output, environment)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print('FrostFramework Developer: ' + str(error), file=sys.stderr, flush=True)
        raise SystemExit(2)
