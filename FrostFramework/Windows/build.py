"""Package the shared data core, x64 adapter and Steam loader."""
from pathlib import Path
import hashlib,io,json,tarfile,sys,tempfile,zipfile,subprocess
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from package import pack, RELEASE as CORE_RELEASE

RELEASE=CORE_RELEASE
# ThirteenAG/Ultimate-ASI-Loader · v10.1.4 · Ultimate-ASI-Loader-NoPDB_x64.zip
UAL='d16e0fccf13b92c07baf41ef5b3394a085a03027f07186a1fc44085c574ca461'
LICENSE='ceca73c504e39084b0b80d2a437aea9988313d1915418d3c629c3e4a8313f5a1'


# https://www.python.org/downloads/release/python-31312/ · Windows embeddable package (64-bit)
PYTHON='76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0'
CORE='mods session_composer integration gameplay_resources frostcity frostmaps frostmesh frostendless frostsnow frostroles menu_catalog tree_scenarios tree_society tree_tables frost_ids'.split()


# These platform extensions come from the verified Mac core.
SHARED='editor_menu menu_resources tree_buildings tree_messages tree_quests integration gameplay_resources frostupdates frostconfig frostmenu frostterrain frostmesh frostmaps frostroles frostendless menu_templates'.split()
CORE=sorted(set(CORE+SHARED+'frost_ui frosttrees menu_recipe recipe_reader recipe_roundtrip ui tree_abilities tree_agent_statistics tree_difficulty tree_dilemmas tree_economy tree_effects tree_gameevents tree_modifiers'.split()))
PROFILES='EndlessProfile GameplayAccelerated GameplayExtended GameplayProfile GameplayRange GameplayResearch MapProfile TerrainProfile TreeProfile'.split()


# check_core measures each template range in the original Steam 20303936 resources.

PRELOAD={
  "2c9fbdd3": [51965, 94957],
  "1f35b360": [42977, 104291],
  "23e6ec67": [50041, 90001],
  "3e285c0c": [72931, 137098],
  "adb27476": [60530, 122671],
  "d371b355": [56498, 111831],
  "779506cb": [71725, 135989],
  "0d4d8ac6": [60897, 109466],
  "42e11c68": [53252, 98374],
  "f2c2d27c": [66190, 129893],
  "53d5237a": [56392, 113019],
  "d2d83e22": [48820, 105692],
  "cd91dce6": [77405, 188852],
  "7acf64a6": [70932, 128313]
}

# Seven On The Edge entities start 28 bytes later on Windows.
# Check each GUID and position against the target game.
POINTS={'0a7404fed5fc8db0ca4e9fff8295c583':331467,'1e36a6bc1bb65a8c2b48dc5c76a6730f':326446,
        '2addd6acbc050888f149ba2fd744b275':330567,'5fb1837a31a96b89a74b333378c53bf4':334367,
        '9d66eb3e75dd0dafc0455488bc41c41a':327566,'bd7b216b5c5119aa104e51f7c8bce8b9':333027,
        'f9e9a66c43c020a7c6421225a13ed520':328466}


PY_SOURCE='2a84cd31dd8d8ea8aaff75de66fc1b4b0127dd5799aa50a64ae9a313885b4593'
PY_FILES=('python313.dll','vcruntime140.dll','LICENSE.txt','libffi-8.dll','_ctypes.pyd',
          '_socket.pyd','select.pyd','pyexpat.pyd','unicodedata.pyd','_bz2.pyd','_lzma.pyd','_uuid.pyd')
OMIT={'ctypes/macholib/fetch_macholib','ctypes/macholib/fetch_macholib.bat'}


def install_python(source,target):
    assert hashlib.sha256(source.read_bytes()).hexdigest()==PYTHON
    with zipfile.ZipFile(source) as archive:
        for name in PY_FILES:
            (target/name).write_bytes(archive.read(name))
        pth=archive.read('python313._pth').replace(b'python313.zip',b'Lib')
        assert pth.splitlines()[:2]==[b'Lib',b'.']
        (target/'python313._pth').write_bytes(pth)
        with zipfile.ZipFile(io.BytesIO(archive.read('python313.zip'))) as lib:
            for name in lib.namelist():
                if name in OMIT:continue
                dest=target/'Lib'/name
                assert not Path(name).is_absolute() and '..' not in Path(name).parts
                dest.parent.mkdir(parents=True,exist_ok=True)
                dest.write_bytes(lib.read(name))


