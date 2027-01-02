#!/usr/bin/env python3
'Validate Finder integration and the developer backend.'
from __future__ import annotations

import copy
from dataclasses import dataclass
import hashlib
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import stat
import sys
from xml.sax.saxutils import escape

sys.dont_write_bytecode = True
HERE = Path(__file__).absolute().parent
VERSION = 'FrostFramework-AppEntry-r4.3'
MODULE = 'Developer/AppEntry'
RUNTIME = 'Runtime/Developer/AppEntry'
ENTRY = 'FrostAppEntry'
INFO = 'Contents/Info.plist'
STATUSES = {'PREPARING', 'REGISTRATION_PENDING', 'PAYLOAD_READY', 'APPLYING_PLIST', 'PLIST_APPLIED',
            'INSTALLED', 'RECOVERY_REQUIRED', 'RESTORING', 'PLIST_RESTORED', 'REMOVED'}


def require(value, message):
    if not value:
        raise RuntimeError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def identity(entries):
    return sha(json.dumps(entries, sort_keys=True, separators=(',', ':'),
                          allow_nan=False).encode())


def canonical(relative):
    return (isinstance(relative, str) and relative and
            str(PurePosixPath(relative)) == relative and not relative.startswith('/') and
            '..' not in PurePosixPath(relative).parts and relative != '.' and
            not any(ord(c) < 32 or ord(c) == 127 for c in relative))



platform_io = None


@dataclass(frozen=True, eq=False)
class PackedMember:
    name: str
    data: bytes
    digest: str


class PackedFolder:
    def __init__(self, name):
        self.name = name
        self.files = {}


def resources(framework):
    return framework.parent if platform_io else framework.parent/'Frostpunk.app/Contents/Resources'


def repository(framework):
    return framework.parent if platform_io else safe_path(framework,'Repository')


def safe_path(root, relative):
    if isinstance(root, PackedFolder):
        require(relative in root.files, 'ZIP_UNDECLARED_MEMBER')
        return root.files[relative]
    if platform_io:
        return platform_io.safe_path(root, relative)
    require(canonical(relative), 'Invalid relative path · ' + str(relative))
    root = Path(root).absolute()
    require(root.resolve() == root, 'Indirect root · ' + str(root))
    target = root / relative
    require(target.resolve() == target, 'Indirect path · ' + str(target))
    return target




def memory_budget():
    try:
        pages, size = os.sysconf('SC_PHYS_PAGES'), os.sysconf('SC_PAGE_SIZE')
        if pages > 0 and size > 0:
            return pages * size
    except (AttributeError, OSError, ValueError):
        pass
    return 2**31

RAM = memory_budget()
ARCHIVE_BYTES = RAM // 16
DOCUMENT_BYTES = RAM // 512
MANIFEST_BYTES = RAM // 2048

def read_verified(path, required_mode=None, max_bytes=2097152):
    if isinstance(path, PackedMember):
        require(required_mode is None and len(path.data) <= max_bytes, 'ZIP_MEMBER_SIZE')
        return path.data, dict(bytes=len(path.data), sha256=path.digest)
    if platform_io:
        return platform_io.read_verified(path, required_mode, max_bytes)
    path = Path(path).absolute()
    require(path.resolve() == path, 'Indirect file · ' + str(path))
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        require(stat.S_ISREG(before.st_mode) and before.st_nlink == 1 and
                before.st_uid == os.geteuid(), 'File is shared, irregular or owned by another user · ' + str(path))
        mode = stat.S_IMODE(before.st_mode)
        require(required_mode is None or mode == required_mode, 'Incompatible permissions · ' + str(path))
        require(0 <= before.st_size <= max_bytes, 'File size outside allowed range · ' + str(path))
        with os.fdopen(os.dup(fd), 'rb') as stream:
            raw = stream.read(before.st_size + 1)
        fields = lambda s: (s.st_dev, s.st_ino, s.st_mode, s.st_size, s.st_mtime_ns,
                            s.st_ctime_ns, s.st_uid, s.st_gid, s.st_nlink)
        require(len(raw) == before.st_size and fields(before) == fields(os.fstat(fd)) ==
                fields(path.lstat()), 'File changed while being read · ' + str(path))
        return raw, {'sha256': sha(raw), 'bytes': len(raw), 'mode': mode}
    finally:
        os.close(fd)


def unique_fields(pairs):
    out = {}
    for key, value in pairs:
        require(key not in out, 'Duplicate JSON field · ' + key)
        out[key] = value
    return out


