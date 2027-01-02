"""Prueba de integración en una copia temporal APFS con b12 y ambos ZIP de confianza."""
import argparse
from contextlib import contextmanager
import http.client
import json
from pathlib import Path
import re
import select
import subprocess
import sys
import tempfile
import zipfile
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from legacy_checks import TOOLS, FRAMEWORK, VERSION, digest


def fixture(game, package, output, folder):
    assert digest(package.read_bytes()) == FRAMEWORK
    with zipfile.ZipFile(package) as archive:
        archive.extractall(folder)
    home = folder / 'FrostFramework'
    sys.path.insert(0, str(home / 'Runtime'))
    import platform_windows as platform
    for name in ['steam_appid.txt', 'Frostpunk.exe'] + [
            k + ext for k in platform.win.INDEX for ext in ('.idx', '.dat')]:
        subprocess.run(['/bin/cp', '-c', game / name, folder / name], check=True)
    platform.initialize(folder, home)
    for ident in TOOLS:
        with zipfile.ZipFile(output / f'{ident}-{VERSION}-Windows.zip') as archive:
            files = {'mod.dll', 'Tool.pyz', 'mod.json', 'LEEME.txt', 'Activar.cmd', 'Desactivar.cmd', 'Abrir.cmd'}
            assert sorted(archive.namelist()) == sorted(ident + '/' + name for name in files)
            assert archive.testzip() is None
            archive.extractall(home / 'Mods')
        mod = home / 'Mods' / ident
        spec, pin = platform.mods.manifest(mod)
        platform.mods.validate(spec, platform.win.EXE)
        dll = (mod / 'mod.dll').read_bytes()
        assert spec['id'] == ident and spec['version'] == VERSION
        assert spec['sha256'] == digest(dll) and b'FrostCreateModV1\0' in dll
        tool = mod / 'Tool.pyz'
        assert spec['tool_sha256'] == digest(tool.read_bytes()) and spec['tool_sha256'].encode() in dll
        for path in mod.glob('*.cmd'):
            assert pin in path.read_text() and spec['tool_sha256'] in path.read_text()
        with zipfile.ZipFile(tool) as z:
            assert z.testzip() is None
            assert not any(n.startswith('.') or '/' in n for n in z.namelist())
            assert not any(k in z.read(n) for n in z.namelist()
                           for k in (b'/Users/', b'/Volumes/', b'/private/', b'Frostpunk-Research'))
    return home, platform


def request(url, path, body=None, *, code=200, origin=None):
    address = urlsplit(url)
    connection = http.client.HTTPConnection(address.hostname, address.port, timeout=90)
    try:
        if isinstance(body, dict):
            body = json.dumps(body).encode()
        connection.request('GET' if body is None else 'POST', address.path + path, body,
                           {'Origin': origin or 'http://' + address.netloc})
        result = connection.getresponse()
        data = result.read()
        assert result.status == code, (path, result.status, data[:500])
        if code == 200:
            assert result.getheader('Cache-Control') == 'no-store'
            assert "frame-ancestors 'none'" in result.getheader('Content-Security-Policy')
        return json.loads(data) if result.getheader('Content-Type') == 'application/json' else data
    finally:
        connection.close()


@contextmanager
def serve(home, ident, runner):
    tool = home / 'Mods' / ident / 'Tool.pyz'
    command = ([*runner, home / 'Runtime/python.exe', '-IB', '-X', 'utf8',
                'Mods\\' + ident + '\\Tool.pyz'] if runner else [sys.executable, '-IB', tool])
    proc = subprocess.Popen([*command, '--no-browser'], cwd=home, stdout=subprocess.PIPE)
    url = None
    try:
        assert select.select([proc.stdout], [], [], 40)[0], 'Sin respuesta del servidor'
        text = proc.stdout.readline().decode().strip()
        assert re.fullmatch(r'http://127\.0\.0\.1:\d+/[a-f0-9]{48}/', text), (ident, text)
        url = text
        yield url
    finally:
        try:
            if url:
                request(url, 'close', {})
            assert proc.wait(15) == 0
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(10)