def compile_asi(source,dest):
    # Use the matching CPython headers for PyConfig.
    assert hashlib.sha256(source.read_bytes()).hexdigest()==PY_SOURCE
    with tempfile.TemporaryDirectory() as work,tarfile.open(source) as archive:
        include=Path(work)/'Include'
        for entry in archive:
            if not entry.isfile():continue
            name=Path(entry.name).relative_to('Python-3.13.12')
            if name.as_posix()=='PC/pyconfig.h.in':
                path=include/'pyconfig.h'
            elif name.parts[0]=='Include' and name.suffix=='.h':
                path=Path(work)/name
            else:continue
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(archive.extractfile(entry).read())
        plugin=Path(work)/dest.name
        subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-O2','-DNDEBUG','-s','-Wall','-Werror',
                        '-I'+str(include),'-shared','startup.c','-o',str(plugin)],cwd=HERE,check=True)
        dest.write_bytes(plugin.read_bytes())


def windows_source(name,raw):
    # Exclude Mac build tools, signing and module discovery.

    # Keep the Windows modules identical to the Steam-tested build.
    # The source-only Mac package added local compilation after that build.
    if name == 'integration.py':
        text = raw.decode()
        signature = 'def module_manifest(*, package_only=False):'
        end = text.index(signature) + len(signature)
        text = text[:text.index('LOCAL_NATIVE = ')] + 'def module_manifest():' + text[end:]
        start = text.index("'Native/RegisterApp.c'}")
        text = text[:start] + "ENTRY, 'RegisterApp'}\n" + text[text.index('    required.update({\n', start):]
        text = text.replace('    if local and not package_only:\n        verify_native(HERE)\n', '')
        setup = 'python3 -I -B FrostFramework/Tools/setup.py '
        return text.replace(setup + 'install', 'Install.command').replace(setup + 'remove', 'Uninstall.command').encode()
    if name not in ('menu_resources.py','mods.py','frostconfig.py','session_composer.py','gameplay_resources.py'):
        return raw
    text=raw.decode()
    if name=='menu_resources.py':
        text=text[:text.index('def prepare(')]
    elif name=='mods.py':
        # Native Mac mods are unavailable on Windows. Keep the original table.
        start = text.index('EARLY_NATIVE = ')
        key, hashes = text[start:text.index('GAMEPLAY = ', start)].split(': (')
        text = text[:start] + key + ': ' + hashes.strip().split(',')[0] + '}\n' + text[text.index('GAMEPLAY = ', start):]
        text = text.replace('content[NATIVE_SOURCE] in EARLY_NATIVE', 'content[NATIVE_SOURCE]==EARLY_NATIVE')
        text=text[:text.index('def build_early_native(')]+text[text.index('def archive_size('):]
        text=text.replace('import subprocess\n','').replace('import shutil\n','')
    elif name=='frostconfig.py':
        start=text.index('    for anc in Path(')
        text=text[:start]+text[text.index('    return None',start):]
    elif name=='session_composer.py':
        text=text[:text.index('def is_frost162_report(')]+'def is_frost162_report(report):\n    return False\n\n\n'+text[text.index('class SessionComposer:'):]
    else:
        # The campaign selector and Frost162 require macOS.
        for end in ('    profile,selected,owners=', '    if configs:', '    if report:'):
            start=text.index('        import frostcampaign')
            text=text[:start]+"        raise RuntimeError('FrostCampaign requiere macOS')\n"+text[text.index(end,start):]
    return text.encode()


