#!/usr/bin/env python3
'Observe the native game window for a limited time.'
from __future__ import annotations

import argparse
import contextlib
from datetime import datetime, timezone
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import time
import uuid
import zipfile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
FRAMEWORK_FILES = (
    'Bootstrap/options.lua', 'Core/Logger.lua', 'Bridge/bridge.lua',
    'Bridge/frostcmd', 'Bridge/frostctl', 'Bridge/frostshell',
    'Bridge/frosttransport.py', 'Native/FrostLogger.c', 'Native/Registration.lua',
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verified_sources():
    manifest = json.loads((HERE / 'Manifest.json').read_text())
    require(manifest.get('kind') == 'NATIVE_WINDOW_OBSERVATION', 'Incompatible manifest.')
    for relative, expected in manifest['files'].items():
        rel = Path(relative)
        require(not rel.is_absolute() and '..' not in rel.parts, 'Invalid path in manifest.')
        path = HERE / rel
        require(path.is_file() and not path.is_symlink() and path.resolve() == path,
                'Missing or linked source · ' + relative)
        require(hashlib.sha256(path.read_bytes()).hexdigest() == expected['sha256'],
                'Source changed · ' + relative)
    baseline = json.loads((HERE / 'Support/NativeBaseline.json').read_text())
    for name, expected in baseline['support_sources'].items():
        path = HERE / 'Support' / name
        require(hashlib.sha256(path.read_bytes()).hexdigest() == expected, 'Support file changed · ' + name)
    reader = load_module('ff_observer_readonly', HERE / 'Support/ReadOnlyCollector.py')
    codec = load_module('ff_observer_config', HERE / 'Support/frostconfig.py')
    return baseline, reader, codec


def clean_environment():
    require('SDL_DYNAMIC_API' not in os.environ,
            'SDL_DYNAMIC_API is set. Cannot inspect a redirected API.')
    return {k: v for k, v in os.environ.items()
            if not k.startswith(('DYLD_', 'FF_WINDOW_OBSERVER_', 'FF_L3B_', 'FF_CONSOLE_'))
            and k != 'FF_NATIVE_DESCRIPTOR'}


def game_closed(environment):
    result = subprocess.run(['/usr/bin/pgrep', '-x', 'Frostpunk'],
                            capture_output=True, timeout=5, env=environment)
    require(result.returncode == 1, 'Quit Frostpunk before continuing.')


@contextlib.contextmanager
def bridge_guard(framework):

    path = framework / 'Bridge/.frostcmd.lock'
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        info = os.fstat(fd)
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.geteuid(), 'Invalid Bridge lock.')
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ValueError('Another Bridge client is busy. Its operation has been preserved.') from exc
        yield
    finally:
        os.close(fd)


def verify_inactive_framework(framework):
    for relative in ('Bridge/pending.flag', 'Runtime/L3b/active.json', 'Runtime/Console/active.json'):
        require(not os.path.lexists(framework / relative),
                'Pending request or descriptor retained · ' + relative)
    journal = framework / 'Runtime/L3b/TrialState.json'
    if journal.exists():
        require(not journal.is_symlink() and journal.is_file(), 'Invalid or linked test journal.')
        value = json.loads(journal.read_text())
        require(value.get('options_restored') is True, 'Previous test options may need recovery.')


