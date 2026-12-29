#!/usr/bin/env python3
'Manage AppEntry while keeping a restorable copy of the original app.'
from __future__ import annotations

import argparse
import contextlib
from datetime import datetime, timezone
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
import uuid

sys.dont_write_bytecode = True
import integration as api
import mods
from macho_integrity import compare

HERE = Path(__file__).absolute().parent
DEFAULT_GAME = HERE.parents[2]
APPID_SOURCE = 'Contents/MacOS/steam_appid.txt'


def now():
    return datetime.now(timezone.utc).isoformat()


def write_json(path, value):
    path = Path(path)
    temporary = path.with_name(path.name + '.' + uuid.uuid4().hex + '.tmp')
    fd = os.open(temporary, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    with os.fdopen(fd, 'w') as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2)
        stream.write('\n'); stream.flush(); os.fsync(stream.fileno())
    os.replace(temporary, path)
    fd = os.open(path.parent, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def run(argv, folder, label, required=True, timeout=60):
    argv = [str(x) for x in argv]
    print(label + '…', flush=True)
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
        record = {'argv': argv, 'time': now(), 'returncode': p.returncode,
                  'stdout': p.stdout, 'stderr': p.stderr}
    except (OSError, subprocess.TimeoutExpired) as error:
        record = {'argv': argv, 'time': now(), 'returncode': None, 'error': str(error)}
    write_json(folder / (label + '.json'), record)
    detail = (record.get('stderr') or record.get('error') or record.get('stdout') or '').strip()
    api.require(not required or record['returncode'] == 0,
                'Failed ' + label + ': ' + f"returncode={record['returncode']} {detail[-650:]}")
    return record


def tree_manifest(root):
    result = {}
    for path in sorted(root.rglob('*')):
        rel = str(path.relative_to(root))
        mode = stat.S_IMODE(path.lstat().st_mode)
        if path.is_symlink():
            result[rel] = {'type': 'symlink', 'target': os.readlink(path), 'mode': mode}
        elif path.is_file():
            result[rel] = dict(api.file_record(path), type='file')
        elif path.is_dir():
            result[rel] = {'type': 'directory', 'mode': mode}
        else:
            raise RuntimeError('Unsupported special file type · ' + str(path))
    return result


def require_tree(root, expected):
    actual = tree_manifest(root)
    api.require(actual == expected, 'File tree changed. Keeping it for review · ' + str(root))


def repair_xsym(app):
    changes = {}
    for p in list((app / 'Contents/Frameworks').rglob('*')):
        if not p.is_file() or p.is_symlink() or p.stat().st_size != 1067:
            continue
        raw = p.read_bytes()
        if not raw.startswith(b'XSym\n'):
            continue
        lines = raw.split(b'\n')
        target = lines[3].decode('utf-8')
        api.require(len(target.encode()) == int(lines[1]) and
                    hashlib.md5(target.encode()).hexdigest() == lines[2].decode(), 'Damaged XSym.')
        api.require(not Path(target).is_absolute() and '..' not in Path(target).parts,
                    'Unsupported XSym target.')
        changes[str(p.relative_to(app))] = {'target': target, 'original': api.file_record(p)}
        p.unlink(); p.symlink_to(target)
    api.require(len(changes) == 15, 'This version requires the 15 recorded XSym links.')
    api.verify_links(app, changes)
    return changes


def validate_changes(before, after, links):
    allowed = {'Contents/Info.plist', 'Contents/MacOS/Frostpunk',
               'Contents/_CodeSignature/CodeResources', 'Contents/MacOS/' + api.ENTRY,
               APPID_SOURCE} | set(links)
    changed = {p for p in set(before) | set(after) if before.get(p) != after.get(p)}
    api.require(changed <= allowed, 'Unexpected app bundle changes · ' + str(sorted(changed - allowed)))
    api.require(set(before) - set(after) == {APPID_SOURCE},
                'Only steam_appid.txt may move outside the code directory.')
    api.require(set(after) - set(before) == {'Contents/MacOS/' + api.ENTRY},
                'Unexpected files added alongside the entry point.')
    return sorted(changed)


def plan_appid(paths, stage, folder):
    source = stage / APPID_SOURCE
    raw = source.read_bytes()
    api.require(raw == b'323190', 'Original App ID differs from the local reference.')
    target = paths.game / 'steam_appid.txt'
    api.require(not target.is_symlink(), 'External App ID is a link. File preserved.')
    previous = api.file_record(target) if target.exists() else None
    if previous is not None:
        api.require(target.read_bytes() == raw, 'External App ID differs. File preserved.')
    prepared = folder / 'Prepared-steam_appid.txt'
    with prepared.open('xb') as stream:
        stream.write(raw); stream.flush(); os.fsync(stream.fileno())
    prepared.chmod(0o644)
    return {'original': previous, 'installed': previous or api.file_record(prepared),
            'source': api.file_record(source)}


def install_appid(paths, state, folder):
    spec = state['steam_appid']
    target = paths.game / 'steam_appid.txt'
    if spec['original'] is None:

        os.link(folder / 'Prepared-steam_appid.txt', target)
        state['appid_published'] = True
    api.require(api.file_record(target) == spec['installed'], 'App ID changed before the swap.')


def restore_appid(paths, state, folder):
    spec = state.get('steam_appid')
    target = paths.game / 'steam_appid.txt'
    present = target.exists() or target.is_symlink()
    prepared = folder / 'Prepared-steam_appid.txt'
    ours = present and not target.is_symlink() and prepared.exists() and target.samefile(prepared)
    if spec and spec['original'] is None and present and (state.get('appid_published') or ours):

        target.rename(folder / ('Retired-steam_appid-' + uuid.uuid4().hex + '.txt'))


def archive_rolled_back(paths):
    state_path = paths.runtime / 'InstallState.json'
    if not state_path.exists():
        return
    old = api.read_json(state_path)
    api.require(old['status'] == 'ROLLED_BACK', 'Existing AppEntry journal found. Use diagnose or recover.')
    folder, backup = transaction_paths(paths, old)
    api.require(not backup.exists() and not paths.module.exists() and
                not (paths.runtime / 'Pending.txt').exists(), 'Previous recovery still incomplete.')
    require_tree(paths.app, api.read_json(folder / 'OriginalManifest.json'))
    state_path.rename(folder / ('InstallState-RolledBack-' + uuid.uuid4().hex + '.json'))


@contextlib.contextmanager
def lock(path):
    fd = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        s = os.fstat(fd)
        api.require(stat.S_ISREG(s.st_mode) and s.st_uid == os.geteuid() and
                    s.st_nlink == 1 and stat.S_IMODE(s.st_mode) == 0o600, 'Invalid lock.')
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(fd)


def game_closed():
    p = subprocess.run(['/usr/bin/pgrep', '-x', 'Frostpunk'], capture_output=True, timeout=5)
    api.require(p.returncode == 1, 'Quit Frostpunk before continuing. No processes were stopped.')


def build(destination):
    api.require(not destination.exists(), 'Choose a new package destination.')
    destination.mkdir(parents=True)
    for p in HERE.rglob('*'):
        if p.is_file() and p.name != '.DS_Store' and '__pycache__' not in p.parts and 'tests' not in p.parts:
            target = destination / p.relative_to(HERE)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, target)
    logs = destination / 'Build'
    logs.mkdir()
    compile_helpers(destination, logs)
    files = {str(p.relative_to(destination)): api.file_record(p)
             for p in sorted(destination.rglob('*')) if p.is_file() and p.name != 'Manifest.json'}
    (destination / 'Manifest.json').write_text(json.dumps({'schema': 1, 'version': api.VERSION,
                                                         'files': files}, indent=2) + '\n')
    (destination / 'Manifest.json').chmod(0o644)


