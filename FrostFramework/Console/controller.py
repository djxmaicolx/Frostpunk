#!/usr/bin/env python3
'Prepare a development session with both consoles.'
from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import uuid

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / 'Support/L3b'))
import update as r1
import trial as r1_trial

from console_session import ConsoleSession, R1_BUILD_ID
from service import ConsoleHTTPServer, SessionHost
from terminal import ConsoleClient, CooperativeInput, read_service, run_shell
from panel_observer import PanelObserver, append_report

DEFAULT_GAME = r1.DEFAULT_GAME
VERSION = 'FrostConsole-exp3'


def manifest_at(console):
    value = r1.read_json(Path(console) / 'Manifest.json')
    r1.require(value.get('version') == VERSION and value.get('backend_build_id') == R1_BUILD_ID,
               'Incompatible console manifest.')
    r1.require(isinstance(value.get('files'), dict) and value['files'], 'Empty console manifest.')
    for relative, item in value['files'].items():
        r1.require(relative.startswith('Console/'),
                   'Destination outside the console module.')
        r1.require(isinstance(item, dict) and item.get('mode') in {0o644, 0o755}, 'Invalid manifest entry.')
    return value


def verify_console(framework):
    value = manifest_at(framework / 'Console')
    for relative, item in value['files'].items():
        path = r1.safe_path(framework, relative)
        r1.require(r1.regular(path) and r1.digest(path) == item['sha256'],
                   'Console file changed · ' + relative)
    return value


def backend_bundle(framework):
    bundle = r1.read_json(HERE / 'Support/L3b/Bundle.json')
    identity = hashlib.sha256(json.dumps(bundle['payload'], sort_keys=True, separators=(',', ':')).encode()).hexdigest()
    r1.require(bundle.get('build_id') == R1_BUILD_ID == identity, 'Backend r1 identity mismatch.')
    r1.check_support(framework, bundle)
    if r1.state_path(framework).exists():
        r1.require(r1.installed_state(framework,bundle) is not None, 'Check the L3b update.')
    for relative, item in bundle['payload'].items():
        path = r1.safe_path(framework, relative)
        r1.require(r1.regular(path) and r1.digest(path) == item['sha256'],
                   'The r1 runtime changed. Keep a copy for review · ' + relative)
    return bundle


@contextlib.contextmanager
def service_lock(framework):
    runtime = r1.mkdir_safe(framework, 'Runtime/Console')
    path = r1.safe_path(framework, 'Runtime/Console/service.lock')
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        r1.require(stat.S_ISREG(os.fstat(fd).st_mode), 'Invalid console lock.')
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError('A console session is already running.') from error
        yield runtime
    finally:
        os.close(fd)


def retire_stale_service(framework):
    path = r1.safe_path(framework, 'Runtime/Console/active.json')
    if not r1.exists(path):
        return
    value = read_service(path)
    actual_start = process_start(value['pid'])
    if actual_start == value['process_start']:
        raise RuntimeError('Registered console process still exists. Keeping its descriptor.')
    archive = r1.mkdir_safe(framework, 'Runtime/Console/RetiredServices') / (value['console_id'] + '.json')
    if r1.exists(archive):
        r1.require(r1.regular(archive) and archive.read_bytes() == path.read_bytes(), 'Previous descriptor mismatch.')
        path.unlink()
    else:
        os.rename(path, archive)


def process_start(pid):
    r1.require(type(pid) is int and pid > 0, 'Invalid service PID.')
    result = subprocess.run(['/bin/ps', '-p', str(pid), '-o', 'lstart='],
                            capture_output=True, text=True, timeout=5,
                            env=dict(os.environ, LC_ALL='C', LANG='C'))
    if result.returncode == 1 and not result.stdout.strip():
        return None
    r1.require(result.returncode == 0 and result.stdout.strip(), 'Could not identify the console process.')
    return result.stdout.strip()