def snapshot(reader, codec, baseline, app, framework, config, output, label):
    result = {'game': {}, 'framework': {}, 'config': {}}
    for relative, expected in baseline['protected'].items():
        print('Integrity ' + label + ': ' + relative, flush=True)
        try:
            value, _ = reader.read_file(reader.contained(app / relative, app))
            result['game'][relative] = dict(value, matches_reference=value['sha256'] == expected)
        except (OSError, ValueError) as error:
            result['game'][relative] = {'error': str(error), 'matches_reference': None}
    for relative in FRAMEWORK_FILES:
        try:
            value, _ = reader.read_file(reader.contained(framework / relative, framework))
            result['framework'][relative] = value
        except (OSError, ValueError) as error:
            result['framework'][relative] = {'error': str(error)}
    try:
        value, raw = reader.read_file(config, keep=True, limit=reader.MAX_SMALL)
        reader.write_bytes(output / ('Config.' + label + '.bin'), raw)
        result['config'] = value
        import base64
        journal = json.loads((framework/'Runtime/InstallState.json').read_text())
        require(journal['framework']==str(framework), 'Record belongs to a different installation.')
        reference = base64.b64decode(journal['installed_config'],validate=True)
        require(codec.decode_config(reference)[codec.REPOSITORY_OFFSET:].split(b'\0',1)[0] ==
                (str(framework/'Repository')+'/').encode(), 'Repository belongs to a different installation.')
        try:
            result['config']['comparison_with_reference'] = reader.config_comparison(reference, raw, codec)
        except ValueError as error:
            result['config']['comparison_with_reference'] = {'status': 'UNINTERPRETED', 'error': str(error)}
    except (OSError, ValueError) as error:
        result['config'] = {'error': str(error)}
    reader.write_json(output / (label + '.json'), result)
    return result


def require_developer_output(output, framework):
    'Validate the private session under Runtime/Developer.'
    output, framework = Path(output), Path(framework)
    require(framework.is_absolute() and framework.resolve(strict=True) == framework and
            framework.is_dir() and not framework.is_symlink(), 'Framework missing or linked.')
    expected_parent = framework / 'Runtime/Developer/AutoDevConsole/Runs'
    require(output.is_absolute() and output.parent == expected_parent,
            'Developer evidence requires a UUID directly under Runtime/Developer/AutoDevConsole/Runs.')
    try:
        canonical_uuid = str(uuid.UUID(output.name)).upper()
    except ValueError as error:
        raise ValueError('Invalid developer session UUID.') from error
    require(output.name == canonical_uuid, 'Use a canonical uppercase UUID for the session.')
    require(output.resolve(strict=True) == output and not output.is_symlink(),
            'Session evidence path contains a redirect.')
    parent_metadata = expected_parent.lstat()
    require(stat.S_ISDIR(parent_metadata.st_mode) and parent_metadata.st_uid == os.geteuid() and
            stat.S_IMODE(parent_metadata.st_mode) == 0o700,
            'Saving the ZIP requires an owned Runs directory with permissions 0700.')
    metadata = output.lstat()
    require(stat.S_ISDIR(metadata.st_mode) and metadata.st_uid == os.geteuid() and
            stat.S_IMODE(metadata.st_mode) == 0o700,
            'The session directory must belong to this user and have permissions 0700.')