def compile_helpers(destination, logs):
    common = ['/usr/bin/xcrun', 'clang', '-arch', 'x86_64', '-arch', 'arm64',
              '-mmacosx-version-min=11.0', '-O2', '-Wall', '-Wextra', '-Werror']
    run(common + [destination / 'Native/AppEntry.c', '-o', destination / api.ENTRY], logs, 'Compile-Entry')
    run(common + ['-Wno-deprecated-declarations', destination / 'Native/RegisterApp.c',
                  '-framework', 'CoreFoundation', '-framework', 'CoreServices',
                  '-o', destination / 'RegisterApp'], logs, 'Compile-Register')
    for name in (api.ENTRY, 'RegisterApp'):
        (destination / name).chmod(0o755)
        run(['/usr/bin/codesign', '--sign', '-', '--timestamp=none', destination / name], logs, 'Sign-' + name)
        run(['/usr/bin/codesign', '--verify', '--strict', '--all-architectures', destination / name],
            logs, 'Verify-' + name)


def require_toolchain():
    for command in (['/usr/bin/xcode-select', '-p'], ['/usr/bin/xcrun', '--find', 'clang'],
                    ['/usr/bin/xcrun', '--find', 'libtool']):
        try:
            subprocess.run(command, capture_output=True, timeout=30, check=True)
        except (OSError, subprocess.SubprocessError) as error:
            raise RuntimeError('Apple Command Line Tools required. Run xcode-select --install and retry.') from error