def build_frontend(framework, *, runner=subprocess.run):
    root = r1.mkdir_safe(framework, 'Runtime/Console/Builds')
    build = Path(tempfile.mkdtemp(prefix='Console-', dir=root))
    build.chmod(0o700)
    app = build / 'FrostConsole.app'
    binary = app / 'Contents/MacOS/FrostConsole'
    binary.parent.mkdir(parents=True, mode=0o700)
    source = r1.safe_path(framework, 'Console/Native/FrostConsoleOverlay.m')
    info = {'CFBundleIdentifier': 'local.frostframework.console.experimental',
            'CFBundleName': 'FrostConsole', 'CFBundleDisplayName': 'FrostConsole',
            'CFBundleExecutable': 'FrostConsole', 'CFBundlePackageType': 'APPL',
            'CFBundleShortVersionString': '0.1.0', 'CFBundleVersion': '3',
            'NSHighResolutionCapable': True, 'NSPrincipalClass': 'NSApplication',
            'LSUIElement': False}
    r1.atomic_bytes(app / 'Contents/Info.plist', plistlib.dumps(info))
    command = ['/usr/bin/clang', '-fobjc-arc', '-fblocks', '-O2', '-Wall', '-Wextra',
               '-framework', 'Cocoa', '-framework', 'Carbon', '-framework', 'QuartzCore',
               '-framework', 'CoreGraphics',
               str(source), '-o', str(binary)]
    with (build / 'Build.log').open('xb') as log:
        for cmd in (command, ['/usr/bin/codesign', '--sign', '-', str(app)],
                    ['/usr/bin/codesign', '--verify', '--strict', str(app)]):
            result = runner(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=120)
            r1.require(result.returncode == 0, 'Could not build or verify FrostConsole · ' + str(build / 'Build.log'))
    description = runner(['/usr/bin/file', str(binary)], capture_output=True, text=True, timeout=10)
    r1.require(description.returncode == 0 and 'Mach-O' in description.stdout, 'The helper is not a Mach-O executable.')
    record = {'schema': 1, 'version': VERSION, 'app': str(app), 'binary': str(binary),
              'binary_sha256': r1.digest(binary), 'source_sha256': r1.digest(source),
              'command': command, 'file': description.stdout.strip()}
    r1.write_json(build / 'Build.json', record)
    r1.write_json(framework / 'Runtime/Console/LastBuild.json', record)
    return record


def verified_frontend(framework):
    record = r1.read_json(r1.safe_path(framework, 'Runtime/Console/LastBuild.json'))
    binary = Path(record['binary'])
    app = Path(record['app'])
    root = framework / 'Runtime/Console/Builds'
    r1.require(record.get('version') == VERSION and app.parent.parent == root and
               binary == app / 'Contents/MacOS/FrostConsole' and binary.resolve() == binary and
               r1.regular(binary) and r1.digest(binary) == record['binary_sha256'],
               'Compiled helper does not match its registered identity.')
    source = framework / 'Console/Native/FrostConsoleOverlay.m'
    r1.require(r1.digest(source) == record['source_sha256'], 'Helper was compiled from a different source revision.')
    return record


def start_panel(record, descriptor, identity, logfile, framework, *, hidden=False):
    r1.require(isinstance(identity, dict) and type(identity.get('pid')) is int, 'Missing live panel identity.')
    env = {k: v for k, v in os.environ.items() if not k.startswith('DYLD_') and not k.startswith('FF_CONSOLE_')}
    env.update(FF_CONSOLE_ENDPOINT=descriptor['endpoint'], FF_CONSOLE_TOKEN=descriptor['token'],
               FF_CONSOLE_GAME_PID=str(identity['pid']), FF_CONSOLE_ID=descriptor['console_id'],
               FF_CONSOLE_START_HIDDEN='1' if hidden else '0')
    with Path(logfile).open('ab') as log:
        process = subprocess.Popen([record['binary']], env=env, stdout=log,
                                   stderr=subprocess.STDOUT, start_new_session=True)
    r1.write_json(framework / 'Runtime/Console/PanelState.json',
                  {'schema': 1, 'console_id': descriptor['console_id'], 'pid': process.pid,
                   'process_start': process_start(process.pid), 'binary': record['binary'],
                   'app': record['app'], 'game_pid': identity['pid'], 'logfile': str(logfile)})
    return process


def existing_panel(framework, descriptor, build, identity, logfile):
    path = r1.safe_path(framework, 'Runtime/Console/PanelState.json')
    if not r1.exists(path):
        return None
    old = r1.read_json(path)
    if old.get('console_id') != descriptor['console_id'] or old.get('binary') != build['binary'] or old.get('app') != build['app']:
        return None
    if not old.get('process_start') or process_start(old['pid']) != old['process_start']:
        return None
    command = subprocess.run(['/bin/ps', '-ww', '-p', str(old['pid']), '-o', 'command='],
                             capture_output=True, text=True, timeout=5)
    r1.require(command.returncode == 0 and command.stdout.strip() == build['binary'] and
               process_start(old['pid']) == old['process_start'],
               'Could not identify the registered helper. Automatic panel launch cancelled.')
    r1.require(old.get('game_pid') == identity['pid'] and old.get('logfile') == str(logfile),
               'The registered panel belongs to a different session.')
    return old


