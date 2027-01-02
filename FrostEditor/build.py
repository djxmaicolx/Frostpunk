"""Rebuild FrostEditor 0.40.0 for Apple silicon from this checkout and its release inputs."""
import argparse
from pathlib import Path
import plistlib
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

from Build.audit_bundle import audit
from Build.framework_profile import check_archives, check_resources, release_inputs
from Build.authoring import resources as authoring_resources
from Build.behavior_contract import bundle, bundle_types
from Build.blocks_bundle import bundle_blocks
from Build.languages import resources as language_resources

SOURCE = Path(__file__).resolve().parent
ROOT = SOURCE.parent
SDK = ROOT / 'sdk'
FRAMEWORK = ROOT / 'FrostFramework'
NAME = 'FrostEditor-0.40.0'


def creator_data(archive, dest):
    """Reuse only the author's model, tracks and procedural textures."""
    prefix = NAME + '.app/Contents/Resources/Creator/'
    dest.mkdir()
    with zipfile.ZipFile(archive) as package:
        for record in package.infolist():
            if not record.filename.startswith(prefix):
                continue
            name = record.filename[len(prefix):]
            if (not name or Path(name).name != name or '\\' in name
                    or Path(name).suffix not in {'.vertices', '.tracks', '.bc3'}
                    or stat.S_ISLNK(record.external_attr >> 16) or record.file_size > 16 * 1024**2):
                raise ValueError('Unexpected Creator resource')
            with (dest / name).open('xb') as output:
                output.write(package.read(record))


def run(*cmd):
    subprocess.run(cmd, cwd=SOURCE, check=True)


def resources(res, args):
    for directory, extensions in [('Readers', {'.py', '.js', '.json'}),
                                  ('Trees', {'.js', '.html', '.css'}),
                                  ('Behaviors', {'.js', '.html', '.css'})]:
        (res / directory).mkdir()
        for file in (SOURCE / directory).iterdir():
            if file.is_symlink() or file.suffix not in extensions:
                continue
            if file.suffix == '.json' and file.name not in ('Layout.json', 'BuildingLayout.json', 'ConfigLayout.json'):
                continue
            shutil.copyfile(file, res / directory / file.name)
    for name in ('project.js', 'editor_tool.py', 'campaign_export.py', 'convert_mesh.py', 'prepare.py', 'installation.py',
                 'resources.py', 'map_assets.py', 'tree_assets.py', 'vanilla_assets.py', 'world_assets.py',
                 'menu_panels.py', 'menu_recipe.py', 'menu_catalog.py', 'references.py', 'City3D.js',
                 'City3D.html', 'system_recipes.py', 'map_exchange.py'):
        shutil.copyfile(SOURCE / name, res / name)
    for name in ('city_scene.py', 'export_map.py', 'Systems.json'):
        shutil.copyfile(SOURCE / 'Build' / name, res / name)
    for kind, filename in [('lab', 'BehaviorLab'), ('editor', 'BehaviorCity.dylib')]:
        run(sys.executable, '-B', SDK / 'Behaviors/build.py', kind, res / filename)
        run('codesign', '--force', '--sign', '-', res / filename)
    shutil.copyfile(SDK / 'Behaviors/LICENSE-Lua.txt', res / 'LICENSE-Lua.txt')
    (res / 'Build').mkdir()
    for module in ('Originals', 'ButtonLayers', 'PanelTree', 'RecipeDrawing', 'PanelRecipes', 'PanelResources'):
        shutil.copyfile(SOURCE / 'Build' / (module + '.py'), res / 'Build' / (module + '.py'))
    for name in ('layers.py', 'framing.js', 'Exploration.html', 'Exploration.css', 'Exploration.js', 'Relief.js'):
        shutil.copyfile(SOURCE / 'Build' / name, res / 'Build' / name)
    shutil.copyfile(FRAMEWORK / 'building_profile.py', res / 'Build/building_profile.py')
    for module in ('project', 'project_terrain', 'canvas'):
        shutil.copyfile(FRAMEWORK / 'Mods/FrostMapEditor' / (module + '.py'), res / 'Build' / (module + '.py'))
    (res / 'Authoring.plist').write_bytes(authoring_resources())
    (res / 'UIEnglish.plist').write_bytes(language_resources(SOURCE))
    creator_data(args.assets, res / 'Creator')
    release_inputs(args.assets, res)
    bundle(args.framework, res)
    bundle_types(args.framework, res)
    bundle_blocks(SOURCE, res, args.framework)
    check_resources(res, args.framework)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True, help='New .app path in a writable directory')
    parser.add_argument('--debug', action='store_true', help='Disable Swift optimizations')
    parser.add_argument('--assets', type=Path, default=ROOT / 'downloads' / (NAME + '-macOS.zip'),
                        help='FrostEditor build 99 ZIP containing the reviewed model, atlas and compatibility modules')
    parser.add_argument('framework', nargs='?', type=Path, default=ROOT / 'downloads/FrostFramework-0.6-macOS.zip')
    args = parser.parse_args()
    dest = args.output.absolute()
    if dest.suffix != '.app' or dest.is_symlink() or dest.exists() or not dest.parent.is_dir():
        parser.error('Choose an unused .app path in an existing directory.')
    check_archives(args.assets, args.framework)
    with tempfile.TemporaryDirectory(dir=dest.parent, prefix='.frosteditor-') as temp:
        tmp = Path(temp)
        app = tmp / dest.name
        contents = app / 'Contents'
        res = contents / 'Resources'
        exe = contents / 'MacOS/FrostEditor'
        res.mkdir(parents=True)
        exe.parent.mkdir()
        resources(res, args)
        cache = tmp / 'swift-cache'
        helper = exe.parent / 'Thumbnails'
        run('swiftc', '-O', '-target', 'arm64-apple-macosx14.0', '-module-cache-path', cache,
            'Build/Thumbnails.swift', '-o', helper)
        run('codesign', '--force', '--sign', '-', helper)
        info = dict(CFBundleName='FrostEditor', CFBundleDisplayName='FrostEditor',
                    CFBundleIdentifier='local.frostframework.FrostEditor.astra',
                    CFBundleExecutable='FrostEditor', CFBundlePackageType='APPL',
                    CFBundleShortVersionString='0.40.0', CFBundleVersion='99',
                    CFBundleDevelopmentRegion='es', CFBundleLocalizations=['es', 'en'],
                    CFBundleIconFile='FrostEditor', NSHighResolutionCapable=True,
                    LSMinimumSystemVersion='14.0', NSPrincipalClass='NSApplication')
        (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
        icons = tmp / 'FrostEditor.iconset'
        icons.mkdir()
        run('swift', '-module-cache-path', cache, 'Build/Icon.swift', icons)
        run('iconutil', '-c', 'icns', icons, '-o', res / 'FrostEditor.icns')
        excluded = {'MetalInteraction.swift', 'MetalOverlay.swift', 'MetalMap.swift', 'Liquid.swift', 'LiquidWater.swift'}
        run('swiftc', '-Onone' if args.debug else '-O', '-j', '6', '-swift-version', '5',
            '-target', 'arm64-apple-macosx14.0', '-module-cache-path', cache, '-D', 'FROST_EDITOR_APP',
            *sorted(p for p in SOURCE.glob('*.swift') if p.name not in excluded), '-o', exe)
        run('codesign', '--force', '--sign', '-', app)
        run('codesign', '--verify', '--strict', '--deep', app)
        audit(app)
        app.rename(dest)
        print(dest)


if __name__ == '__main__':
    main()