def compile_native(destination):

    manifest = api.module_manifest(package_only=True)
    api.require(manifest.get('localBuild'), 'Expected a source package.')
    native = destination / 'Native'
    native.mkdir()
    sources = native / 'Behaviors'
    sources.mkdir()
    for name, item in manifest['files'].items():
        if name.startswith('Native/Behaviors/') or name in (
                'Native/Behaviors.h', 'Native/AppEntry.c', 'Native/RegisterApp.c'):
            raw, actual = api.read_verified(api.safe_path(HERE, name))
            api.require(actual == item, 'Build input changed · ' + name)
            api.safe_path(destination, name).write_bytes(raw)
    compile_helpers(destination, destination)
    bundle = b'\n'.join((sources / n).read_bytes() for n in ('json.lua', 'runtime.lua'))
    (sources / 'runtime.h').write_text('static const unsigned char code[]={' + ','.join(map(str, bundle)) + '};\n')
    shutil.copyfile(native / 'Behaviors.h', sources / 'Behaviors.h')

    files = sorted(p.name for p in sources.glob('*.c'))
    subprocess.run(['/usr/bin/xcrun', 'clang', '-arch', 'x86_64', '-mmacosx-version-min=10.13',
                    '-c', '-O2', '-fvisibility=hidden', '-DNDEBUG', '-std=c11', *files],
                   cwd=sources, check=True, timeout=180)
    library = native / 'Behaviors.a'
    subprocess.run(['/usr/bin/xcrun', 'libtool', '-static', '-o', library, *sorted(sources.glob('*.o'))],
                   cwd=sources, check=True, timeout=60, env=dict(os.environ, ZERO_AR_DATE='1'))
    library.chmod(0o644)
    files = {name: api.file_record(destination / name) for name in api.LOCAL_NATIVE}
    write_json(destination / api.NATIVE_RECORD, dict(
        manifest=api.file_record(HERE / 'Manifest.json')['sha256'], files=files))
    return {api.MODULE + '/' + name: api.read_verified(destination / name)
            for name in (*files, api.NATIVE_RECORD)}


def prepare_native(paths):
    if not os.path.lexists(api.safe_path(paths.module, api.NATIVE_RECORD)):
        with tempfile.TemporaryDirectory(dir=paths.runtime) as work:
            folder = Path(work)
            compile_native(folder)
            for name in (*api.LOCAL_NATIVE, api.NATIVE_RECORD):
                target = api.safe_path(paths.module, name)
                if os.path.lexists(target):
                    api.require(api.read_verified(target)[1] == api.file_record(folder / name),
                                'Unexpected local build file · ' + name)
                else:
                    os.replace(folder / name, target)
    api.verify_native(paths.module)


def build_mod(source, destination, arch='x86_64'):
    spec = api.read_json(source / 'mod.json')
    mods.validate(spec, api.r2_reference()['baseline']['game_uuid'])
    destination.mkdir(parents=True)
    library = destination / 'mod.dylib'
    logs = destination / 'Build'
    logs.mkdir()
    run(['/usr/bin/clang', '-arch', arch, '-dynamiclib', '-fobjc-arc', '-fblocks',
         '-mmacosx-version-min=10.13', '-O2', '-Wall', '-Wextra', '-Werror',
         '-I', HERE / 'Native', source / 'Mod.m', '-framework', 'Cocoa',
         '-framework', 'QuartzCore', '-install_name', '@rpath/' + spec['id'] + '.dylib',
         '-o', library], logs, 'Compile-Mod')
    run(['/usr/bin/codesign', '--sign', '-', '--timestamp=none', library], logs, 'Sign-Mod')
    run(['/usr/bin/codesign', '--verify', '--strict', library], logs, 'Verify-Mod')
    write_json(destination / 'mod.json', dict(spec, sha256=api.file_record(library)['sha256']))


def install_mod(paths, package, update=False):
    game_closed()
    api.load_installed(paths.module)
    game_uuid = api.r2_reference()['baseline']['game_uuid']
    return publish_mod(paths, package, game_uuid, update)


def publish_mod(paths, package, game_uuid, update=False):
    spec, binary, pin = mods.package(package, game_uuid)
    name = spec['id']
    root = api.safe_path(paths.framework, 'Mods')
    config = mods.enabled(root)
    target = api.safe_path(root, name)
    entry = config.get(name)
    if update:
        api.require(isinstance(entry, dict) and type(entry.get('enabled')) is bool
                    and isinstance(entry.get('sha256'), str) and mods.HASH.fullmatch(entry['sha256']),
                    'An installed and registered mod is required.')
        old, _, previous_pin = mods.package(target, game_uuid, entry['sha256'])
        api.require(old['id'] == name and previous_pin != pin, 'Mod differs or is already up to date.')
    else:
        api.require(not os.path.lexists(target) and name not in config,
                    'Mod already exists or list is full. Installation preserved.')
        entry = {'enabled': True}

    journal = paths.runtime / 'ModInstalls' / uuid.uuid4().hex
    journal.mkdir(mode=0o700, parents=True)
    stage = journal / name
    stage.mkdir()
    shutil.copyfile(package / 'mod.json', stage / 'mod.json')
    (stage / 'mod.dylib').write_bytes(binary)
    mods.package(stage, game_uuid, pin)
    run(['/usr/bin/codesign', '--verify', '--strict', stage / 'mod.dylib'], journal, 'Verify-Mod')
    run(['/usr/bin/lipo', '-verify_arch', 'x86_64', stage / 'mod.dylib'], journal, 'Verify-Arch')
    if (root / 'Enabled.json').exists():
        shutil.copy2(root / 'Enabled.json', journal / 'PreviousEnabled.json')
    write_json(journal / 'Install.json', {'id': name, 'sha256': pin, 'previous': config})
    api.require(mods.enabled(root) == config, 'The list changed during installation.')
    previous = journal / 'PreviousMod'
    if update:
        mods.package(target, game_uuid, previous_pin)
        target.rename(previous)
    try:
        stage.rename(target)
        write_json(root / 'Enabled.json', {**config, name: {**entry, 'sha256': pin}})
    except (OSError, KeyboardInterrupt):
        if mods.enabled(root) == config:
            if not stage.exists():
                target.rename(stage)
            if update and not os.path.lexists(target):
                previous.rename(target)
        raise
    print('Mod updated' if update else 'Mod installed', name, spec['version'], journal)


