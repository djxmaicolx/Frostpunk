"""Verify every member of each FrostFramework 0.6 package and compare the shared sources."""
from hashlib import sha256
import json
from pathlib import Path
import stat
import tarfile
import unicodedata
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = 'FrostFramework/'
APP = 'Developer/AppEntry/'
VM = APP + 'Native/Behaviors/'
MAC_PACKAGE = 'Tools/Package.json'
WIN_PACKAGE = ROOT + 'Package.json'
MODULES = """
editor_menu editor_resources frost_ids frost_ui frostbuilding frostcampaign frostcity frostconfig
frostendless frostmaps frostmenu frostmesh frostroles frostsnow frostterrain frosttrees frostupdates
gameplay_resources integration menu_catalog menu_recipe menu_resources menu_templates mods
recipe_reader recipe_roundtrip session_composer tree_abilities tree_agent_statistics tree_buildings
tree_difficulty tree_dilemmas tree_economy tree_effects tree_gameevents tree_messages tree_modifiers
tree_quests tree_scenarios tree_society tree_tables ui universal_log
""".split()
DOCUMENTS = """
canvas controller designs editor_actions hot_play isolated_objects live_objects live_view map_store
map_recipe native_build native_clock native_dock native_icons native_instruments
model_instances placement playable preview project project_publish project_terrain story structures
user_models visibility
""".split()
PROFILES = """
BuildingTypes EndlessProfile GameplayAccelerated GameplayExtended GameplayProfile GameplayRange
GameplayResearch MapProfile TerrainProfile TreeProfile NativeAuthors
""".split()
LUA = """
loader.lua Bootstrap/entry.lua Bootstrap/options.lua Bridge/bridge.lua Bridge/session.lua
Core/Content.lua Core/Core.lua Core/HookManager.lua Core/LifecycleManager.lua Core/Logger.lua
""".split()
CORE = {
    **{APP + n + '.py': 'Runtime/' + n + '.py' for n in MODULES},
    **{APP + 'MapDocuments/' + n + '.py': 'Runtime/MapDocuments/' + n + '.py' for n in DOCUMENTS},
    APP + 'MapDocuments/native_icons.c': 'Runtime/MapDocuments/native_icons.c',
    **{APP + n + '.json': 'Runtime/' + n + '.json' for n in PROFILES},
    **{n: n for n in LUA},
    APP + 'Native/LICENSE-Lua.txt': 'Runtime/LICENSE-Lua.txt',
}

# The SDK compiles these sources into Behaviors.dll. The Windows ZIP ships the DLL.
VM_FILES = """
host.c json.lua runtime.lua lapi.c lapi.h lauxlib.c lauxlib.h lbaselib.c lcode.c lcode.h
lctype.c lctype.h ldblib.c ldebug.c ldebug.h ldo.c ldo.h ldump.c lfunc.c lfunc.h lgc.c lgc.h
ljumptab.h llex.c llex.h llimits.h lmathlib.c lmem.c lmem.h lobject.c lobject.h lopcodes.c
lopcodes.h lopnames.h lparser.c lparser.h lprefix.h lstate.c lstate.h lstring.c lstring.h
lstrlib.c ltable.c ltable.h ltablib.c ltm.c ltm.h lua.h luaconf.h lualib.h lundump.c
lundump.h lutf8lib.c lvm.c lvm.h lzio.c lzio.h
""".split()
VM_INPUTS = {VM + name for name in VM_FILES}
LUA_ARCHIVE = '4f18ddae154e793e46eeab727c59ef1c0c0c2b744e7b94219710d76f530629ae'