def preflight(reader, codec, baseline, game, output, environment, *, allow_developer_output=False):
    require(game.resolve() == game and game.is_dir(), 'Game folder is missing or uses a symbolic link.')
    app = reader.contained(game / 'Frostpunk.app', game)
    framework = reader.contained(game / 'FrostFramework', game)
    require(app == game / 'Frostpunk.app' and framework == game / 'FrostFramework',
            'The game and framework folders must be original directories without redirection.')
    require(not os.path.lexists(app / 'Contents/MacOS/FrostLoader'), 'Unexpected FrostLoader inside the game.')
    support = Path.home() / 'Library/Application Support/11bitstudios/Frostpunk'
    require((support / 'FrostFramework').resolve() == framework, 'The VFS points to a different framework.')
    config = support / 'config.bin'
    require(type(allow_developer_output) is bool, 'Developer output permission must be a boolean.')
    if allow_developer_output:
        require_developer_output(output, framework)
    else:
        reader.require_separate_output(output, game, config)
    game_closed(environment)
    verify_inactive_framework(framework)
    before = snapshot(reader, codec, baseline, app, framework, config, output, 'Before')
    require(all(v.get('matches_reference') is True for v in before['game'].values()),
            'Protected file mismatch. Check game integrity.')
    require(all('sha256' in v for v in before['framework'].values()), 'Could not read framework sources.')
    require(before['config'].get('comparison_with_reference', {}).get('repository', {}).get('equal') is True,
            'Could not validate settings or the Repository path differs.')
    executable = reader.contained(app / 'Contents/MacOS/Frostpunk', app)
    command, text = reader.run_tool(['/usr/bin/otool', '-arch', 'x86_64', '-l', str(executable)],
                                    output, 'Executable-load-commands')
    require(command['status'] == 'OK' and not command['truncated'], 'Could not verify load commands.')
    rows = reader.load_commands(text)
    require(any(x.get('uuid') == baseline['game_uuid'] for x in rows), 'Executable UUID mismatch.')
    sdl, identity = reader.resolve_sdl(rows, executable, app)
    require(sdl == app / baseline['sdl_relative'], 'Resolved SDL dependency mismatch.')
    identity['file'], _ = reader.read_file(sdl)
    require(identity['file']['sha256'] == baseline['sdl_sha256'], 'SDL file changed since inspection.')
    command, text = reader.run_tool(['/usr/bin/otool', '-arch', 'x86_64', '-l', str(sdl)], output, 'SDL-load-commands')
    require(command['status'] == 'OK' and not command['truncated'], 'Could not verify the x86_64 SDL slice.')
    require(any(x.get('uuid') == baseline['sdl_uuid'] for x in reader.load_commands(text)), 'SDL x86_64 UUID mismatch.')
    reader.write_json(output / 'SDL-Identity.json', identity)
    return app, framework, config, executable, sdl, before


def build_native(reader, output, environment):
    library = output / 'libFrostWindowObserver.dylib'
    command = ['/usr/bin/clang', '-arch', 'x86_64', '-dynamiclib', '-fobjc-arc', '-fblocks',
               '-mmacosx-version-min=10.13', '-O2', '-Wall', '-Wextra',
               str(HERE / 'Native/WindowObserver.m'), '-framework', 'Cocoa',
               '-framework', 'QuartzCore', '-o', str(library)]
    records = []
    for label, args in [('Compile', command),
                        ('Codesign', ['/usr/bin/codesign', '--sign', '-', str(library)]),
                        ('Verify-signature', ['/usr/bin/codesign', '--verify', '--strict', str(library)])]:
        result, _ = reader.run_tool(args, output, label)
        records.append(result)
        if result['status'] != 'OK' or result['truncated']:
            reader.write_json(output / 'Build.json', {'status': 'FAILED', 'commands': records})
            raise ValueError('Could not build or verify the observer · ' + label + '.stdout.txt')
    result = subprocess.run(['/usr/bin/file', str(library)], capture_output=True, text=True,
                            timeout=10, env=environment)
    require(result.returncode == 0 and 'Mach-O' in result.stdout and 'x86_64' in result.stdout,
            'Compiled observer is not an x86_64 Mach-O file.')
    value, _ = reader.read_file(library)
    reader.write_json(output / 'Build.json', {'status': 'BUILT', 'commands': records,
                      'dylib': value, 'file': result.stdout.strip(),
                      'source_sha256': reader.sha((HERE / 'Native/WindowObserver.m').read_bytes())})
    return library


def read_observation(reader, path, run, pid):
    value, raw = reader.read_file(path, keep=True, limit=reader.MAX_SMALL)
    data = json.loads(raw)
    require(data.get('schema') == 1 and data.get('kind') == 'FROST_WINDOW_OBSERVER' and
            data.get('run') == run and data.get('pid') == pid, 'Native report identity mismatch.')
    require(data.get('status') in {'OBSERVED', 'PARTIAL', 'BLOCKED', 'TIMEOUT'}, 'Unknown native state.')
    return {'file': value, 'status': data['status'], 'reason': data.get('reason')}


def publish_trigger(reader, path, run):

    prepared = path.with_name(path.name + '.preparing')
    reader.write_bytes(prepared, run.encode('ascii'))
    os.link(prepared, path, follow_symlinks=False)
    prepared.unlink()