def parse_json(raw):
    def reject_constant(value):
        raise ValueError('Invalid JSON constant · ' + value)
    return json.loads(raw, object_pairs_hook=unique_fields, parse_constant=reject_constant)


def read_json(path, required_mode=None):
    data = parse_json(read_verified(path, required_mode)[0])


    if (platform_io and isinstance(path, Path) and path.parent == Path(__file__).parent
            and path.name in ('MapProfile.json', 'EndlessProfile.json')):
        return platform_io.local_profile(path.name, data)
    return data


def valid_item(item):
    return (isinstance(item, dict) and set(item) == {'sha256', 'bytes', 'mode'} and
            isinstance(item['sha256'], str) and re.fullmatch('[0-9a-f]{64}', item['sha256']) and
            type(item['bytes']) is int and item['bytes'] >= 0 and
            type(item['mode']) is int and item['mode'] in {0o600, 0o644, 0o755})


@dataclass(frozen=True)
class Paths:
    game: Path
    app: Path
    framework: Path
    module: Path
    runtime: Path
    info: Path


@dataclass(frozen=True)
class Context(Paths):
    state: dict
    original_baseline: dict
    effective_baseline: dict
    provenance: dict


def paths_for_game(game):
    game = Path(game).expanduser().absolute()
    require(game.resolve() == game and game.is_dir() and '..' not in game.parts,
            'Missing or indirect installation · ' + str(game))
    require(not any(ord(c) < 32 or ord(c) == 127 for c in str(game)) and ':' not in str(game),
            'Path contains control characters or an unsupported DYLD separator.')
    app, framework = game / 'Frostpunk.app', game / 'FrostFramework'
    for p in (app, framework):
        require(p.is_dir() and p.resolve() == p, 'Missing or indirect directory · ' + str(p))
    return Paths(game, app, framework, safe_path(framework, MODULE),
                 safe_path(framework, RUNTIME), safe_path(app, INFO))


def r2_reference():
    reference = read_json(HERE / 'DeveloperR2.json', 0o644)
    require(reference.get('schema') == 1 and reference.get('version') == 'FrostFramework-Developer-r2',
            'Incompatible Developer r2 reference.')
    entries = reference.get('files')
    require(isinstance(entries, dict) and
            {'Developer/AutoDevConsole/'+rel for rel in ('activation.py','developer.py',
             'Support/SessionSupport.py','Support/NativeBaseline.json','Support/ReadOnlyCollector.py',
             'Support/InstallSupport.py','Support/frostconfig.py','Support/TerminalInput.py',
             'Native/AutoDevConsole.m','BackendReference.json','Manifest.json',
             'Native/Vendor/APPLE_LICENSE',
             'Native/Vendor/dyld-interposing.h')} <= entries.keys() and
            identity(entries) == reference.get('identity'), 'Invalid r2 inventory.')
    for rel, item in entries.items():
        require(canonical(rel) and (rel == 'Iniciar-Desarrollo.command' or
                rel.startswith('Developer/AutoDevConsole/')) and valid_item(item),
                'Invalid r2 identity · ' + str(rel))
    require(isinstance(reference.get('baseline'), dict) and
            len(reference['baseline'].get('protected', {})) == 4,
            'Original four-file baseline missing.')
    return reference


def verify_r2(framework):
    reference = r2_reference()
    for rel, expected in reference['files'].items():
        _, actual = read_verified(safe_path(framework, rel))
        require(actual == expected, 'Developer r2 changed · ' + rel)
    return reference


def load_r2(context_or_paths):
    framework = context_or_paths.framework
    reference = verify_r2(framework)
    folder = framework / 'Developer/AutoDevConsole'
    loaded = []
    for name, filename in [('activation', 'activation.py'),
                           ('ff_finder_developer_r2', 'developer.py')]:
        path = folder / filename
        raw, actual = read_verified(path)
        require(actual == reference['files']['Developer/AutoDevConsole/' + filename],
                'The r2 source changed before import.')
        existing = sys.modules.get(name)
        if existing is not None:
            require(Path(getattr(existing, '__file__', '')).absolute() == path and
                    getattr(existing, '_finder_verified_sha256', None) == actual['sha256'],
                    'An incompatible Python module is already loaded · ' + name)
            loaded.append(existing)
            continue
        spec = importlib.util.spec_from_file_location(name, path)
        module = importlib.util.module_from_spec(spec)
        module._finder_verified_sha256 = actual['sha256']
        sys.modules[name] = module
        try:
            exec(compile(raw, str(path), 'exec'), module.__dict__)
        except BaseException:
            sys.modules.pop(name, None)
            raise
        loaded.append(module)
    return loaded[-1]


