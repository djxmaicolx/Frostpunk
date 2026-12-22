"""Dos mods independientes para el host x64 de FrostFramework 0.6 b12."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
FRAMEWORK_SOURCE = HERE.parents[1]
TOOLS = {'FrostMapEditor': 'Map', 'FrostTrainer': 'Trainer'}
VERSION = '0.1.0'
FRAMEWORK = 'f99d7a32103ceadfd749f5af5aa3c4b9b5619a1203e66519f8076ec44b174c32'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def compile_panel(ident, tool_sha, output):
    if ident not in TOOLS or len(tool_sha) != 64 or bytes.fromhex(tool_sha).hex() != tool_sha:
        raise ValueError('Identidad del panel incorrecta.')
    subprocess.run(['zig', 'cc', '-target', 'x86_64-windows-gnu', '-Os', '-s', '-Wall', '-Werror',
                    '-I..', '-shared', '-DTOOL_SHA="' + tool_sha + '"',
                    *(['-DTRAINER'] if ident == 'FrostTrainer' else []),
                    'panel.c', '-lbcrypt', '-luser32', '-lgdi32', '-o', str(output.resolve())],
                   cwd=HERE, check=True)


def command(action, pin, tool_hash):
    # Se comprueba el archivo antes de importar su código. La orden no toma
    # la huella de una copia de mod.json que se haya podido editar.
    verify = ("import hashlib,pathlib,runpy,sys; p='Tool.pyz'; "
              f"hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()=='{tool_hash}' "
              "or sys.exit('Tool.pyz modificado. Vuelve a extraer el ZIP.'); "
              "runpy.run_path(p,run_name='__main__')")
    lines = ['@echo off', 'setlocal DisableDelayedExpansion', 'cd /d "%~dp0" || exit /b 1',
             'if not exist "..\\..\\Runtime\\python.exe" (echo Extrae la carpeta del mod en FrostFramework\\Mods. & pause & exit /b 1)',
             f'"..\\..\\Runtime\\python.exe" -IB -X utf8 -c "{verify}" {action} {pin}',
             'if errorlevel 1 (pause & exit /b 1)']
    if action != 'open':
        lines.append('pause')
    lines.append('exit /b 0')
    return ('\r\n'.join(lines) + '\r\n').encode('ascii')


def assemble(ident, work, exe, manifest):
    src = HERE / TOOLS[ident]
    folder = work / ident
    folder.mkdir()
    tool = folder / 'Tool.pyz'
    paths = [HERE / '__main__.py', HERE / 'utility.py',
             *(src / name for name in ('tool.py', 'index.html', 'panel.js', 'style.css'))]
    if ident == 'FrostMapEditor':
        paths.append(src / 'terrain.js')
        paths.extend(FRAMEWORK_SOURCE / 'Mods/FrostMapEditor' / name
                     for name in ('project.py', 'project_terrain.py', 'structures.py'))
    with zipfile.ZipFile(tool, 'x') as archive:
        for path in sorted(paths):
            data = path.read_bytes()
            if path.name == 'utility.py' and manifest.encode() not in data:
                raise ValueError('El auxiliar no corresponde a b12.')
            if path.suffix == '.py':
                compile(data, path.name, 'exec')
            if any(word in data for word in (b'/Users/', b'/Volumes/', b'/private/tmp', b'Frostpunk-Research')):
                raise ValueError('Ruta de desarrollo en ' + path.name)
            item = zipfile.ZipInfo(path.name, (2026, 12, 22, 0, 0, 0))
            item.create_system = 3
            archive.writestr(item, data, zipfile.ZIP_DEFLATED, compresslevel=9)
    if tool.stat().st_size > 1048576:
        raise ValueError('El auxiliar supera el límite del panel.')
    tool_hash = digest(tool.read_bytes())
    # El enlazador puede dejar una biblioteca de importación junto a la DLL.
    dll = work / 'mod.dll'
    compile_panel(ident, tool_hash, dll)
    dll.rename(folder / dll.name)
    spec = dict(id=ident, version=VERSION, type='native', api=1, game_uuid=exe,
                sha256=digest((folder / dll.name).read_bytes()), tool_sha256=tool_hash)
    raw = (json.dumps(spec, indent=2, sort_keys=True) + '\n').encode()
    (folder / 'mod.json').write_bytes(raw)
    for name, action in [('Activar', 'enable'), ('Desactivar', 'disable'), ('Abrir', 'open')]:
        (folder / (name + '.cmd')).write_bytes(command(action, digest(raw), tool_hash))
    guide = (HERE / 'LEEME.txt').read_text(encoding='utf-8').format(ident=ident, version=VERSION)
    guide += '\n' + (src / 'LEEME.txt').read_text(encoding='utf-8')
    (folder / 'LEEME.txt').write_bytes(guide.replace('\n', '\r\n').encode('utf-8'))
    return folder


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('framework', type=Path, help='ZIP de FrostFramework 0.6 Windows x64 b12')
    parser.add_argument('output', type=Path, help='Directorio de salida')
    parser.add_argument('--only', choices=TOOLS)
    args = parser.parse_args()
    if digest(args.framework.read_bytes()) != FRAMEWORK:
        raise ValueError('Se requiere la entrega original de b12.')
    with zipfile.ZipFile(args.framework) as z:
        manifest = digest(z.read('FrostFramework/Package.json'))
        for name in ('ModAPI.h', 'Runtime/city_windows.py'):
            if z.read('FrostFramework/' + name) != (HERE.parent / Path(name).name).read_bytes():
                raise ValueError('Contrato de b12 modificado · ' + name)
    # Solo se necesita la identidad fijada por el lector de Steam.
    import ast
    tree = ast.parse((HERE.parent / 'city_windows.py').read_bytes())
    exe, = [ast.literal_eval(node.value) for node in tree.body if isinstance(node, ast.Assign)
            and any(isinstance(t, ast.Name) and t.id == 'EXE' for t in node.targets)]
    spec = importlib.util.spec_from_file_location('unified_build', UNIFIED / 'build.py')
    unified = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(unified)
    args.output.mkdir(exist_ok=True, parents=True)
    for ident in ([args.only] if args.only else TOOLS):
        dest = unified.destination(f'{ident}-{VERSION}-Windows.zip', args.output)
        with tempfile.TemporaryDirectory() as work:
            folder = assemble(ident, Path(work), exe, manifest)
            unified.pack(folder, dest)
            print(dest, digest(dest.read_bytes()))


if __name__ == '__main__':
    main()