def verify_registration_helper(module):
    raw, _ = api.read_verified(api.safe_path(module, api.NATIVE_RECORD), 0o600)
    records = api.native_records(raw, api.file_record(module / 'Manifest.json')['sha256'])
    helper = api.safe_path(module, 'RegisterApp')
    api.require(api.read_verified(helper)[1] == records['RegisterApp'], 'RegisterApp changed.')
    subprocess.run(['/usr/bin/codesign', '--verify', '--strict', '--all-architectures', helper],
                   check=True, timeout=30)


def check_helpers(paths):

    api.require(os.access(paths.game, os.W_OK | os.X_OK), 'Game folder is not writable.')
    for name in ('RegisterApp', api.ENTRY):
        helper = api.safe_path(paths.module, name)
        api.require(os.access(helper, os.X_OK), 'Cannot execute ' + name)
        run(['/usr/bin/codesign', '--verify', '--strict', '--all-architectures', helper],
            paths.runtime, 'Preflight-' + name)
    result = run([paths.module / 'RegisterApp', '--check', paths.app],
                 paths.runtime, 'Preflight-Execution')
    api.require(json.loads(result['stdout']) == {'schema': 1, 'status': 'READY',
                'registration_attempted': False}, 'Unexpected RegisterApp check result.')


def register(paths, folder, label):
    helper = paths.module / 'RegisterApp'
    if not helper.is_file():
        helper = HERE / 'RegisterApp'
    return run([helper, paths.app], folder, label)


def save_state(paths, state, status):
    state['status'] = status
    state['updated_utc'] = now()
    write_json(paths.runtime / 'InstallState.json', state)


def transaction_paths(paths, state):
    token = state.get('transaction', '')
    api.require(len(token) == 32 and all(c in '0123456789abcdef' for c in token), 'Invalid transaction.')
    folder = paths.runtime / 'Transactions' / token
    internal = folder / 'Original/Frostpunk.app'
    backup = Path(state.get('backup', ''))
    api.require(state.get('game') == str(paths.game), 'Journal belongs to another game.')
    if state.get('backup_location') == 'EXTERNAL':
        api.require(backup.is_absolute() and backup.resolve() == backup and
                    backup.name == 'Frostpunk.app' and backup != paths.app and
                    paths.game not in backup.parents and state.get('backup_fallback') == str(internal),
                    'Invalid external backup path.')
        api.require(not (backup.exists() and internal.exists()), 'Two backups found. Check the transfer.')

        if not backup.exists() and internal.exists():
            backup = internal
    else:
        api.require(backup == internal, 'Internal backup path does not match the transaction.')
    return folder, backup


def restore(paths, state, *, register_original=True):
    folder, backup = transaction_paths(paths, state)
    game_closed()
    if state['status'] in {'REMOVED', 'ROLLED_BACK'}:
        require_tree(paths.app, api.read_json(folder / 'OriginalManifest.json'))
        return
    api.require(not (paths.runtime / 'Pending.txt').exists(), 'Recover the pending launch request first.')
    original_manifest = api.read_json(folder / 'OriginalManifest.json')
    if backup.exists():
        require_tree(backup, original_manifest)

        if paths.app.exists():
            current = plistlib.loads((paths.app / 'Contents/Info.plist').read_bytes())
            api.require(current.get('CFBundleExecutable') == api.ENTRY,
                        'Active app differs from the expected build. App preserved.')
            retired = folder / ('Retired-' + uuid.uuid4().hex)
            retired.mkdir(mode=0o700)
            save_state(paths, state, 'RESTORING')
            paths.app.rename(retired / 'Frostpunk.app')
            state['retired'] = str(retired / 'Frostpunk.app')
            save_state(paths, state, 'ADAPTED_MOVED')
        backup.rename(paths.app)
    else:

        require_tree(paths.app, original_manifest)
    require_tree(paths.app, original_manifest)
    restore_appid(paths, state, folder)
    if register_original:
        register(paths, folder, 'Register-Restored-' + uuid.uuid4().hex)
    save_state(paths, state, 'REMOVED')


