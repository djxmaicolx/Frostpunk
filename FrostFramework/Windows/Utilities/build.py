"""Build the in-process Windows map editor against FrostFramework 0.6."""
import argparse
import ast
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
FRAMEWORK_SOURCE = HERE.parents[1]
sys.path.insert(0, str(FRAMEWORK_SOURCE))
from package import pack

VERSION = '0.1.0'
FRAMEWORK = 'a2fd870209061c6ed6a77755fa7ecdb44df624f11a88cd979a2b3772522c9647'
MANIFEST = 'bc6610cf535e6b9b842453008b17f77e98b0a67c64f8c021dc3a5fa2fa0fe6e4'
MAP = 'e9332a16669deceaad724ba7a9a036bbd13c5499170280d06d26f9cb5a7fd206'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def integrated_map(work, exe):
    """The embedded runtime verifies four files before opening the panel."""
    folder = work / 'FrostMapEditor'
    folder.mkdir()
    src = HERE / 'Map'
    html = (src / 'index.html').read_text()
    terrain = '  <script defer src="terrain.js"></script>\n'
    if html.count(terrain) != 1:
        raise ValueError('Unexpected terrain script tag')
    assets = {
        'tool.py': (src / 'tool.py').read_bytes(),
        'style.css': (src / 'style.css').read_bytes(),
        'index.html': html.replace(terrain, '').encode(),
        'panel.js': (src / 'terrain.js').read_bytes() + b'\n' + (src / 'panel.js').read_bytes(),
    }
    compile(assets['tool.py'], 'tool.py', 'exec')
    for name, body in assets.items():
        (folder/name).write_bytes(body)
    dll = folder/'mod.dll'
    subprocess.run(['zig', 'cc', '-target', 'x86_64-windows-gnu', '-Os', '-s', '-Wall', '-Werror',
                    '-I..', '-shared', '-DIN_PROCESS', 'panel.c', '-luser32', '-lgdi32',
                    '-o', str((work/'mod.dll').resolve())],cwd=HERE, check=True)
    (work/'mod.dll').rename(dll)
    spec = dict(id=folder.name, version=VERSION, type='native', api=1, game_uuid=exe,
                sha256=digest(dll.read_bytes()),panel={k:digest(v) for k,v in assets.items()})
    (folder/'mod.json').write_text(json.dumps(spec, indent=2, sort_keys=True)+'\n')
    return folder


def main():
    if not __debug__:
        raise SystemExit('Run the packager without -O to validate its inputs.')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('framework', type=Path, help='FrostFramework 0.6 Windows x64 ZIP')
    parser.add_argument('output', type=Path, help='Output directory')
    parser.add_argument('--only', choices=['FrostMapEditor', 'FrostTrainer'], default='FrostMapEditor')
    args = parser.parse_args()
    if digest(args.framework.read_bytes()) != FRAMEWORK:
        raise ValueError('Expected the matching FrostFramework Windows ZIP.')
    with zipfile.ZipFile(args.framework) as z:
        if digest(z.read('FrostFramework/Package.json')) != MANIFEST:
            raise ValueError('Unexpected Windows manifest.')
        for name in ('ModAPI.h', 'Runtime/city_windows.py'):
            if z.read('FrostFramework/' + name) != (HERE.parent / Path(name).name).read_bytes():
                raise ValueError('Framework source mismatch in ' + name)
    args.output.mkdir(exist_ok=True, parents=True)
    if args.only == 'FrostTrainer':
        builder = FRAMEWORK_SOURCE / 'Mods/FrostTrainer/build.py'
        subprocess.run([sys.executable, '-IB', builder, args.output], check=True)
        return
    tree = ast.parse((HERE.parent / 'city_windows.py').read_bytes())
    exe, = [ast.literal_eval(node.value) for node in tree.body if isinstance(node, ast.Assign)
            and any(isinstance(t, ast.Name) and t.id == 'EXE' for t in node.targets)]
    dest = args.output / f'FrostMapEditor-{VERSION}-Windows.zip'
    with tempfile.TemporaryDirectory() as work:
        pack(integrated_map(Path(work), exe), dest)
    if digest(dest.read_bytes()) != MAP:
        raise ValueError('Map editor ZIP differs from the reference release.')
    print(dest, MAP)


if __name__ == '__main__':
    main()