def wait_job(session, job, timeout=45):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        snapshot = session.snapshot()
        result = snapshot.get('results', {}).get(job)
        if result is not None:
            return result
        if snapshot.get('closed'):
            raise RuntimeError('Session closed before connection completed.')
        time.sleep(0.1)
    raise RuntimeError('Connection timed out. No automatic hello retry.')


def console_session(host, server, build, **context):
    fw, process, run = context['framework'], context['process'], context['run']
    session = ConsoleSession(fw, context['descriptor'])
    host.set_session(session)
    panel = None
    outcome = {}
    interrupted = False
    try:
        result = wait_job(session, session.connect())
        r1.require(result['status'] == 0, 'Hello did not confirm the connection · ' + str(result))
        host.set_phase('READY', 'FrostShell and the panel share this native session.')
        r1.write_json(run / 'ConsoleBuild.json', build)
        shutil.copyfile(Path(build['app']).parent / 'Build.log', run / 'OverlayBuild.log')
        panel = start_panel(build, server.descriptor(), session.snapshot()['identity'],
                            run / 'ConsoleUI.log', fw, hidden=True)
        outcome['terminal_mode'] = 'SAME_STDIO'
        outcome['terminal_open_requested'] = False
        outcome['panel_initially_hidden'] = True
        outcome['panel_pid'] = panel.pid
        game_closed = lambda: process.poll() is not None
        console_input = CooperativeInput(should_stop=game_closed)
        print('\nConnected. You can now use FrostShell in this window.', flush=True)
        print('Press F8 in the game or type :panel here to open FrostConsole.', flush=True)
        outcome['shell_exit_code'] = run_shell(ConsoleClient(server.descriptor()),
                                              read_line=console_input, should_stop=game_closed,
                                              panel_action=lambda: show_panel(fw))
        if not game_closed():
            print('FrostShell closed. Quit Frostpunk to save the report.', flush=True)
        while process.poll() is None:
            time.sleep(0.25)
        outcome.update(game_closed=True, game_exit_code=process.returncode,
                       cleanup_safe=not r1.exists(fw / 'Bridge/pending.flag'))
        return outcome
    except KeyboardInterrupt:
        interrupted = True
        outcome.update(controller_interrupted=True, game_closed=process.poll() is not None,
                       cleanup_safe=False)
        print('\nController interrupted. Quit Frostpunk normally before recovery. Lua may still be running.', flush=True)
        return outcome
    finally:

        r1.write_json(run / 'ConsoleSession.json', host.snapshot(0, paginate=False))
        session.close()
        outcome['worker_closed'] = session.wait_closed(5)
        outcome['console_snapshot_scope'] = 'bounded event/result window; not full unlimited history'
        if panel is not None and panel.poll() is None:


            try:
                panel.wait(timeout=12)
            except subprocess.TimeoutExpired:
                panel.terminate()
                try:
                    panel.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    outcome['panel_exit_pending'] = True
        if panel is not None:
            outcome['panel_exit_code'] = panel.poll()
        if interrupted:
            host.set_phase('CLOSED', 'Controller interrupted. Keep pending requests.')