def install(paths, *, resumable=False):
    manifest = api.module_manifest()
    reference = api.verify_r2(paths.framework)
    state_path = paths.runtime / 'InstallState.json'
    game_closed()
    archive_rolled_back(paths)
    api.require(HERE == paths.module or not paths.module.exists(), 'Existing Developer/AppEntry preserved.')
    game_closed()
    for rel, expected in reference['baseline']['protected'].items():
        api.require(api.file_record(paths.app / rel)['sha256'] == expected, 'Original mismatch · ' + rel)
    finder_journal = paths.framework / 'Runtime/Developer/Finder/InstallState.json'
    if finder_journal.exists():
        api.require(api.read_json(finder_journal)['status'] == 'REMOVED', 'Remove Finder r1 first.')
    host = api.load_r2(paths)
    session, reader, codec, terminal, baseline, support = host.components()
    host.verify_backend(paths.framework, support)
    session.verify_inactive_framework(paths.framework)

    def prepare_module():
        session.verify_inactive_framework(paths.framework)
        api.verify_r2(paths.framework)
        if HERE != paths.module:
            shutil.copytree(HERE, paths.module, ignore=shutil.ignore_patterns('__pycache__', '.DS_Store'))
        for rel, item in manifest['files'].items():
            api.require(api.file_record(paths.module / rel) == item, 'Module copy mismatch · ' + rel)
        for name in ('Entries', 'Failures'):
            (paths.runtime / name).mkdir(mode=0o700, exist_ok=True)
        (paths.runtime / 'launch.lock').touch(mode=0o600)
        write_json(paths.runtime / 'StartMode.json', {'schema': 1, 'mode': 'AUTO',
                   'revision': 'FrostFramework-AutoMenu-r1', 'live_validation': 'PENDING'})

    install_bundle(paths, baseline, prepare_module, resumable=resumable)


def finish_registration(paths, state, folder, baseline, suffix=''):
    game_closed()
    candidate = dict(state, status='INSTALLED')
    api.effective_baseline(paths, candidate, baseline)
    run(['/usr/bin/codesign', '--verify', '--deep', '--strict', '--all-architectures',
         '--verbose=2', paths.app], folder, 'Verify-Installed-Bundle' + suffix)
    game_closed()
    register(paths, folder, 'Register-Installed' + suffix)
    api.effective_baseline(paths, candidate, baseline)
    save_state(paths, state, 'INSTALLED')
    print('Original app saved at · ' + state['backup'], flush=True)


def resume_registration(paths, state):
    api.require(state['status'] == 'REGISTRATION_PENDING' and
                state['version'] == api.VERSION and state['framework'] == str(paths.framework) and
                not os.path.lexists(paths.runtime / 'Pending.txt'), 'Cannot resume this transaction.')
    folder, backup = transaction_paths(paths, state)
    api.require(backup == folder / 'Original/Frostpunk.app' and backup.resolve() == backup and
                backup.is_dir() and paths.app.resolve() == paths.app, 'Missing or unsafe backup.')
    baseline = api.verify_r2(paths.framework)['baseline']
    require_tree(backup, api.read_json(folder / 'OriginalManifest.json', 0o600))
    require_tree(paths.app, api.read_json(folder / 'InstalledManifest.json', 0o600))
    api.require(api.read_json(paths.runtime / 'InstallState.json', 0o600) == state,
                'Installation journal changed.')
    finish_registration(paths, state, folder, baseline, '-' + uuid.uuid4().hex)


def install_bundle(paths, baseline, prepare_module, *, resumable=False):

    token = uuid.uuid4().hex
    folder = paths.runtime / 'Transactions' / token
    folder.mkdir(parents=True, mode=0o700)
    (folder / 'Original').mkdir(mode=0o700)

    with tempfile.TemporaryDirectory(dir=paths.game, prefix='.Frostpunk-AppEntry-' + token + '-') as tmp:
        stage = Path(tmp) / 'Frostpunk.app'
        prepare_bundle(paths, baseline, prepare_module, folder, stage, resumable)