def assemble(folder,mac,python,loader,headers):
    root=folder/'FrostFramework'
    target=root/'Runtime'
    target.mkdir(parents=True)
    install_python(python,target)
    assert hashlib.sha256(mac.read_bytes()).hexdigest()=='8f2a6f3a84aa49ffa95e5cd25878be3d0032c06a6e48bdd1f6ca5d82813cbfd3'
    with zipfile.ZipFile(mac) as archive:
        package=json.loads(archive.read('FrostFramework/Tools/Package.json'))
        assert package['release']==CORE_RELEASE and package['build']==14
        names=['Developer/AppEntry/'+k+'.py' for k in CORE]
        names+=['Developer/AppEntry/frostbuilding.py','Developer/AppEntry/BuildingTypes.json']
        names+=['Developer/AppEntry/'+k+'.json' for k in PROFILES]
        names+=[n for n in package['files'] if n.endswith('.lua') and
                (n=='loader.lua' or n.startswith(('Bootstrap/','Core/','Bridge/')))]
        for name in names:
            raw=archive.read('FrostFramework/'+name)
            assert package['files'][name]['sha256']==hashlib.sha256(raw).hexdigest()
            dst=root/name if name.endswith('.lua') else target/Path(name).name
            dst.parent.mkdir(exist_ok=True,parents=True)
            dst.write_bytes(windows_source(dst.name,raw))
    assert '[FFBOOT] FrostFramework '+RELEASE+'"' in (root/'loader.lua').read_text()
    (target/'release.py').write_text('RELEASE='+repr(RELEASE)+'\n')
    sdk=HERE.parents[1]/'sdk/Behaviors'
    with tempfile.TemporaryDirectory() as objects:
        dll=Path(objects)/'Behaviors.dll'
        subprocess.run([sys.executable,'-IB',sdk/'build.py','plugin',dll],check=True)
        (target/'Behaviors.dll').write_bytes(dll.read_bytes())
    (target/'LICENSE-Lua.txt').write_bytes((sdk/'LICENSE-Lua.txt').read_bytes())
    (root/'ModAPI.h').write_bytes((HERE/'ModAPI.h').read_bytes())
    for name in ('city_windows.py','runtime.py','platform_windows.py','Steam20303936.json','BuildingWindows.json'):
        (target/name).write_bytes((HERE/name).read_bytes())
    # Some readers check indices directly. Preserve the source fingerprints.

    sys.path.insert(0,str(target))
    try:
        from city_windows import INDEX
        for profile in ('MapProfile.json','EndlessProfile.json'):
            path=target/profile
            data=json.loads(path.read_bytes())
            if profile=='MapProfile.json':
                points=data['points']['5c086a66']
                assert all(points[key]+28==at for key,at in POINTS.items())
                points.update(POINTS)
                assert {city['reslist'][0] for city in data['cities'].values()}==PRELOAD.keys()
                for city in data['cities'].values():
                    city['reslist'][1:]=PRELOAD[city['reslist'][0]]
            data['origin_indices']=data['indices']
            data['indices']={k:INDEX[k] for k in data['origin_indices']}
            path.write_text(json.dumps(data,separators=(',',':'),sort_keys=True)+'\n')
    finally:
        sys.path.pop(0)
    (root/'LEEME.txt').write_bytes((HERE/'LEEME.txt').read_bytes().replace(b'@RELEASE@',RELEASE.encode()))
    assert hashlib.sha256(loader.read_bytes()).hexdigest()==UAL
    with zipfile.ZipFile(loader) as archive:
        (folder/'dinput8.dll').write_bytes(archive.read('dinput8.dll'))
    (folder/'dinput8.ini').write_bytes((HERE/'dinput8.ini').read_bytes())
    license_text=(HERE/'LICENSE-UAL.txt').read_bytes()
    assert hashlib.sha256(license_text).hexdigest()==LICENSE
    (root/'LICENSE-UAL.txt').write_bytes(license_text)
    assert RELEASE in (target/'release.py').read_text() and RELEASE in (root/'LEEME.txt').read_text()
    compile_asi(headers,root/'FrostFramework.asi')
    manifest={p.relative_to(folder).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
              for p in sorted(folder.rglob('*')) if p.is_file()}
    (root/'Package.json').write_text(json.dumps(dict(release=RELEASE,build=12,core_build=package['build'],files=manifest),indent=2)+'\n')
    return folder


if __name__=='__main__':
    if not __debug__:raise SystemExit('Run the packager without -O to validate its inputs.')
    sys.path.insert(0,str(HERE))
    from check_update import audit
    mac,python,loader,headers,out=map(Path,sys.argv[1:])
    dest=out/('FrostFramework-'+RELEASE+'-Windows.zip')
    with tempfile.TemporaryDirectory() as work:
        pack(assemble(Path(work),mac,python,loader,headers),dest,relative_to_folder=True)
    audit(dest)
    expected = 'd43dee06be8ea2281d41d7b600416b41e64fcc39347e46bb83dc0bc06b6b02de'
    if hashlib.sha256(dest.read_bytes()).hexdigest() != expected:
        raise ValueError('Windows ZIP differs from the tested release.')
    print(dest,hashlib.sha256(dest.read_bytes()).hexdigest())