def show_panel(framework):
    descriptor = read_service(framework / 'Runtime/Console/active.json')
    snapshot = ConsoleClient(descriptor).state(0)
    r1.require(not snapshot.get('closed') and snapshot.get('identity'),
               'No native session available for the panel.')
    identity = snapshot['identity']
    run_id = identity.get('run')
    r1.require(isinstance(run_id, str) and str(uuid.UUID(run_id)).upper() == run_id and
               type(identity.get('pid')) is int and identity['pid'] > 0,
               'Panel session has no valid run identity.')
    run = r1.safe_path(framework, 'Runtime/L3b/Runs/' + run_id)
    r1.require(run.is_dir(), 'Missing session evidence directory.')
    logfile = r1.safe_path(run, 'ConsoleUI.log')
    reportfile = r1.safe_path(run, 'PanelRequests.log')
    build = verified_frontend(framework)
    old = existing_panel(framework, descriptor, build, identity, logfile)

    observer = PanelObserver(logfile)
    request = {'schema': 1, 'version': VERSION, 'request_id': str(uuid.uuid4()).upper(),
               'console_id': descriptor['console_id'], 'game_pid': identity['pid'],
               'run': run_id, 'unix_time': time.time(),
               'action': 'reopen' if old else 'start', 'event': 'REQUEST'}
    append_report(reportfile, request)
    try:
        if old is not None:
            pid = old['pid']
            result = subprocess.run(['/usr/bin/open', '-a', build['app']], capture_output=True, timeout=10)
            r1.require(result.returncode == 0, 'macOS declined the request to reopen the panel.')
        else:
            process = start_panel(build, descriptor, identity, logfile, framework, hidden=False)
            pid = process.pid
        observed = observer.wait(pid=pid, game_pid=identity['pid'], console_id=descriptor['console_id'])
        report = dict(request, event='OBSERVATION', unix_time=time.time(), helper_pid=pid,
                      accepted=True, **observed)
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
        append_report(reportfile, dict(request, event='ERROR', unix_time=time.time(),
                                       error=str(error)))
        raise
    append_report(reportfile, report)
    if report['visible']:
        focus = 'editor focused' if report['focused'] else 'editor unfocused'
        print('FrostConsole window visible, ' + focus + '.', flush=True)
    else:
        last = report['last']
        detail = ('visible={visible}, active space={on_active_space}, unobstructed={occlusion_visible}'
                  .format(**last)) if last else 'no new panel response'
        print('Could not confirm FrostConsole window visibility (' + detail + ').', flush=True)
        print('Diagnostics will be saved in the ZIP on exit. FrostShell is still available.', flush=True)
    return report


def run_development_session(framework, app, support):
    r1.require(sys.stdin.isatty(), 'Use an interactive Terminal window without input redirection.')
    verify_console(framework)
    bundle = backend_bundle(framework)
    r1.game_closed()
    r1.require(not r1.exists(framework / 'Bridge/pending.flag'), 'Keeping the pending request.')
    r1.require(not r1.exists(framework / 'Runtime/L3b/active.json'), 'Previous native descriptor found. Close the game before recovery.')
    prior = r1.safe_path(framework, 'Runtime/L3b/TrialState.json')
    if r1.exists(prior):
        r1.require(r1.read_json(prior).get('options_restored') is True, 'Previous options may need recovery.')
    before = r1.verify_game(app)
    config = r1.digest(support / 'config.bin')
    with service_lock(framework):
        retire_stale_service(framework)

        build_source = r1.mkdir_safe(framework, 'Runtime/Console/BackendSource')
        native_dir = r1.mkdir_safe(build_source, 'payload/Native')
        source = framework / 'Native/FrostLogger.c'
        target = native_dir / 'FrostLogger.c'
        if r1.exists(target):
            r1.require(r1.regular(target) and r1.digest(target) == r1.digest(source), 'Previous build source differs.')
        else:
            r1.atomic_bytes(target, source.read_bytes(), 0o644)
        native = r1.build_native(bundle, package=build_source)
        frontend = build_frontend(framework)
        host = SessionHost()
        server = ConsoleHTTPServer(host)
        active = framework / 'Runtime/Console/active.json'
        descriptor = dict(server.descriptor(), pid=os.getpid(), process_start=process_start(os.getpid()))
        raw_descriptor = r1.json_bytes(descriptor)
        r1.require(not r1.exists(active), 'Console service already has a descriptor.')
        r1.atomic_bytes(active, raw_descriptor)
        server.start()
        try:
            host.set_phase('WAITING_MENU', 'Waiting for the main menu and native registration.')
            return r1_trial.run_trial(framework, app, support, bundle, native, before, config,
                                     interactive=lambda **ctx: console_session(host, server, frontend, **ctx))
        finally:
            if host.session is not None:
                host.session.close()
                host.session.wait_closed(5)
            server.finish()
            if r1.regular(active) and active.read_bytes() == raw_descriptor:
                active.unlink()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['session', 'panel', 'recover'])
    parser.add_argument('--game', type=Path, default=DEFAULT_GAME)
    args = parser.parse_args(argv)
    fw, app, support = r1.platform_paths(args.game)
    verify_console(fw)
    if args.action == 'panel':
        return 0 if show_panel(fw)['visible'] else 2
    if args.action == 'recover':
        r1.game_closed()
        with service_lock(fw), r1.bridge_lock(fw):
            r1.recover_trial(fw)
            retire_stale_service(fw)
        print('Recovery checked. Unresolved requests were kept.')
        return 0
    return run_development_session(fw, app, support)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError, EOFError) as error:
        print('FrostConsole:', error, file=sys.stderr, flush=True)
        print('Keep the report. If Frostpunk is open, quit normally.', file=sys.stderr)
        raise SystemExit(2)