def file_record(path):
    path = Path(path)
    require(not path.is_symlink() and path.is_file(), 'Expected a regular file · ' + str(path))
    before = path.stat()
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    after = path.stat()
    require((before.st_ino, before.st_size, before.st_mtime_ns) ==
            (after.st_ino, after.st_size, after.st_mtime_ns), 'File changed while being read.')
    return {'sha256': digest.hexdigest(), 'bytes': after.st_size,
            'mode': stat.S_IMODE(after.st_mode)}


LOCAL_NATIVE = {'FrostAppEntry': 0o755, 'RegisterApp': 0o755, 'Native/Behaviors.a': 0o644}
NATIVE_RECORD = 'NativeBuild.json'
BRIDGE_COMMANDS = {'Bridge/' + name for name in ('frostcmd', 'frostctl', 'frostshell')}


def installed_files(files):
    return {name: dict(item, mode=0o755) if name in BRIDGE_COMMANDS else item
            for name, item in files.items()}


def native_records(raw, manifest_hash):
    record = parse_json(raw)
    files = record['files']
    require(record['manifest'] == manifest_hash and files.keys() == LOCAL_NATIVE.keys(),
            'Local build does not match AppEntry.')
    for name, item in files.items():
        require(valid_item(item) and item['mode'] == LOCAL_NATIVE[name], 'Invalid local build record.')
    return files


def verify_native(module):
    raw, _ = read_verified(safe_path(module, NATIVE_RECORD), 0o600)
    records = native_records(raw, file_record(module / 'Manifest.json')['sha256'])
    for name, item in records.items():
        require(read_verified(safe_path(module, name))[1] == item, 'Local build changed · ' + name)


def module_manifest(*, package_only=False):
    manifest = read_json(HERE / 'Manifest.json', 0o644)
    require(manifest.get('version') == VERSION and manifest.get('schema') == 1,
            'Incompatible AppEntry manifest.')
    files = manifest.get('files', {})
    required = {'integration.py', 'entry_host.py', 'universal_log.py', 'DeveloperR2.json',
                'manage.py', 'macho_integrity.py', 'auto_start.py', 'presentation.py', 'Native/AutoMenu.m',
                'Native/MenuGate.h', 'Native/Interface.m', 'Native/ObjectReader.h',
                'mods.py', 'Native/ModAPI.h', 'Native/ModLoader.m',
                'Native/SceneGate.h', 'Native/JosefinSans.ttf', 'Native/JosefinSans-OFL.txt',
                'Native/InputOwnership.h', 'Native/AppEntry.c', 'Native/RegisterApp.c'}
    local = manifest.get('localBuild', False)
    if local:
        required.update({'Native/Behaviors.h', 'Native/Behaviors/host.c', 'Native/Behaviors/lua.h',
                         'Native/Behaviors/json.lua', 'Native/Behaviors/runtime.lua',
                         'MapDocuments/controller.py', 'editor_resources.py'})
        require(not (set(LOCAL_NATIVE) | {NATIVE_RECORD}).intersection(files), 'Unexpected native binary.')
    else:
        required.update({ENTRY, 'RegisterApp'})
    required.update({
        'session_composer.py', 'gameplay_resources.py', 'frostconfig.py', 'frostupdates.py',
        'frostcampaign.py', 'frostmenu.py', 'frost_ui.py', 'menu_templates.py', 'menu_resources.py',
        'menu_recipe.py', 'menu_catalog.py', 'recipe_reader.py', 'recipe_roundtrip.py', 'ui.py',
        'frostbuilding.py', 'frostcity.py', 'frostendless.py', 'frostmaps.py', 'frostmesh.py',
        'frostroles.py', 'frostsnow.py', 'frostterrain.py', 'frosttrees.py', 'frost_ids.py',
        'tree_buildings.py', 'tree_messages.py', 'tree_quests.py', 'tree_abilities.py',
        'tree_agent_statistics.py', 'tree_difficulty.py', 'tree_dilemmas.py', 'tree_economy.py',
        'tree_effects.py', 'tree_gameevents.py', 'tree_modifiers.py', 'tree_scenarios.py',
        'tree_society.py', 'tree_tables.py', 'Native/ScenarioGroupSelector.h',
        'BuildingTypes.json', 'TreeProfile.json', 'MapProfile.json', 'TerrainProfile.json',
        'EndlessProfile.json', 'GameplayProfile.json', 'GameplayExtended.json', 'GameplayRange.json',
        'GameplayAccelerated.json', 'GameplayResearch.json',
    })
    require(required <= files.keys(), 'Missing AppEntry components.')
    for rel, expected in files.items():
        require(canonical(rel) and valid_item(expected), 'Invalid manifest entry.')
        require(file_record(safe_path(HERE, rel)) == expected, 'AppEntry component changed · ' + rel)
    if local and not package_only:
        verify_native(HERE)
    return manifest