# Separate inventories and documentation from code that affects gameplay.
MAC_METADATA = {
    MAC_PACKAGE, APP + 'Manifest.json', APP + 'DeveloperR2.json', 'Notices.txt', 'README.txt',
    'Console/Manifest.json', 'Console/Support/L3b/Bundle.json', 'Developer/AutoDevConsole/Manifest.json',
    'Developer/AutoDevConsole/BackendReference.json', 'Developer/AutoDevConsole/Native/Vendor/APPLE_LICENSE',
    APP + 'Native/JosefinSans-OFL.txt',
}
MAC_ADAPTERS = {
    'installation': {'Tools/' + n for n in (
        'Compatibility.json', 'frostarchive.py', 'frostconfig.py', 'frostinstall.py',
        'repository_config.py', 'setup.py', 'update.py')},
    'startup': {APP + n for n in ('auto_start.py', 'entry_host.py', 'macho_integrity.py', 'manage.py',
                                  'Native/AppEntry.c', 'Native/RegisterApp.c')},
    'native': {APP + 'Native/' + n for n in (
        'ModAPI.h', 'ModLoader.m', 'ObjectReader.h', 'MenuGate.h', 'SceneGate.h', 'TrainerGate.h')},
    'panels': {APP + 'Native/' + n for n in (
        'AutoMenu.m', 'BuildingSheet.h', 'CityHUD.h', 'FrostUI.h', 'InputOwnership.h',
        'Interface.m', 'JosefinSans.ttf')},
    'selector': {APP + 'Native/ScenarioGroupSelector.h'},
    'behaviors': {APP + 'Native/Behaviors.h', APP + 'Native/BehaviorHost.m'},
    'bridge': {'Bridge/frostcmd', 'Bridge/frostctl', 'Bridge/frostshell', 'Bridge/frosttransport.py',
               'Native/FrostLogger.c', 'Native/Registration.lua'},
    'console': {APP + 'presentation.py'} | {'Console/' + n for n in (
        'Native/FrostConsoleOverlay.m', 'Support/L3b/trial.py', 'Support/L3b/update.py',
        'console_session.py', 'controller.py', 'panel_observer.py', 'service.py', 'terminal.py')},
    'session': {'Developer/AutoDevConsole/' + n for n in (
        'activation.py', 'developer.py', 'Native/AutoDevConsole.m', 'Native/Vendor/dyld-interposing.h',
        'Support/InstallSupport.py', 'Support/NativeBaseline.json', 'Support/ReadOnlyCollector.py',
        'Support/SessionSupport.py', 'Support/TerminalInput.py', 'Support/frostconfig.py')},
}
MAC_FILES = set(CORE) | VM_INPUTS | MAC_METADATA | set.union(*MAC_ADAPTERS.values())

WIN_ADAPTERS = {
    'startup': {'FrostFramework.asi', 'Runtime/runtime.py', 'Runtime/release.py'},
    'bridge': {'Runtime/bridge_windows.py'},
    'native': {'ModAPI.h', 'Runtime/platform_windows.py'},
    'panels': {'Runtime/panel_host.py', 'Runtime/panel_server.py'},
    'profiles': {'Runtime/city_windows.py', 'Runtime/BuildingWindows.json', 'Runtime/Steam20303936.json'},
    'behaviors': {'Runtime/Behaviors.dll'},
    'selector': {'Runtime/selector_windows.py', 'Runtime/ScenarioGroups.dll'},
}
WIN_REQUIRED = {ROOT + path for path in set(CORE.values()) | set.union(*WIN_ADAPTERS.values())}
WIN_REQUIRED |= {'dinput8.dll', 'dinput8.ini', WIN_PACKAGE, ROOT + 'LICENSE-UAL.txt', ROOT + 'LEEME.txt'}
WIN_REQUIRED |= {ROOT + 'Runtime/' + name for name in """
python313.dll vcruntime140.dll python313._pth LICENSE.txt libffi-8.dll _ctypes.pyd _bz2.pyd
_lzma.pyd _socket.pyd _uuid.pyd pyexpat.pyd select.pyd unicodedata.pyd
""".split()}
# Expected file inventory for the embedded CPython 3.13.12 standard library.
LIB_HASH = 'd1c48961c4cafe89cf3cf9965c745fb017945aafd7c0905a72c4e75a3ac522ad'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(raw):
    return sha256(raw).hexdigest()


def _read_json(raw):
    def unique(pairs):
        require(len(dict(pairs)) == len(pairs), 'Duplicate JSON field')
        return dict(pairs)
    return json.loads(raw, object_pairs_hook=unique)


def _equal_inventory(expected, actual, label):
    missing, extra = sorted(expected - actual), sorted(actual - expected)
    require(not missing and not extra, f'{label} missing {missing}, unexpected {extra}')


def _members(archive):
    found = set()
    files = {}
    for member in archive.infolist():
        name = member.filename
        key = unicodedata.normalize('NFC', name).casefold()
        parts = name.split('/')
        require(member.orig_filename == name and not set('\\:').intersection(name)
                and all(part not in ('', '.', '..') for part in parts) and key not in found
                and stat.S_ISREG(member.external_attr >> 16) and not member.flag_bits & 1,
                'Invalid or duplicate path ' + name)
        found.add(key)
        files[name] = digest(archive.read(member))
    return files


