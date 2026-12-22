"""Compila FrostEditor para el Mac local. Sustituye solo su propio paquete verificado."""
import sys, plistlib, subprocess, shutil, tempfile
from pathlib import Path
src=Path(__file__).resolve().parent
import argparse
from Build.audit_bundle import audit
parser=argparse.ArgumentParser()
parser.add_argument('--output',type=Path,required=True,help='Destino de desarrollo aislado (.app)')
parser.add_argument('--check-readers',action='store_true',help='Probar solo los lectores en un temporal aislado')
parser.add_argument('--debug',action='store_true',help='Compilación rápida sin optimizar')
parser.add_argument("--framework-b7", type=Path, required=True, help="Local b7 framework ZIP")
parser.add_argument("--framework-b8", type=Path, required=True, help="Local b8 framework ZIP")
parser.add_argument("--creator-input", type=Path, required=True, help="Local Creator reference ZIP")
args=parser.parse_args()
dest=args.output.absolute()
if dest.suffix!='.app' or dest.is_symlink() or dest.resolve().parent == src:
    parser.error('Elige un destino .app aislado fuera de la carpeta de entregas.')

identity='local.frostframework.FrostEditor.astra'
def run(*cmd):subprocess.run(cmd,cwd=src,check=True)
with tempfile.TemporaryDirectory(dir=dest.parent,prefix=".frosteditor-") as temp:
    tmp=Path(temp)
    app=tmp/dest.name
    contents=app/'Contents'
    res=contents/'Resources'
    exe=contents/'MacOS'/'FrostEditor'
    res.mkdir(parents=True)
    exe.parent.mkdir()
    for directory,extensions in [('Readers',{'.py','.js','.json'}),('Trees',{'.js','.html','.css'}),('Behaviors',{'.js','.html','.css'})]:
        (res/directory).mkdir()
        for file in (src/directory).iterdir():
            if file.suffix in extensions and not file.is_symlink() and (file.suffix!='.json' or file.name in ('Layout.json','BuildingLayout.json','ConfigLayout.json')):
                shutil.copyfile(file,res/directory/file.name)
    for name in ('project.js','editor_tool.py','convert_mesh.py','prepare.py','installation.py',
                 'resources.py','map_assets.py','tree_assets.py','vanilla_assets.py','world_assets.py',
                 'menu_panels.py','menu_recipe.py','menu_catalog.py','references.py','City3D.js','City3D.html'):
        shutil.copyfile(src/name,res/name)
    shutil.copyfile(src.parent/'FrostFramework/Developer/AppEntry/frostsnow.py',res/'frostsnow.py')
    shutil.copyfile(src/'Build/city_scene.py',res/'city_scene.py')
    run("python3.12","-B",src.parent/"sdk/Behaviors/build.py","lab",res/"BehaviorLab")
    run("codesign","--force","--sign","-",res/"BehaviorLab")
    run("python3.12","-B",src.parent/"sdk/Behaviors/build.py","editor",res/"BehaviorCity.dylib")
    run("codesign","--force","--sign","-",res/"BehaviorCity.dylib")
    shutil.copyfile(src.parent/"sdk/Behaviors/LICENSE-Lua.txt",res/"LICENSE-Lua.txt")
    (res/'Build').mkdir()
    for module in ('Originals','ButtonLayers','PanelTree','RecipeDrawing','PanelRecipes','PanelResources'):
        shutil.copyfile(src/'Build'/(module+'.py'),res/'Build'/(module+'.py'))
    for module in ('building_profile',):
        shutil.copyfile(src.parent/'FrostFramework'/(module+'.py'),res/'Build'/(module+'.py'))
    from Build.creator_motion import extract
    extract(args.creator_input.resolve(),res/'Creator')
    from Build.behavior_contract import bundle
    bundle(args.framework_b7.resolve(),res)
    from Build.behavior_contract import bundle_types
    bundle_types(args.framework_b8.resolve(),res)
    helper=exe.parent/'Thumbnails'
    run('swiftc','-O','-target','arm64-apple-macosx14.0','-module-cache-path','/private/tmp/frostnative-cache',
        'Build/Thumbnails.swift','-o',helper)
    run('codesign','--force','--sign','-',helper)
    if args.check_readers:
        subprocess.run(['/usr/bin/python3','-IB',res/'prepare.py'],cwd='/',check=True,
                       env={'PATH':'/usr/bin:/bin','HOME':str(Path.home()),'LANG':'en_US.UTF-8'})
        raise SystemExit(0)
    plist=dict(CFBundleName='FrostEditor',CFBundleDisplayName='FrostEditor',CFBundleIdentifier=identity,
               CFBundleExecutable='FrostEditor',CFBundlePackageType='APPL',CFBundleShortVersionString='0.39.0',
               CFBundleVersion='60',CFBundleDevelopmentRegion='es',CFBundleLocalizations=['es'],CFBundleIconFile='FrostEditor',
               NSHighResolutionCapable=True,LSMinimumSystemVersion='14.0',NSPrincipalClass='NSApplication')
    (contents/'Info.plist').write_bytes(plistlib.dumps(plist))
    icons=tmp/'FrostEditor.iconset'
    icons.mkdir()
    run('swift','-module-cache-path','/private/tmp/frostnative-cache','Build/Icon.swift',icons)
    run('iconutil','-c','icns',icons,'-o',res/'FrostEditor.icns')
    run('swiftc','-Onone' if args.debug else '-O','-j','6','-swift-version','5','-target','arm64-apple-macosx14.0','-module-cache-path','/private/tmp/frostnative-cache',
        *sorted(src.glob('*.swift')),'-o',exe)
    run('codesign','--force','--sign','-',app)
    run('codesign','--verify','--strict','--deep',app)
    audit(app)
    old=tmp/'previous.app'
    if dest.exists():
        if dest.is_symlink() or plistlib.loads((dest/'Contents/Info.plist').read_bytes())['CFBundleIdentifier']!=identity:
            raise RuntimeError('La aplicación existente no coincide')
        dest.rename(old)
    try:app.rename(dest)
    except BaseException:
        if old.exists():old.rename(dest)
        raise
    print(dest)
