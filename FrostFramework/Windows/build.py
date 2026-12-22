"""Empaqueta el núcleo de datos común, el adaptador x64 y su arranque desde Steam."""
from pathlib import Path
import hashlib,json,sys,tempfile,zipfile,subprocess
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from package import pack, RELEASE as CORE_RELEASE

RELEASE=CORE_RELEASE
# ThirteenAG/Ultimate-ASI-Loader · v10.1.4 · Ultimate-ASI-Loader-NoPDB_x64.zip
UAL='d16e0fccf13b92c07baf41ef5b3394a085a03027f07186a1fc44085c574ca461'
LICENSE='ceca73c504e39084b0b80d2a437aea9988313d1915418d3c629c3e4a8313f5a1'


# https://www.python.org/downloads/release/python-31312/ · Windows embeddable package (64-bit)
PYTHON='76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0'
CORE='mods integration gameplay_resources frostcity frostmaps frostmesh frostendless frostsnow frostroles menu_catalog tree_scenarios tree_society tree_tables frost_ids'.split()


# Las extensiones de plataforma ya forman parte del mismo núcleo verificado de Mac.
SHARED='integration gameplay_resources frostupdates frostmenu frostterrain frostmesh frostmaps frostroles frostendless menu_templates'.split()
CORE=sorted(set(CORE+SHARED+'frost_ui frosttrees menu_recipe recipe_reader recipe_roundtrip ui tree_abilities tree_agent_statistics tree_difficulty tree_dilemmas tree_economy tree_effects tree_gameevents tree_modifiers'.split()))
PROFILES='EndlessProfile GameplayAccelerated GameplayExtended GameplayProfile GameplayRange GameplayResearch MapProfile TerrainProfile TreeProfile'.split()


# Colección Templates de cada ResourceList en Steam 20303936. check_core
# vuelve a medir cada límite sobre los miembros originales verificados.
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

# En Al límite, los cuerpos de estas siete entidades empiezan 28 bytes después.
# Se comprueban por GUID y posición, no por el desplazamiento de otra edición.
POINTS={'0a7404fed5fc8db0ca4e9fff8295c583':331467,'1e36a6bc1bb65a8c2b48dc5c76a6730f':326446,
        '2addd6acbc050888f149ba2fd744b275':330567,'5fb1837a31a96b89a74b333378c53bf4':334367,
        '9d66eb3e75dd0dafc0455488bc41c41a':327566,'bd7b216b5c5119aa104e51f7c8bce8b9':333027,
        'f9e9a66c43c020a7c6421225a13ed520':328466}


