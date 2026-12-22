"""Arranque ASI de b12 con ambas utilidades en un banco desechable de CrossOver."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from check import TOOLS, digest, fixture


def check(game, package, output, folder, wine, bottle):
    if not os.environ.get('CX_BOTTLE_PATH') or not __debug__:
        raise RuntimeError('Usa una botella temporal de CrossOver y Python sin -O.')
    home, platform = fixture(game, package, output, folder)
    win = platform.win
    # Se compila aparte para que un fallo de Zig nunca deje en la ruta de
    # lanzamiento el PE original que fixture ha comprobado en la copia.
    probe = folder / 'Probe.exe'
    subprocess.run(['zig', 'cc', '-target', 'x86_64-windows-gnu', '-Os', '-s', '-Wall', '-Werror',
                    '-DDIRECTINPUT_VERSION=0x0800', 'bench.c', '-ldinput8', '-ldxguid', '-o', probe],
                   cwd=HERE.parent, check=True)
    test_id = digest(probe.read_bytes())
    assert test_id != win.EXE
    exe = probe.replace(folder / 'Frostpunk.exe')
    # Solo se ajusta la identidad del ejecutable en el lector y los manifiestos
    # de esta copia. El cargador ASI, las DLL y los dos Tool.pyz quedan intactos.
    reader = home / 'Runtime/city_windows.py'
    reader.write_text(reader.read_text().replace(win.EXE, test_id))
    config = {}
    for ident in TOOLS:
        manifest = home / 'Mods' / ident / 'mod.json'
        spec = json.loads(manifest.read_bytes())
        assert spec['game_uuid'] == win.EXE
        spec['game_uuid'] = test_id
        manifest.write_text(json.dumps(spec))
        config[ident] = dict(enabled=True, sha256=digest(manifest.read_bytes()))
    (home / 'Mods/Enabled.json').write_text(json.dumps(config))
    win.EXE = test_id
    files, report, dlls = platform.prepare(folder, home)
    assert report['native'] == list(TOOLS) and len(dlls) == 2
    assert digest(exe.read_bytes()) == test_id
    log = home / 'FrostFramework.log'
    active = home / 'Active'
    assert not log.exists() and not active.exists()
    process = subprocess.Popen([wine, '--bottle', bottle, '--dll', 'dinput8=n,b', exe],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, cwd=folder)

    def wait_for(*markers):
        deadline = time.monotonic() + 55
        while time.monotonic() < deadline:
            lines = log.read_bytes().decode(errors='replace') if log.exists() else ''
            assert 'ERROR' not in lines and 'FAILED' not in lines, lines
            if all(marker in lines for marker in markers):
                return lines
            if process.poll() not in (0, None):
                raise RuntimeError((lines, process.communicate(timeout=10)))
            time.sleep(.05)
        raise TimeoutError((markers, lines))

    ready = [ident + ' PANEL READY' for ident in TOOLS]
    try:
        wait_for('AUTO OK', *ready)
        receipt = json.loads((active / 'Session.json').read_bytes())
        assert receipt['report']['native'] == list(TOOLS)
        assert receipt['plugins'] == {f'Mod-{i}.dll': digest(raw) for i, raw in enumerate(dlls)}
        for i, raw in enumerate(dlls):
            assert raw == (active / f'Mod-{i}.dll').read_bytes()
        for name, raw in files.items():
            assert (folder / name).samefile(active / name) and (folder / name).read_bytes() == raw
    finally:
        (folder / 'verified.flag').touch()
        try:
            stdout, stderr = process.communicate(timeout=40)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(10)
            raise
    assert process.returncode == 0 and 'DirectInput 0x00000000' in stdout, (stdout, stderr)
    lines = wait_for('EXIT OK')
    assert 'PID ' + stdout.strip().split()[-1] in lines
    assert all(lines.count(marker) == 1 for marker in ['AUTO OK', 'EXIT OK', *ready])
    assert lines.count('NATIVE OK') == 2
    for marker in ('AUTO OK', 'EXIT OK'):
        assert any(marker in line and receipt['token'] in line for line in lines.splitlines())
    assert not active.exists()
    win.clean_slots(folder)
    print(stdout.strip(), lines, sep='\n')


if __name__ == '__main__':
    game, package, output, wine, bottle = sys.argv[1:]
    with tempfile.TemporaryDirectory(prefix='Frost ASI ') as work:
        check(Path(game), Path(package), Path(output), Path(work).resolve(), wine, bottle)
