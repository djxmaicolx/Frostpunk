#!/usr/bin/env python3
'Install, test or recover the experimental B7-L3b r1 backend.'
from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import uuid

sys.dont_write_bytecode = True
PACKAGE = Path(__file__).resolve().parent
DEFAULT_GAME = Path(__file__).resolve().parents[4]
PROTECTED = {
    'Contents/MacOS/Frostpunk': 'e3c9d56e44c9452cc42f6d5a93600eeec230ec9de3dd6dd17ea514ab10a86c95',
    'Contents/Info.plist': '0fac98686a123394e994e34427b853e7f64925cd411ff267df50d5da35330bbb',
    'Contents/Resources/common.dat': '9fee9c207407c1d74e3c11bae7db49912030eabda76a12340f20e311ac05d743',
    'Contents/Resources/common.idx': 'ab525e3d02bd8bbff5dbc0d77cdbea76f797f6319aba81250e6311bf6f884f9a',
}
ALLOWED = {'Core/Logger.lua', 'Bridge/bridge.lua', 'Bridge/frostcmd',
           'Bridge/frostctl', 'Bridge/frostshell', 'Bridge/frosttransport.py'}


def require(value, message):
    if not value:
        raise RuntimeError(message)


def exists(path):
    return os.path.lexists(path)