def assemble(folder,mac,python,loader):
    root=folder/'FrostFramework'
    target=root/'Runtime'
    target.mkdir(parents=True)
    (root/'Mods').mkdir()
    (root/'updates').mkdir()
    (root/'updates/ejemplo.disabled').mkdir()
    (root/'updates/ejemplo.disabled/LEEME.txt').write_text('Usa carpetas con update.json para Steam 1.6.2.\n')
    (root/'Mods/LEEME.txt').write_text('Un ZIP de FrostCity y carpetas de mods compatibles. Consulta LEEME.txt.\n')
    assert hashlib.sha256(python.read_bytes()).hexdigest()==PYTHON
    with zipfile.ZipFile(python) as archive:
        for name in archive.namelist():
            assert Path(name).name==name
            if name in ('python.exe','python313.dll','python3.dll','vcruntime140.dll','vcruntime140_1.dll',
                        'python313.zip','python313._pth','LICENSE.txt','libffi-8.dll','_ctypes.pyd','_socket.pyd',
                        'select.pyd','pyexpat.pyd','unicodedata.pyd','_bz2.pyd','_lzma.pyd','_uuid.pyd','_decimal.pyd'):
                (target/name).write_bytes(archive.read(name))
    with zipfile.ZipFile(mac) as archive:
        package=json.loads(archive.read('FrostFramework/Tools/Package.json'))
        assert package['release']==CORE_RELEASE and package['build']==12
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
            dst.write_bytes(raw)
    assert '[FFBOOT] FrostFramework '+RELEASE+'"' in (root/'loader.lua').read_text()
    (target/'release.py').write_text('RELEASE='+repr(RELEASE)+'\n')
    sdk=HERE.parents[1]/'sdk/Behaviors'
    with tempfile.TemporaryDirectory() as objects:
        dll=Path(objects)/'Behaviors.dll'
        subprocess.run([sys.executable,'-IB',sdk/'build.py','plugin',dll],check=True)
        (target/'Behaviors.dll').write_bytes(dll.read_bytes())
    (target/'LICENSE-Lua.txt').write_bytes((sdk/'LICENSE-Lua.txt').read_bytes())
    (root/'ModAPI.h').write_bytes((HERE/'ModAPI.h').read_bytes())
    for name in ('city_windows.py','runtime.py','platform_windows.py','update_windows.py','Steam20303936.json','BuildingWindows.json'):
        (target/name).write_bytes((HERE/name).read_bytes())
    # Los lectores de modelos, funciones e Infinito también verifican índices
    # directamente, fuera de members(). Conservar las huellas de autoría.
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
    (root/'Actualizar.cmd').write_bytes(('@echo off\r\nsetlocal\r\nif "%~1"=="" exit /b 1\r\n'
        '"%~dp0Runtime\\python.exe" -I -B -X utf8 "%~dp0Runtime\\update_windows.py" "%~f1"\r\npause\r\n').encode())
    for name,action in [('Iniciar','start'),('Retirar','remove'),('Preparar','prepare'),('Comprobar','check')]:
        script='@echo off\nsetlocal\ncd /d "%~dp0" || exit /b 1\n"Runtime\\python.exe" -I -B -X utf8 "Runtime\\runtime.py" '+action+'\nif errorlevel 1 (\n  pause\n  exit /b 1\n)\n'
        if action!='start':script+='pause\n'
        (root/(name+'.cmd')).write_bytes(script.replace('\n','\r\n').encode('ascii'))
    (root/'LEEME.txt').write_bytes((HERE/'LEEME.txt').read_bytes().replace(b'@RELEASE@',RELEASE.encode()))
    assert hashlib.sha256(loader.read_bytes()).hexdigest()==UAL
    with zipfile.ZipFile(loader) as archive:
        (folder/'dinput8.dll').write_bytes(archive.read('dinput8.dll'))
    (folder/'dinput8.ini').write_bytes((HERE/'dinput8.ini').read_bytes())
    license_text=(HERE/'LICENSE-UAL.txt').read_bytes()
    assert hashlib.sha256(license_text).hexdigest()==LICENSE
    (root/'LICENSE-UAL.txt').write_bytes(license_text)
    assert RELEASE in (target/'release.py').read_text() and RELEASE in (root/'LEEME.txt').read_text()
    with tempfile.TemporaryDirectory() as native:
        plugin=Path(native)/'FrostFramework.asi'
        subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-Os','-s','-Wall','-Werror',
                        '-shared','startup.c','-luser32','-o',str(plugin)],cwd=HERE,check=True)
        (root/plugin.name).write_bytes(plugin.read_bytes())
    manifest={p.relative_to(folder).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
              for p in sorted(folder.rglob('*')) if p.is_file()}
    (root/'Package.json').write_text(json.dumps(dict(release=RELEASE,build=package['build'],files=manifest),indent=2)+'\n')
    return folder


if __name__=='__main__':
    mac,python,loader,out=map(Path,sys.argv[1:])
    dest=out/f'FrostFramework-{RELEASE}-b12-Windows.zip'
    with tempfile.TemporaryDirectory() as work:
        pack(assemble(Path(work),mac,python,loader),dest,relative_to_folder=True)
    print(dest,hashlib.sha256(dest.read_bytes()).hexdigest())