def finish_checks(reader, codec, baseline, app, framework, config, output, before):
    after = snapshot(reader, codec, baseline, app, framework, config, output, 'After')
    result = {
        'game_files_match_reference': all(v.get('matches_reference') is True for v in after['game'].values()),
        'framework_sources_unchanged': all(
            'sha256' in after['framework'][p] and
            after['framework'][p]['sha256'] == before['framework'][p]['sha256'] for p in FRAMEWORK_FILES),
        'config_unchanged': after['config'].get('sha256') == before['config'].get('sha256')
                            if 'sha256' in after['config'] else None,
        'configuration_restored': False,
    }
    if (output / 'Config.After.bin').exists():
        try:
            result['config_comparison_this_run'] = reader.config_comparison(
                (output / 'Config.Before.bin').read_bytes(), (output / 'Config.After.bin').read_bytes(), codec)
        except ValueError as error:
            result['config_comparison_this_run'] = {'status': 'UNINTERPRETED', 'error': str(error)}
    return result


def make_archive(reader, output):

    skipped = []
    archive = output.with_name(output.name + '-Window-Observation.zip')
    selected = []
    for path in sorted(output.iterdir()):
        if not path.is_file() or path.suffix == '.dylib':
            continue
        require(not path.is_symlink(), 'An evidence file was replaced by a link.')
        if path.stat().st_size > 16 * reader.MAX_SMALL:
            skipped.append({'name': path.name, 'bytes': path.stat().st_size, 'reason': 'over archive budget; retained locally'})
        else:
            selected.append(path)
    reader.write_json(output / 'Archive-scope.json', {'omitted': skipped, 'compiled_dylib': 'retained locally; hash in Build.json'})
    selected.append(output / 'Archive-scope.json')
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED) as z:
        for path in selected:
            z.write(path, output.name + '/' + path.name)
    archive.chmod(0o600)
    return archive