def test_api(url, ident):
    assert ident.encode() in request(url, '')
    assert request(url, 'panel.js') and request(url, 'style.css')
    request(url, 'mod.json', code=404)
    request(url, 'catalog', {}, code=403, origin='http://otro.invalid')
    request(url, 'edit', b'{"a":1,"a":2}', code=400)
    request(url, 'open', b'PKmal', code=400)
    assert request(url, 'ping', {}) == {}
    cat = request(url, 'catalog', {})
    if ident == 'FrostMapEditor':
        assert len(cat['scenes']) == 14 and len(cat['structures']) == 146
        state = request(url, 'edit', dict(op='new', scene='0d8ed6c5'))
        rev = dict(revision=state['revision'])
        request(url, 'export', rev, code=400)
        state = request(url, 'edit', dict(**rev, op='resource', key='Wood', pos=[36, -24], amount=45))
        assert state['objects'][0]['amount'] == 45
        request(url, 'edit', dict(**rev, op='undo'), code=400)
        state = request(url, 'edit', dict(revision=state['revision'], op='stroke', tool='raise',
                                          points=[[36, -24], [41, -23]], radius=3, strength=1))
        saved = request(url, 'save', dict(revision=state['revision']))
        restored = request(url, 'open', saved)
        assert restored['objects'] == state['objects'] and restored['samples'] == state['samples']
        state = dict(revision=restored['revision'])
    else:
        state = cat['state']
        request(url, 'export', state, code=400)
        state['hope'] = 5
        state['resources']['wood'] = 50
        state['rates']['gathering'] = 2
        state['rates']['research'] = 2
        assert request(url, 'edit', state)['state'] == state
        saved = request(url, 'save', state)
        assert request(url, 'open', saved)['state'] == state
    exported = request(url, 'export', state)
    assert saved.startswith(b'PK') and exported.startswith(b'PK') and saved != exported
    print(ident, 'HTTP · guardar, reabrir, exportar y rechazos OK', flush=True)
    return exported


def check(home, platform, runner, web):
    root, mods = home.parent, home / 'Mods'
    path = mods / 'Enabled.json'
    import runtime

    def change(ident, enabled, *, expect=True):
        if runner:
            cmd = 'Activar' if enabled else 'Desactivar'
            proc = subprocess.run([*runner, 'cmd.exe', '/d', '/c', f'Mods\\{ident}\\{cmd}.cmd'],
                                  cwd=home, stdin=subprocess.DEVNULL, capture_output=True, timeout=45)
            assert (proc.returncode == 0) == expect, (proc.returncode, proc.stdout, proc.stderr)
        else:
            assert expect
            config = platform.mods.enabled(mods)
            config[ident] = dict(enabled=enabled, sha256=digest((mods / ident / 'mod.json').read_bytes()))
            path.write_text(json.dumps(config))
        if expect:
            assert platform.mods.enabled(mods)[ident]['enabled'] is enabled

    controls = list(TOOLS)
    exports = {}
    for ident in controls:
        change(ident, True)
        with serve(home, ident, runner) as url:
            exports[ident] = test_api(url, ident)
        if web:
            with serve(home, ident, runner) as url:
                subprocess.run([web, url, ident], timeout=70, check=True)

    def verify(expected, names):
        files, report, dlls = platform.prepare(root, home)
        assert report['native'] == expected and set(report.get('packages', [])) == names, report
        assert dlls == [(mods / ident / 'mod.dll').read_bytes() for ident in expected]
        token = runtime.publish(root, home, files, report, dlls)
        assert all((root / k).samefile(home / 'Active' / k) for k in files)
        assert runtime.recover(root, home, token) and not (home / 'Active').exists()
        platform.win.clean_slots(root)
        print('Sesión y retirada OK', expected, sorted(names), len(files) // 2, flush=True)

    verify(controls, set())
    keys = set()
    for ident, raw in exports.items():
        name = platform.mods.read_archive(raw).name
        keys.add(name)
        (mods / (name + '.zip')).write_bytes(raw)
        verify(controls, keys)
    for name in keys:
        (mods / (name + '.zip')).unlink()
    if runner:
        old = path.read_bytes()
        change(controls[0], True)
        assert old == path.read_bytes()
        (home / 'Active').mkdir()
        change(controls[0], False, expect=False)
        (home / 'Active').rmdir()
        for filename in ('mod.dll', 'Tool.pyz', 'mod.json'):
            member = mods / controls[0] / filename
            raw = member.read_bytes()
            member.write_bytes(raw + b' ')
            change(controls[0], True, expect=False)
            member.write_bytes(raw)
        assert old == path.read_bytes()
    for ident in controls:
        change(ident, False)
        verify([name for name in controls if name != ident], set())
        change(ident, True)
    if runner:
        assert (home / ('Enabled-' + digest(old) + '.bak')).read_bytes() == old
    for ident in controls:
        change(ident, False)
    verify([], set())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('game', type=Path, help='Copia APFS con datos de Steam 20303936')
    parser.add_argument('framework', type=Path)
    parser.add_argument('output', type=Path, help='Directorio de los dos ZIP de utilidades')
    parser.add_argument('--web', type=Path, help='Ejecutable opcional de CheckUI.swift')
    parser.add_argument('--runner', nargs='+', help='Ruta a wine y nombre de la botella')
    args = parser.parse_args()
    runner = []
    if args.runner:
        wine, bottle = args.runner
        runner = [wine, '--bottle', bottle]
    with tempfile.TemporaryDirectory(prefix='Win b12 ') as work:
        home, platform = fixture(args.game, args.framework, args.output, Path(work).resolve())
        check(home, platform, runner, args.web)