def prepare_bundle(paths, baseline, prepare_module, folder, stage, resumable):
    token = folder.name
    state = {'schema': 1, 'version': api.VERSION, 'transaction': token, 'game': str(paths.game),
             'framework': str(paths.framework), 'backup': str(folder / 'Original/Frostpunk.app'),
             'stage': str(stage), 'created_utc': now(), 'errors': [],
             'original_protected': baseline['protected']}
    print('Checking all original game files…', flush=True)
    before = tree_manifest(paths.app)
    write_json(folder / 'OriginalManifest.json', before)
    save_state(paths, state, 'PREPARING')
    try:
        run(['/bin/cp', '-cRp', paths.app, stage], folder, 'Clone-APFS', timeout=60)
        require_tree(stage, before)
        state['links'] = repair_xsym(stage)
        state['steam_appid'] = plan_appid(paths, stage, folder)
        save_state(paths, state, 'PREPARING')
        (stage / APPID_SOURCE).unlink()
        info = plistlib.loads((stage / api.INFO).read_bytes())
        api.require(info['CFBundleExecutable'] == 'Frostpunk' and 'LSEnvironment' not in info,
                    'Unsupported original Info.plist.')
        info['CFBundleExecutable'] = api.ENTRY
        (stage / api.INFO).write_bytes(plistlib.dumps(info, sort_keys=False))
        shutil.copy2(HERE / api.ENTRY, stage / 'Contents/MacOS' / api.ENTRY)
        run(['/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none',
             stage / 'Contents/MacOS/Frostpunk'], folder, 'Sign-Working-Helper')
        state['code_comparison'] = compare((paths.app / 'Contents/MacOS/Frostpunk').read_bytes(),
                                           (stage / 'Contents/MacOS/Frostpunk').read_bytes())
        write_json(folder / 'CodeComparison.json', state['code_comparison'])
        run(['/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none', stage],
            folder, 'Sign-Outer-Bundle')
        run(['/usr/bin/codesign', '--verify', '--deep', '--strict', '--all-architectures',
             '--verbose=2', stage], folder, 'Verify-Staged-Bundle')
        after = tree_manifest(stage)
        state['changed_paths'] = validate_changes(before, after, state['links'])
        write_json(folder / 'InstalledManifest.json', after)
        state['installed_protected'] = {rel: after[rel]['sha256'] for rel in baseline['protected']}
        state['installed_entry_files'] = {rel: api.file_record(stage / rel) for rel in
            ('Contents/MacOS/Frostpunk', api.INFO, 'Contents/_CodeSignature/CodeResources',
             'Contents/MacOS/' + api.ENTRY)}
        require_tree(paths.app, before)
        game_closed()
        prepare_module()
        save_state(paths, state, 'PREPARED')
        install_appid(paths, state, folder)
        save_state(paths, state, 'PREPARED')
        paths.app.rename(Path(state['backup']))
        save_state(paths, state, 'ORIGINAL_MOVED')
        stage.rename(paths.app)
        save_state(paths, state, 'SWITCHED')
        if resumable:
            api.effective_baseline(paths, dict(state, status='INSTALLED'), baseline)
            save_state(paths, state, 'REGISTRATION_PENDING')
        else:
            finish_registration(paths, state, folder, baseline)
    except BaseException as error:
        state['errors'].append(str(error))
        save_state(paths, state, 'RECOVERY_REQUIRED')
        try:
            restore(paths, state, register_original=Path(state['backup']).exists())
            save_state(paths, state, 'ROLLED_BACK')
        except BaseException as recovery_error:
            state['errors'].append('Pending recovery · ' + str(recovery_error))
            save_state(paths, state, 'RECOVERY_REQUIRED')
        raise

    if resumable:
        finish_registration(paths, state, folder, baseline)


def recover_handoff(paths):
    game_closed()
    pending = paths.runtime / 'Pending.txt'
    if pending.exists():
        destination = paths.runtime / ('Recovered-Pending-' + uuid.uuid4().hex + '.txt')
        pending.rename(destination)
        print('Launch request archived without starting the game or repeating commands · ' + str(destination))


def verify_package_at(folder):
    manifest = api.read_json(folder / 'Manifest.json')
    api.require(manifest.get('schema') == 1, 'Invalid package manifest.')
    for rel, expected in manifest['files'].items():
        api.require(api.file_record(api.safe_path(folder, rel)) == expected, 'Package changed · ' + rel)
    return manifest


def refresh_entry(paths, state, update):
    'Back up only the custom entry point and the outer seal.'
    affected = ('Contents/MacOS/' + api.ENTRY, 'Contents/_CodeSignature/CodeResources')
    backup = update / 'PreviousEntry'
    backup.mkdir(mode=0o700)
    for rel in affected:
        source = paths.app / rel
        api.require(api.file_record(source) == state['installed_entry_files'][rel],
                    'Entry point or seal changed before backup.')
        target = backup / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
        api.require(api.file_record(target) == api.file_record(source), 'Entry point backup mismatch.')
    write_json(update / 'EntryRefresh.json', {'status': 'PREPARED', 'files': list(affected),
               'originals': {rel: api.file_record(backup / rel) for rel in affected}})
    staging = paths.app / 'Contents/MacOS/.FrostAppEntry-new'
    api.require(not staging.exists(), 'Temporary entry point found. Keep it for review.')
    shutil.copy2(HERE / api.ENTRY, staging)
    os.replace(staging, paths.app / affected[0])
    run(['/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none', paths.app], update, 'Sign-App')
    run(['/usr/bin/codesign', '--verify', '--deep', '--strict', '--all-architectures', paths.app],
        update, 'Verify-App')
    for rel in ('Contents/MacOS/Frostpunk', api.INFO):
        api.require(api.file_record(paths.app / rel) == state['installed_entry_files'][rel],
                    'Outer signature modified an unexpected file · ' + rel)
    state['installed_entry_files'] = dict(state['installed_entry_files'])
    for rel in affected:
        state['installed_entry_files'][rel] = api.file_record(paths.app / rel)
    write_json(update / 'EntryRefresh.json', {'status': 'SIGNED_AND_VERIFIED', 'files': list(affected),
        'originals': {rel: api.file_record(backup / rel) for rel in affected},
        'installed': {rel: api.file_record(paths.app / rel) for rel in affected}})


def restore_entry(paths, update):
    backup = update / 'PreviousEntry'
    if not (update / 'EntryRefresh.json').exists():
        return
    record = api.read_json(update / 'EntryRefresh.json')
    for rel in record['files']:
        api.require(api.file_record(backup / rel) == record['originals'][rel], 'Entry point backup changed.')
        staging = paths.app / (rel + '.restore')
        api.require(not staging.exists(), 'Partial restore retained.')
        shutil.copy2(backup / rel, staging)
        os.replace(staging, paths.app / rel)