def run_session(reader, codec, baseline, game, output, environment):
    state = {'schema': 1, 'kind': 'NATIVE_WINDOW_OBSERVATION_SESSION', 'run': output.name,
             'started_utc': datetime.now(timezone.utc).isoformat(), 'status': 'PREPARING',
             'game_writes_by_controller': False, 'framework_writes_by_controller': False,
             'config_writes_by_controller': False, 'ui_created_by_observer': False,
             'game_started': False, 'console_implementation': 'PENDING', 'errors': []}
    process, context, log = None, None, None
    try:
        context = preflight(reader, codec, baseline, game, output, environment)
        app, framework, config, executable, sdl, before = context
        with bridge_guard(framework):
            verify_inactive_framework(framework)
            library = build_native(reader, output, environment)
            game_closed(environment)
            native_output, trigger = output / 'Window.json', output / 'Observe.trigger'
            env = dict(environment, LC_ALL='C', LANG='C', DYLD_INSERT_LIBRARIES=str(library),
                       FF_WINDOW_OBSERVER_RUN=output.name, FF_WINDOW_OBSERVER_OUTPUT=str(native_output),
                       FF_WINDOW_OBSERVER_TRIGGER=str(trigger), FF_WINDOW_OBSERVER_EXECUTABLE=str(executable),
                       FF_WINDOW_OBSERVER_SDL=str(sdl))
            log = (output / 'Game-output.log').open('xb')
            (output / 'Game-output.log').chmod(0o600)
            process = subprocess.Popen([str(executable)], cwd=str(game), env=env,
                                       stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
            state.update(game_started=True, pid=process.pid, status='WAITING_FOR_MENU')
            print('Frostpunk started with the temporary observer.', flush=True)
            print('Stay at the main menu without loading a save.', flush=True)
            input('When the main menu appears, return to Terminal and press Enter · ')
            require(process.poll() is None, 'Frostpunk closed before observation was requested.')
            publish_trigger(reader, trigger, output.name)
            state['menu_confirmed_by_user'] = True
            state['status'] = 'OBSERVING'
            print('Leave Frostpunk at the menu for about 10 seconds, then quit normally.', flush=True)
            print('The observer runs without a panel. The ZIP will be saved on exit.', flush=True)
            warned, observed = False, False
            deadline = time.monotonic() + 40
            while process.poll() is None:
                if not observed and native_output.exists():
                    state['observation'] = read_observation(reader, native_output, output.name, process.pid)
                    observed = True
                    print('Native report · ' + state['observation']['status'] + '. Waiting for Frostpunk to close normally.', flush=True)
                if not warned and not observed and time.monotonic() > deadline:
                    warned = True
                    print('No native report yet. Quit Frostpunk normally to save diagnostics.', flush=True)
                time.sleep(0.25)
            if not observed and native_output.exists():
                state['observation'] = read_observation(reader, native_output, output.name, process.pid)
            observation_status = state.get('observation', {}).get('status')
            state['status'] = {'OBSERVED': 'OBSERVATION_RECORDED', 'PARTIAL': 'OBSERVATION_PARTIAL',
                               'BLOCKED': 'NATIVE_BLOCKED', 'TIMEOUT': 'NATIVE_TIMEOUT'}.get(
                                   observation_status, 'NATIVE_REPORT_MISSING')
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, EOFError, KeyboardInterrupt) as error:
        state['status'] = 'INTERRUPTED' if isinstance(error, KeyboardInterrupt) else 'BLOCKED'
        state['errors'].append(str(error) or type(error).__name__)
    finally:
        state['observation_outcome_before_integrity'] = state['status']
        running = bool(process is not None and process.poll() is None)
        state.update(process_still_running=running,
                     game_exit_code=process.returncode if process is not None else None,
                     evidence_scope='PRE_EXIT' if running else 'POST_EXIT' if process is not None else 'PRE_LAUNCH')
        if log is not None:
            log.close()
        if context is not None and not running:
            try:
                app, framework, config, _, _, before = context
                state['integrity'] = finish_checks(reader, codec, baseline, app, framework, config, output, before)
                check = state['integrity']
                if not check['game_files_match_reference'] or not check['framework_sources_unchanged']:
                    state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
                elif check['config_unchanged'] is not True:
                    state['status'] = 'CONFIG_REVIEW_REQUIRED'
            except (OSError, ValueError) as error:
                state['errors'].append('Final integrity: ' + str(error))
                state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
        if process is not None and not running and process.returncode != 0:
            state['status'] = 'GAME_EXIT_REVIEW_REQUIRED'
        reader.write_json(output / 'Result.json', state)
        archive = make_archive(reader, output)
        print('\nStatus · ' + state['status'], flush=True)
        print('ZIP for sharing · ' + str(archive), flush=True)
        if running:
            print('Frostpunk is still open. Quit normally. This ZIP was created before exit.', flush=True)
        for error in state['errors']:
            print('Details · ' + error, flush=True)
    return 0 if state['status'] == 'OBSERVATION_RECORDED' else 2


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path)
    args = parser.parse_args(argv)
    require(sys.platform == 'darwin' and os.geteuid() != 0, 'Run this package on macOS with your usual account, without sudo.')
    baseline, reader, codec = verified_sources()
    environment = clean_environment()
    game = (args.game or Path(baseline['game_path'])).expanduser().absolute()
    config = Path.home() / 'Library/Application Support/11bitstudios/Frostpunk/config.bin'
    parent = HERE / 'Evidence'
    reader.require_separate_output(parent, game, config)
    require(not parent.is_symlink(), 'Evidence directory is a symbolic link.')
    parent.mkdir(exist_ok=True, mode=0o700)
    output = parent / str(uuid.uuid4()).upper()
    output.mkdir(mode=0o700)
    reader.write_json(output / 'Package.json', {'manifest_sha256': reader.sha((HERE / 'Manifest.json').read_bytes()),
                      'controller_sha256': reader.sha(Path(__file__).read_bytes())})
    print('Evidence · ' + str(output), flush=True)
    return run_session(reader, codec, baseline, game, output, environment)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print('Test did not start · ' + str(error), file=sys.stderr, flush=True)
        raise SystemExit(2)