def verify_links(app, links):
    for rel, item in links.items():
        require(canonical(rel), 'Invalid XSym path.')
        path = app / rel
        require(path.is_symlink() and os.readlink(path) == item['target'],
                'Framework link mismatch · ' + rel)
        path.resolve(strict=True).relative_to(app)


def effective_baseline(paths, state, original):
    require(state.get('status') != 'REGISTRATION_PENDING',
            'Registration pending. Close the game and run python3 -I -B FrostFramework/Tools/setup.py install again in the same folder.')
    require(state.get('version') == VERSION and state.get('status') == 'INSTALLED',
            'Installation is incomplete. Close the game and run python3 -I -B FrostFramework/Tools/setup.py remove to recover.')
    require(state.get('game') == str(paths.game) and state.get('framework') == str(paths.framework),
            'Journal belongs to another installation.')
    expected = state['installed_protected']
    require(set(expected) == set(original['protected']), 'Incomplete inventory of protected files.')
    require(set(state['original_protected']) == set(expected) and
            state['original_protected'] == original['protected'], 'Original baseline mismatch.')
    require(state['code_comparison']['status'] == 'PASS', 'Code equivalence has not been verified.')
    for rel in ('Contents/MacOS/Frostpunk', INFO, 'Contents/_CodeSignature/CodeResources',
                'Contents/MacOS/' + ENTRY):
        require(file_record(safe_path(paths.app, rel)) == state['installed_entry_files'][rel],
                'Installed adaptation changed · ' + rel)
    for rel in ('Contents/Resources/common.dat', 'Contents/Resources/common.idx'):
        require(expected[rel] == original['protected'][rel], 'Original resources were not preserved.')
    require(plistlib.loads(paths.info.read_bytes()).get('CFBundleExecutable') == ENTRY,
            'The app no longer uses AppEntry.')
    verify_links(paths.app, state['links'])
    require(file_record(paths.game / 'steam_appid.txt') == state['steam_appid']['installed'],
            'Working directory App ID changed.')
    require(not (paths.app / 'Contents/MacOS/steam_appid.txt').exists(),
            'steam_appid.txt reappeared inside the code directory.')
    baseline = copy.deepcopy(original)
    baseline['protected'] = dict(expected)
    return baseline, {'schema': 1, 'entrypoint': VERSION, 'transaction': state['transaction'],
        'reference_scope': 'APPENTRY_INSTALLED_CONFIGURATION', 'bundle_modified_by_installation': True,
        'game_code_and_data_sections_unchanged': True, 'game_main_signature_changed': True,
        'original_backup': state['backup'], 'original_reference_identity': identity(original),
        'installed_reference_identity': identity(baseline),
        'adaptation': 'Native app main, working helper signature, 15 framework links, sealed bundle',
        'info_original_reference_sha256': original['protected'][INFO],
        'info_installed_reference_sha256': expected[INFO],
        'main_original_reference_sha256': original['protected']['Contents/MacOS/Frostpunk'],
        'main_installed_reference_sha256': expected['Contents/MacOS/Frostpunk']}


def load_installed(here):
    here = Path(here).absolute()
    paths = paths_for_game(here.parents[2])
    require(here == paths.module, 'Use the installed AppEntry module.')
    module_manifest()
    original = verify_r2(paths.framework)['baseline']
    raw, record = read_verified(paths.runtime / 'InstallState.json', 0o600)
    state = parse_json(raw)
    baseline, provenance = effective_baseline(paths, state, original)
    require(read_verified(paths.runtime / 'InstallState.json', 0o600)[0] == raw, 'Journal changed.')
    provenance['install_journal_sha256'] = record['sha256']
    return Context(**paths.__dict__, state=state, original_baseline=original,
                   effective_baseline=baseline, provenance=provenance)