def _mac_inventory(archive):
    hashes = _members(archive)
    _equal_inventory({ROOT + path for path in MAC_FILES}, hashes.keys(), 'macOS')
    package = _read_json(archive.read(ROOT + MAC_PACKAGE))
    require(package['release'] == '0.6' and package['build'] == 14 and package['localBuild'] is True,
            'Unsupported macOS profile')
    records = {name.removeprefix(ROOT): dict(sha256=sha, bytes=archive.getinfo(name).file_size,
                                            mode=stat.S_IMODE(archive.getinfo(name).external_attr >> 16))
               for name, sha in hashes.items() if name != ROOT + MAC_PACKAGE}
    require(all(r['mode'] in (0o600, 0o644) for r in records.values()), 'Unexpected macOS file permissions')
    require(records == package['files'], 'macOS inventory mismatch')
    app = _read_json(archive.read(ROOT + APP + 'Manifest.json'))
    require(app['files'] == {n.removeprefix(APP): r for n, r in records.items()
                             if n.startswith(APP) and n != APP + 'Manifest.json'}, 'AppEntry inventory mismatch')
    return hashes


def _vm_differences(hashes):
    """Identify any differences between the packaged VM and local build inputs."""
    sdk = HERE.parent / 'sdk/Behaviors'
    source = sdk / 'lua-5.4.8.tar.gz'
    require(digest(source.read_bytes()) == LUA_ARCHIVE, 'VM sources changed')
    differences = []
    with tarfile.open(source) as tar:
        for name in VM_FILES:
            data = ((sdk / name).read_bytes() if name in ('host.c', 'json.lua', 'runtime.lua')
                    else tar.extractfile('lua-5.4.8/src/' + name).read())
            if digest(data) != hashes[ROOT + VM + name]:
                differences.append(VM + name)
    return differences


def _check_mac(archive):
    hashes = _mac_inventory(archive)
    differences = _vm_differences(hashes)
    require(not differences, 'VM input mismatch ' + ', '.join(differences))
    return hashes


def audit_mac(mac_zip):
    with zipfile.ZipFile(mac_zip) as archive:
        _check_mac(archive)
    return CORE.copy()


def copy_core(mac_zip, windows_root):
    """Copy the shared files verbatim into the Windows FrostFramework folder."""
    root = Path(windows_root).resolve(strict=True)
    with zipfile.ZipFile(mac_zip) as archive:
        hashes = _check_mac(archive)
        for source, target in CORE.items():
            path = root / target
            require(path.resolve() == path, 'Indirect destination ' + target)
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open('xb') as stream:
                stream.write(archive.read(ROOT + source))
            require(digest(path.read_bytes()) == hashes[ROOT + source], 'Copy mismatch ' + target)
    return CORE.copy()


def _check_windows(archive):
    hashes = _members(archive)
    package = _read_json(archive.read(WIN_PACKAGE))
    require(package['release'] == '0.6' and package['build'] == package['core_build'] == 14
            and package['panel_api'] == 1, 'Unsupported Windows profile')
    require(package['files'] == {n: h for n, h in hashes.items() if n != WIN_PACKAGE},
            'Windows inventory mismatch')
    lib = {n: h for n, h in hashes.items() if n.startswith(ROOT + 'Runtime/Lib/')}
    require(digest(json.dumps(lib, sort_keys=True, separators=(',', ':')).encode()) == LIB_HASH,
            'CPython library mismatch')
    _equal_inventory(WIN_REQUIRED, hashes.keys() - lib.keys(), 'Windows')
    return hashes, package


def audit_pair(mac_zip, windows_zip):
    """Compare paths and bytes. Gameplay testing remains a separate step."""
    with zipfile.ZipFile(mac_zip) as mac, zipfile.ZipFile(windows_zip) as win:
        source = _check_mac(mac)
        target, package = _check_windows(win)
        require(package.get('core_source') == digest(Path(mac_zip).read_bytes()), 'Wrong macOS source archive')
        changed = [name for name, dest in CORE.items() if source[ROOT + name] != target[ROOT + dest]]
        require(not changed, 'Shared file mismatch ' + ', '.join(changed))
        scripts = b'\n'.join(mac.read(ROOT + VM + n) for n in ('json.lua', 'runtime.lua'))
        behaviors = win.read(ROOT + 'Runtime/Behaviors.dll')
        require(scripts in behaviors, 'Missing or mismatched Behaviors Lua code')
        # Reject older DLLs that used the same VM but lacked these adapter features.
        for marker in (b'BEHAVIOR SHEET 58 READY', b'BEHAVIOR COAL SUSPENDED'):
            require(marker in behaviors, 'Incomplete Behaviors adapter ' + marker.decode())
    return CORE.copy()