def digest(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as f:
        for data in iter(lambda: f.read(1024 * 1024), b''):
            h.update(data)
    return h.hexdigest()


def regular(path):
    return exists(path) and stat.S_ISREG(Path(path).lstat().st_mode)


def safe_path(root, relative):
    'Reject traversal and links before using a relative path.'
    root = Path(root)
    rel = Path(relative)
    require(not rel.is_absolute() and rel.parts and '..' not in rel.parts,
            'Invalid relative path · ' + str(relative))
    require(root.is_dir() and not root.is_symlink() and root.resolve() == root,
            'Missing or indirect root · ' + str(root))
    current = root
    for i, part in enumerate(rel.parts):
        current = current / part
        if exists(current):
            mode = current.lstat().st_mode
            require(not stat.S_ISLNK(mode), 'Unexpected link · ' + str(current))
            require(stat.S_ISDIR(mode) if i < len(rel.parts) - 1 else
                    stat.S_ISDIR(mode) or stat.S_ISREG(mode),
                    'Unexpected file type · ' + str(current))
    return current


def mkdir_safe(root, relative):
    path = safe_path(root, relative)
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    require(path.is_dir() and not path.is_symlink(), 'Unsafe directory · ' + str(path))
    return path


def atomic_bytes(path, data, mode=0o600):
    path = Path(path)
    require(path.parent.is_dir() and not path.parent.is_symlink(), 'Invalid directory')
    require(not exists(path) or regular(path), 'Destination is not a regular file · ' + str(path))
    fd, name = tempfile.mkstemp(prefix='.l3b-write-', dir=path.parent)
    temp = Path(name)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.fchmod(f.fileno(), mode)
        os.replace(temp, path)
    finally:
        if exists(temp):
            temp.unlink()


def json_bytes(value):
    return (json.dumps(value, ensure_ascii=False, indent=2) + '\n').encode('utf-8')


def write_json(path, value):
    atomic_bytes(path, json_bytes(value))


def read_json(path):
    require(regular(path), 'Missing or irregular JSON file · ' + str(path))
    return json.loads(Path(path).read_text(encoding='utf-8'))


def load_bundle(package=PACKAGE):
    bundle = read_json(package / 'Bundle.json')
    require(bundle.get('schema') == 1 and bundle.get('version') == 'B7-L3b-exp1',
            'Unrecognized package')
    require(isinstance(bundle.get('payload'), dict) and bundle['payload'], 'Empty payload')
    for rel, item in bundle['payload'].items():
        require(rel in ALLOWED or (rel.startswith('Native/') and
                Path(rel).suffix in {'.c', '.h', '.lua'}), 'Destination outside the update · ' + rel)
        source = safe_path(package / 'payload', rel)
        require(regular(source) and digest(source) == item['sha256'],
                'Package file changed · ' + rel)
    for rel, expected in bundle.get('package_files', {}).items():
        source = safe_path(package, rel)
        require(regular(source) and digest(source) == expected,
                'Packaged tool changed · ' + rel)
    identity = hashlib.sha256(json.dumps(bundle['payload'], sort_keys=True,
                                         separators=(',', ':')).encode()).hexdigest()
    require(identity == bundle['build_id'], 'Inconsistent build identity')
    return bundle


def game_closed():
    p = subprocess.run(['/usr/bin/pgrep', '-x', 'Frostpunk'], capture_output=True, timeout=5)
    require(p.returncode == 1, 'Quit Frostpunk before continuing.')


def verify_game(app):
    results = {}
    for rel, expected in PROTECTED.items():
        path = safe_path(app, rel)
        require(regular(path), 'Missing game file · ' + rel)
        actual = digest(path)
        require(actual == expected, 'Incompatible or modified game · ' + rel)
        results[rel] = actual
    return results


def platform_paths(game):
    require(sys.platform == 'darwin' and os.geteuid() != 0,
            'Run this on macOS with your usual account, without sudo.')
    game = Path(game).expanduser().absolute()
    require(game.resolve() == game and game.is_dir(), 'Game folder is missing or uses a symbolic link')
    fw = safe_path(game, 'FrostFramework')
    app = safe_path(game, 'Frostpunk.app')
    require(fw.is_dir() and app.is_dir(), 'FrostFramework or Frostpunk.app is missing')
    require(not exists(app / 'Contents/MacOS/FrostLoader'), 'Unexpected FrostLoader inside the game')
    support = Path.home() / 'Library/Application Support/11bitstudios/Frostpunk'
    require((support / 'FrostFramework').resolve() == fw,
            'The VFS points elsewhere. The link was left unchanged.')
    require(regular(support / 'config.bin'), 'Missing regular config.bin file')
    return fw, app, support


@contextlib.contextmanager
def bridge_lock(fw):
    p = safe_path(fw, 'Bridge/.frostcmd.lock')
    fd = os.open(p, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        require(stat.S_ISREG(os.fstat(fd).st_mode), 'Lock is not a regular file')
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as e:
            raise RuntimeError('Another Bridge client is busy.') from e
        yield
    finally:
        os.close(fd)


def state_path(fw):
    return safe_path(fw, 'Runtime/L3b/UpdateState.json')


def check_support(fw, bundle):
    for rel, expected in bundle['baseline_support'].items():
        p = safe_path(fw, rel)
        require(regular(p) and digest(p) == expected,
                'Baseline changed. Review before updating · ' + rel)


def installed_state(fw, bundle):
    p = state_path(fw)
    if not exists(p):
        return None
    s = read_json(p)
    require(s.get('schema') == 1 and s.get('framework') == str(fw), 'Incompatible journal')
    if s.get('status') in {'REMOVED', 'ROLLED_BACK'}:
        return None
    require(s.get('status') == 'INSTALLED',
            'Incomplete update. Close the game and run recover.')
    require(s.get('build_id') == bundle['build_id'], 'A different experimental build is installed')
    for rel, item in s['files'].items():
        p = safe_path(fw, rel)
        require(regular(p) and digest(p) == item['after_sha256'],
                'Installed file changed · ' + rel)
    return s


def apply_payload(fw, bundle, package=PACKAGE):
    'Run after preflight while holding the lock.'
    check_support(fw, bundle)
    existing = installed_state(fw, bundle)
    if existing:
        return existing
    require(not exists(fw / 'Bridge/pending.flag'), 'Keeping the pending request.')
    entries = {}
    for rel, item in bundle['payload'].items():
        target = safe_path(fw, rel)
        before = item['before_sha256']
        if before is None:
            require(not exists(target), 'File already exists · ' + rel)
            mode = item.get('mode', 0o644)
        else:
            require(regular(target) and digest(target) == before,
                    'Original differs. Keeping the current file · ' + rel)
            mode = stat.S_IMODE(target.stat().st_mode)
        source = safe_path(package / 'payload', rel)
        require(regular(source) and digest(source) == item['sha256'], 'Payload changed · ' + rel)
        entries[rel] = {'before_sha256': before, 'after_sha256': item['sha256'], 'mode': mode}

    base = mkdir_safe(fw, 'Runtime/L3b')
    backups = mkdir_safe(fw, 'Runtime/L3b/Backups')
    backup = Path(tempfile.mkdtemp(prefix=bundle['build_id'][:12] + '-', dir=backups))
    backup.chmod(0o700)
    for rel, item in entries.items():
        if item['before_sha256'] is not None:
            dest = backup / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(fw / rel, dest)
            require(digest(dest) == item['before_sha256'], 'Incomplete backup · ' + rel)
    s = {'schema': 1, 'version': bundle['version'], 'build_id': bundle['build_id'],
         'framework': str(fw), 'backup': str(backup), 'status': 'PREPARED',
         'files': entries, 'applied': [], 'created_at_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}
    old_state = base / 'UpdateState.json'
    if exists(old_state):
        shutil.copy2(old_state, backup / 'PreviousUpdateState.json')
    write_json(old_state, s)
    try:
        s['status'] = 'APPLYING'
        write_json(old_state, s)
        for rel, item in entries.items():
            dest = safe_path(fw, rel)
            expected = item['before_sha256']
            require((not exists(dest)) if expected is None else
                    (regular(dest) and digest(dest) == expected), 'Destination changed during update · ' + rel)
            dest.parent.mkdir(parents=True, exist_ok=True)
            atomic_bytes(dest, (package / 'payload' / rel).read_bytes(), item['mode'])
            s['applied'].append(rel)
            write_json(old_state, s)
            require(digest(dest) == item['after_sha256'], 'Post-install check failed · ' + rel)
        s['status'] = 'INSTALLED'
        write_json(old_state, s)
    except BaseException:
        try:
            restore_payload(fw, s, 'ROLLED_BACK')
        except Exception as rollback_error:
            s['status'] = 'RECOVERY_REQUIRED'
            s['recovery_error'] = str(rollback_error)
            write_json(old_state, s)
        raise
    return s


def restore_payload(fw, s, final_status='REMOVED'):
    require(s.get('framework') == str(fw), 'Journal belongs to another installation')
    require(final_status in {'REMOVED', 'ROLLED_BACK'}, 'Invalid final restore state')
    backup = Path(s['backup'])
    require(backup.is_dir() and not backup.is_symlink() and backup.resolve() == backup and
            backup.parent == fw / 'Runtime/L3b/Backups', 'Backup is outside its registered location')


    changes = []
    for rel, item in s['files'].items():
        dest = safe_path(fw, rel)
        before, after = item['before_sha256'], item['after_sha256']
        actual = digest(dest) if regular(dest) else None
        require(not exists(dest) or regular(dest), 'Destination changed during recovery')
        require(actual in {before, after}, 'Preserving later changes · ' + rel)
        if before is not None:
            saved = safe_path(backup, rel)
            require(regular(saved) and digest(saved) == before, 'Backup changed · ' + rel)
        if actual == after:
            changes.append((rel, item))
    s['status'] = 'RESTORING'
    s['restore_target'] = final_status
    write_json(state_path(fw), s)
    for rel, item in reversed(changes):
        dest = safe_path(fw, rel)
        require(regular(dest) and digest(dest) == item['after_sha256'], 'Change detected during restoration')
        if item['before_sha256'] is None:
            dest.unlink()
        else:
            atomic_bytes(dest, (backup / rel).read_bytes(), item['mode'])
    s['status'] = final_status
    write_json(state_path(fw), s)
    return s


def build_native(bundle, package=PACKAGE):
    require(sys.platform == 'darwin', 'The library builds on the destination Mac.')
    selected = subprocess.run(['/usr/bin/xcode-select', '-p'], capture_output=True, timeout=10)
    require(selected.returncode == 0,
            'Apple developer tools are unavailable. Install them before continuing.')
    for tool in ('/usr/bin/clang', '/usr/bin/codesign'):
        require(Path(tool).is_file(), 'Missing development tool · ' + tool)
    build_parent = mkdir_safe(package, 'Build')
    build = Path(tempfile.mkdtemp(prefix='L3b-', dir=build_parent))
    lib = build / 'libFrostLogger.dylib'
    command = ['/usr/bin/clang', '-arch', 'x86_64', '-dynamiclib', '-O2',
               '-Wall', '-Wextra', str(package / 'payload/Native/FrostLogger.c'), '-o', str(lib)]
    with (build / 'Build.log').open('xb') as log:
        for cmd in (command, ['/usr/bin/codesign', '--sign', '-', str(lib)],
                    ['/usr/bin/codesign', '--verify', '--strict', str(lib)]):
            result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=120)
            require(result.returncode == 0, 'Build or verification failed. See ' + str(build / 'Build.log'))
    info = subprocess.run(['/usr/bin/file', str(lib)], capture_output=True, text=True, timeout=10)
    require(info.returncode == 0 and 'Mach-O' in info.stdout and 'x86_64' in info.stdout,
            'The compiled library is not an x86_64 Mach-O file')
    write_json(build / 'Build.json', {'build_id': bundle['build_id'], 'command': command,
                                    'dylib_sha256': digest(lib), 'file': info.stdout.strip()})
    return lib


def recover_trial(fw):
    journal = safe_path(fw, 'Runtime/L3b/TrialState.json')
    if not exists(journal):
        return
    state = read_json(journal)
    require(state.get('framework') == str(fw), 'Incompatible test journal')
    from trial import restore_options, retire_descriptor
    restore_options(fw, state)
    if not exists(fw / 'Bridge/pending.flag'):
        retire_descriptor(fw, state)
    else:
        print('Preserving pending.flag and its descriptor for review.')
    state['recovery_performed'] = True
    write_json(journal, state)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['test', 'install', 'uninstall', 'recover', 'status'])
    parser.add_argument('--game', default=str(DEFAULT_GAME), help='Folder containing Frostpunk.app and FrostFramework')
    args = parser.parse_args(argv)
    bundle = load_bundle()
    fw, app, support = platform_paths(args.game)
    if args.action == 'status':
        path = state_path(fw)
        print(json.dumps(read_json(path), ensure_ascii=False, indent=2) if exists(path) else 'L3b update not installed.')
        return 0
    game_closed()
    before = verify_game(app)
    config_before = digest(support / 'config.bin')
    if args.action in {'uninstall', 'recover'}:
        with bridge_lock(fw):
            recover_trial(fw)
            if args.action == 'uninstall':
                require(not exists(fw / 'Bridge/pending.flag'), 'Preserve the pending request before removing sources.')
                s = read_json(state_path(fw))
                if s.get('status') not in {'REMOVED', 'ROLLED_BACK'}:
                    restore_payload(fw, s)
                print('Previous files restored. Backups and evidence retained.')
            elif exists(state_path(fw)):
                s = read_json(state_path(fw))
                if s.get('status') not in {'INSTALLED', 'REMOVED', 'ROLLED_BACK'}:
                    restore_payload(fw, s, s.get('restore_target', 'ROLLED_BACK'))
                    print('Interrupted installation rolled back.')
        require(verify_game(app) == before and digest(support / 'config.bin') == config_before,
                'External change detected in protected files')
        return 0
    check_support(fw, bundle)
    require(not exists(fw / 'Bridge/pending.flag'), 'Test cancelled. The pending request was kept.')
    if args.action == 'test':
        options = safe_path(fw, 'Bootstrap/options.lua')
        require(regular(options) and digest(options) in bundle['options_baselines'],
                'Unrecognized options. Test profile skipped and options preserved.')
    prior_trial = safe_path(fw, 'Runtime/L3b/TrialState.json')
    if exists(prior_trial):
        require(read_json(prior_trial).get('options_restored') is True,
                'Temporary options still need recovery. Close the game and run recover.')
    active = safe_path(fw, 'Runtime/L3b/active.json')
    require(not exists(active), 'Existing descriptor found. Close the game and run recover before testing again.')
    lib = build_native(bundle) if args.action == 'test' else None
    with bridge_lock(fw):
        game_closed()
        state = apply_payload(fw, bundle)
    print('Experimental update installed. Backup ·', state['backup'], flush=True)
    if args.action == 'test':
        from trial import run_trial
        return run_trial(fw, app, support, bundle, lib, before, config_before)
    require(verify_game(app) == before and digest(support / 'config.bin') == config_before,
            'External change detected in protected files')
    print('Startup options preserved. Run test for the native check.')
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError, EOFError) as error:
        print('STOP:', error, file=sys.stderr, flush=True)
        print('Keep the report and any pending.flag file. Quit Frostpunk normally if it opened.', file=sys.stderr)
        raise SystemExit(2)
