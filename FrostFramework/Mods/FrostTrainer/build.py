"""Build the two native modules and pack one FrostTrainer download on macOS."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

SOURCE = Path(__file__).resolve().parent
FRAMEWORK = SOURCE.parents[1]
WINDOWS_GAME = '031dbfe529256b7bf532aa11bfaf8ef75ef0618aa0492a970e532566342ba19d'


def run(*args):
    subprocess.run(args, cwd=SOURCE, check=True)


def build(output):
    spec = json.loads((SOURCE / 'mod.json').read_bytes())
    if spec['id'] != 'FrostTrainer' or spec['api'] != 1:
        raise ValueError('Unexpected Trainer metadata')
    dest = output / f"FrostTrainer-{spec['version']}.zip"
    with tempfile.TemporaryDirectory() as directory:
        mac = Path(directory) / 'mod.dylib'
        win = Path(directory) / 'mod.dll'
        run('/usr/bin/clang', '-arch', 'x86_64', '-dynamiclib', '-fobjc-arc', '-fblocks',
            '-mmacosx-version-min=10.13', '-O2', '-Wall', '-Wextra', '-Werror',
            '-I', FRAMEWORK / 'Developer/AppEntry/Native', SOURCE / 'Mod.m',
            '-framework', 'Cocoa', '-framework', 'QuartzCore',
            '-install_name', '@rpath/FrostTrainer.dylib', '-o', mac)
        run('/usr/bin/codesign', '--sign', '-', '--timestamp=none', mac)
        run('/usr/bin/codesign', '--verify', '--strict', mac)
        run('zig', 'cc', '-target', 'x86_64-windows-gnu', '-O2', '-DNDEBUG', '-s',
            '-shared', '-Wall', '-Werror', '-Wno-unused-function', SOURCE / 'ModWindows.c',
            '-luser32', '-lgdi32', '-o', win)
        files = {path.name: path.read_bytes() for path in (win, mac)}
        spec['sha256'] = sha256(files['mod.dylib']).hexdigest()
        spec['windows'] = dict(game_uuid=WINDOWS_GAME, sha256=sha256(files['mod.dll']).hexdigest())
        files['mod.json'] = (json.dumps(spec, indent=2, ensure_ascii=False) + '\n').encode()
        with ZipFile(dest, 'x') as archive:
            for name, data in sorted(files.items()):
                entry = ZipInfo('FrostTrainer/' + name, (2026, 12, 13, 0, 0, 0))
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, data, compress_type=ZIP_DEFLATED, compresslevel=9)
    print(dest, sha256(dest.read_bytes()).hexdigest())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='Existing output directory')
    build(parser.parse_args().output)
