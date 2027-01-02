"""Banco PE. Uso: python3 -IB check_panel.py ZIP-b12 [wine --bottle Frost05]."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from legacy_checks import FRAMEWORK, compile_panel, digest


def check(package, work, runner):
    assert digest(package.read_bytes()) == FRAMEWORK
    with zipfile.ZipFile(package) as archive:
        for name in archive.namelist():
            if name.startswith('FrostFramework/Runtime/'):
                archive.extract(name, work)
    home = work / 'FrostFramework'
    active = home / 'Active'
    active.mkdir()
    # El auxiliar del banco no abre navegador y no lee recursos de Steam.
    for slot, ident in ((0, 'FrostMapEditor'), (2, 'FrostTrainer')):
        mod = home / 'Mods' / ident
        mod.mkdir(parents=True)
        path = mod / 'Tool.pyz'
        with zipfile.ZipFile(path, 'x') as archive:
            archive.writestr('__main__.py', f"""
import os, sys, time
from pathlib import Path
assert sys.argv[1:] == ['--parent', str(os.getppid())]
assert Path(sys.argv[0]).parent.name == '{ident}'
assert sys.flags.isolated and sys.flags.utf8_mode and sys.dont_write_bytecode
print('Inicio de prueba', flush=True)
Path('{ident}.ok').touch(exist_ok=False)
for _ in range(600):
    if Path('done').exists():
        break
    time.sleep(.025)
else:
    raise TimeoutError()
""")
        compile_panel(ident, digest(path.read_bytes()), active / f'Mod-{slot}.dll')
        if not slot:
            path.rename(home / 'map.pyz')
            path.write_bytes(b'alterado')

    def compile_pe(name, *args):
        subprocess.run(['zig', 'cc', '-target', 'x86_64-windows-gnu', '-Os', '-s', '-Wall',
                        '-Werror', '-I..', *args, '-o', home / name], cwd=HERE, check=True)

    def run(*args):
        result = subprocess.run([*runner, *args], cwd=home, stdout=subprocess.PIPE, timeout=40)
        print(result.stdout.decode('ascii'), end='', flush=True)
        result.check_returncode()
        return result.stdout.splitlines()

    compile_pe('Probe.exe', 'bench_panel.c', '-luser32')
    lines = run(home / 'Probe.exe')
    assert lines.count(b'UTILITY TOOL INVALID') == 1 and b'PANELS OK' in lines
    assert not any(b'ERROR' in line or b'FAILED' in line for line in lines)
    compile_pe('Clock.exe', '../bench_clock.c')
    first, second, result = run(home / 'Clock.exe')
    assert result == b'CLOCK OK' and 'coal' not in json.loads(first) and json.loads(second)['coal'] == 100
    (home / 'clock.txt').write_bytes(first + b'\n' + second + b'\n')
    compile_pe('Active/Clock.dll', '-DTRAINER', '-DFF_TEST_CLOCK', '-DTOOL_SHA=""', '-shared',
               'bench_panel.c', '-lbcrypt', '-luser32', '-lgdi32')
    assert b'STOCKS OK' in run(home / 'Probe.exe', 'clock')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='FrostPanel ') as folder:
        check(Path(sys.argv[1]), Path(folder), sys.argv[2:])