def upgrade(paths, backup_root):
    'Update the module and entry point while preserving the previous backup.'
    package = api.module_manifest()
    game_closed()
    api.require(not (paths.runtime / 'Pending.txt').exists(), 'Recover the pending launch request first.')
    state = api.read_json(paths.runtime / 'InstallState.json')
    api.require(state['status'] == 'INSTALLED' and state['version'] in {
        'FrostFramework-AppEntry-r1', 'FrostFramework-AppEntry-r2', 'FrostFramework-AppEntry-r3',
        'FrostFramework-AppEntry-r3.1', 'FrostFramework-AppEntry-r3.2', 'FrostFramework-AppEntry-r4', 'FrostFramework-AppEntry-r4.1', api.VERSION},
        'This update requires a compatible AppEntry version.')
    before_module = verify_package_at(paths.module)
    api.require(before_module['version'] == state['version'], 'Module and journal mismatch.')
    module_only = state['version'] in {'FrostFramework-AppEntry-r3', 'FrostFramework-AppEntry-r3.1', 'FrostFramework-AppEntry-r3.2', 'FrostFramework-AppEntry-r4', 'FrostFramework-AppEntry-r4.1', api.VERSION}
    if module_only:
        api.require(before_module['files']['Native/AppEntry.c'] == package['files']['Native/AppEntry.c'],
                    'Native entry point changed. This update only supports the module.')
    reference = api.verify_r2(paths.framework)
    api.effective_baseline(paths, dict(state, version=api.VERSION), reference['baseline'])
    host = api.load_r2(paths); parts = host.components()
    host.verify_backend(paths.framework, parts[-1]); parts[0].verify_inactive_framework(paths.framework)
    folder, original = transaction_paths(paths, state)
    relocating = state.get('backup_location') != 'EXTERNAL'
    if relocating:
        print('Verifying the existing backup before moving it…', flush=True)
        require_tree(original, api.read_json(folder / 'OriginalManifest.json'))
    update = paths.runtime / 'Updates' / uuid.uuid4().hex
    update.mkdir(parents=True, mode=0o700)
    previous = update / 'PreviousModule'
    staging = paths.framework / 'Developer' / ('.AppEntry-update-' + update.name)
    shutil.copytree(HERE, staging, ignore=shutil.ignore_patterns('__pycache__', '.DS_Store'))
    verify_package_at(staging)

    api.require(backup_root is not None, 'Upgrade requires --backup-root outside the game folder.')
    backup_root = backup_root.absolute()
    api.require(backup_root.resolve() == backup_root and paths.game not in backup_root.parents and
                backup_root != paths.game, 'Backups must be outside the installation.')
    backup_root.mkdir(parents=True, exist_ok=True)
    destination = backup_root / 'Frostpunk.app'
    api.require(not destination.exists() if relocating else destination == original and destination.is_dir(),
                'Backup destination belongs to a different update. Folder preserved.')
    write_json(update / 'PreviousInstallState.json', state)
    mode_file = paths.runtime / 'StartMode.json'
    if mode_file.exists():
        shutil.copy2(mode_file, update / 'PreviousStartMode.json')
    if relocating:
        state.update(backup_location='EXTERNAL', backup_fallback=str(folder / 'Original/Frostpunk.app'),
                     backup=str(destination))
        save_state(paths, state, 'INSTALLED')
        original.rename(destination)
        write_json(update / 'BackupMove.json', {'from': str(original), 'to': str(destination),
                   'operation': 'rename; no clone', 'manifest': str(folder / 'OriginalManifest.json')})
    prior = dict(state)
    write_json(update / 'RelocatedR1State.json', prior)
    journal = {'schema': 1, 'status': 'PREPARED', 'previous_module': str(previous),
               'staging': str(staging), 'game_bundle_changed': not module_only, 'backup': str(destination)}
    write_json(update / 'UpgradeState.json', journal)
    try:
        if not module_only:
            refresh_entry(paths, state, update)
        paths.module.rename(previous)
        journal['status'] = 'MODULE_MOVED'; write_json(update / 'UpgradeState.json', journal)
        staging.rename(paths.module)
        verify_package_at(paths.module)
        write_json(paths.runtime / 'StartMode.json', {'schema': 1, 'mode': 'AUTO',
                   'revision': 'FrostFramework-AutoMenu-r2-hidden', 'live_validation': 'PENDING'})
        state.update(version=api.VERSION, previous_module=str(previous), upgrade=str(update),
                     automatic_menu_revision='FrostFramework-AutoMenu-r2-hidden', automatic_menu_validation='PENDING')
        save_state(paths, state, 'INSTALLED')
        api.effective_baseline(paths, state, reference['baseline'])
        journal['status'] = 'INSTALLED_UNTESTED_IN_GAME'
        write_json(update / 'UpgradeState.json', journal)
    except BaseException:
        restore_entry(paths, update)
        if previous.exists():
            if paths.module.exists(): paths.module.rename(update / 'FailedModule')
            previous.rename(paths.module)
        save_state(paths, prior, 'INSTALLED')
        if (update / 'PreviousStartMode.json').exists():
            shutil.copy2(update / 'PreviousStartMode.json', paths.runtime / 'StartMode.json')
        journal['status'] = 'ROLLED_BACK'; write_json(update / 'UpgradeState.json', journal)
        raise
    print('AUTO installed. Game remains closed. Backup · ' + str(destination), flush=True)


def rollback_update(paths):
    game_closed()
    api.require(not (paths.runtime / 'Pending.txt').exists(), 'A launch request is pending.')
    state = api.read_json(paths.runtime / 'InstallState.json')
    api.require(state.get('version') == api.VERSION and state.get('status') == 'INSTALLED', 'Incompatible version.')
    update = Path(state['upgrade'])
    api.require(update.parent == paths.runtime / 'Updates' and update.resolve() == update, 'Journal is a symbolic link.')
    previous = update / 'PreviousModule'
    old = api.read_json(update / 'PreviousInstallState.json')
    verify_package_at(paths.module); verify_package_at(previous)
    api.effective_baseline(paths, state, api.verify_r2(paths.framework)['baseline'])
    retired = update / 'RetiredModule'
    api.require(not retired.exists(), 'Uninstall already recorded. Check the journal.')

    restore_entry(paths, update)
    paths.module.rename(retired); previous.rename(paths.module)
    if (update / 'PreviousStartMode.json').exists():
        shutil.copy2(update / 'PreviousStartMode.json', paths.runtime / 'StartMode.json')
    save_state(paths, old, 'INSTALLED')
    write_json(update / 'Rollback.json', {'status':'PREVIOUS_REVISION_RESTORED', 'retired':str(retired)})
    print('Previous version restored. Frostpunk was not started.')


def set_mode(paths, mode):
    game_closed()
    api.load_installed(paths.module)
    write_json(paths.runtime / 'StartMode.json', {'schema': 1, 'mode': mode,
               'revision': 'FrostFramework-AutoMenu-r1', 'live_validation': 'PENDING'})
    print('Startup mode for next launch · ' + mode)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['build', 'build-mod', 'install-mod', 'update-mod', 'install', 'upgrade', 'rollback-update', 'mode', 'remove', 'recover', 'recover-handoff', 'diagnose'])
    parser.add_argument('--game', type=Path)
    parser.add_argument('--mod', type=Path)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--backup-root', type=Path)
    parser.add_argument('--mode', choices=['AUTO', 'MANUAL'])
    args = parser.parse_args(argv)
    if args.action == 'build-mod':
        api.require(args.mod and args.output, 'build-mod requires --mod and --output.')
        build_mod(Path(os.path.abspath(args.mod)), args.output.absolute())
        return 0
    if args.action == 'build':
        api.require(args.output is not None, 'build requires --output.')
        build(args.output.absolute()); return 0
    api.require(sys.platform == 'darwin' and os.geteuid() != 0, 'Run on macOS without sudo.')
    game = (args.game or (HERE.parents[2] if HERE.name == 'AppEntry' and HERE.parent.name == 'Developer'
                         else DEFAULT_GAME)).absolute()

    if args.action == 'recover' and not (game / 'Frostpunk.app').exists():
        paths = api.Paths(game, game / 'Frostpunk.app', game / 'FrostFramework',
            game / 'FrostFramework' / api.MODULE, game / 'FrostFramework' / api.RUNTIME,
            game / 'Frostpunk.app' / api.INFO)
    else:
        paths = api.paths_for_game(game)
    paths.runtime.mkdir(mode=0o700, parents=True, exist_ok=True)
    api.require(paths.runtime.resolve() == paths.runtime and
                stat.S_IMODE(paths.runtime.stat().st_mode) == 0o700, 'Runtime directory must be private.')
    if args.action == 'diagnose':
        state = api.read_json(paths.runtime / 'InstallState.json')
        print(json.dumps({'status': state['status'], 'backup': state['backup'], 'errors': state['errors']}, indent=2))
        run(['/usr/bin/codesign', '--verify', '--deep', '--strict', '--verbose=2', paths.app],
            paths.runtime, 'Diagnostic-Signature-' + uuid.uuid4().hex, required=False)
        return 0
    with lock(paths.framework / 'Runtime/Developer/AutoDevConsole/session.lock'):
        with lock(paths.runtime / 'install.lock'):
            if args.action == 'install':
                install(paths)
            else:
                with lock(paths.runtime / 'launch.lock'):
                    if args.action == 'upgrade':
                        upgrade(paths, args.backup_root)
                    elif args.action in {'install-mod', 'update-mod'}:
                        api.require(args.mod, args.action + ' requires --mod.')
                        install_mod(paths, Path(os.path.abspath(args.mod)), update=args.action == 'update-mod')
                    elif args.action == 'rollback-update':
                        rollback_update(paths)
                    elif args.action == 'mode':
                        api.require(args.mode is not None, 'mode requires --mode.')
                        set_mode(paths, args.mode)
                    elif args.action == 'recover-handoff':
                        recover_handoff(paths)
                    else:
                        restore(paths, api.read_json(paths.runtime / 'InstallState.json'))
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print('AppEntry: ' + str(error), file=sys.stderr, flush=True)
        raise SystemExit(2)
