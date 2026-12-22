"""Histórico 0.5.4 para Steam macOS 1.6.1. Desde 0.6.0 se usa mainMenu en AUTO."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zlib

BASE = '28b359783464c4c41cb8a2bb0baea47ad0a281ab8d156da46decaf00d277464a'
TARGET = 'ba697258832a0a55fd58293542b94b29e07902cc4e9a5935a44a49943290c648'
ID = 0x3763b071
ROW = struct.Struct('<IQQQB')
HEADER = b'\x00\x02\x01'
VERSION = '0.5.4'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def create(raw):
    require(digest(raw) == BASE, 'El panel principal no coincide con la versión compatible.')
    # Desplazamientos relativos a LOADGAME_BUTTON, verificados con el lector de recetas.
    # Se conserva la raíz, el GUID, los diez botones y el orden del menú de campaña.
    button = bytearray(raw[51248:56644])
    for position, size in [(33, 65), (182, 198), (302, 318), (433, 449), (568, 584)]:
        struct.pack_into('<ff', button, position, 802, 349)
        struct.pack_into('<ff', button, size, 152, 36)
    for position in (716, 865, 968):
        struct.pack_into('<ff', button, position, -52, 2)
    for size in (2781, 2913, 3024, 3213):
        struct.pack_into('<f', button, size, 152)
    button[5395] = 1  # Bi-state. El motor conserva la selección entre pulsaciones.
    for localized in (3119, 3308, 3521):
        button[localized] = 0
    for start in (3464, 3280, 3091):
        button[start:start+28] = b'\x01MULTIJUGADOR\0'
    button[17:33] = b'FFMP_LOBBY_BUTTON\0'
    return raw[:621] + struct.pack('<I', 3) + raw[625:94473] + button + raw[94473:]


def extract(repo):
    index = (repo/'templates.idx').read_bytes()
    require(index[:3] == HEADER and len(index) == 11 + ROW.size * int.from_bytes(index[3:11], 'little'),
            'Índice de plantillas desconocido.')
    entry, = [r for r in ROW.iter_unpack(index[11:]) if r[0] == ID]
    _, size, length, offset, flag = entry
    require(length == 94677 and size <= 100000 and flag == 1, 'Plantilla incompatible.')
    with (repo/'templates.dat').open('rb') as dat:
        dat.seek(offset)
        return zlib.decompressobj(31).decompress(dat.read(size), length+1)


def pair(template):
    require(digest(template) == TARGET, 'Resultado de la transformación inesperado.')
    encoder = zlib.compressobj(9, zlib.DEFLATED, 31)
    data = encoder.compress(template) + encoder.flush()
    index = HEADER + struct.pack('<Q', 1) + ROW.pack(ID, len(data), len(template), 0, 1)
    return data, index


def toggle(folder, enable):
    fw = folder.parent.parent
    repo = fw/'Repository'
    require(folder.name == 'FrostMultiplayer' and folder.parent.name == 'Mods'
            and fw.name == 'FrostFramework' and not repo.is_symlink() and repo.is_dir(),
            'Ejecuta el comando desde FrostFramework/Mods/FrostMultiplayer.')
    data, index = [repo/('templates_001.' + ext) for ext in ('dat','idx')]
    with (folder/'menu_patch.py').open('rb') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        require(subprocess.run(['/usr/bin/pgrep','-x','Frostpunk'], capture_output=True).returncode == 1,
                'Cierra Frostpunk por completo antes de continuar.')
        present = [os.path.lexists(p) for p in (data,index)]
        if enable:
            spec = json.loads((folder/'mod.json').read_bytes())
            require(spec['id'] == 'FrostMultiplayer' and spec['version'] == VERSION
                    and spec['sha256'] == digest((folder/'mod.dylib').read_bytes()),
                    'El mod y el botón deben ser de la misma entrega.')
            base = fw.parent/'Frostpunk.app/Contents/Resources'
            for ext in ('dat','idx'):
                p = repo/('templates.'+ext)
                require(p.is_symlink() and p.resolve(strict=True) == (base/p.name).resolve(strict=True),
                        'La ruta de plantillas de FrostFramework ha cambiado.')
            require(not any(repo.glob('templates_00[23].*')), 'Hay otros paquetes de interfaz activos.')
            content, table = pair(create(extract(repo)))
        if any(present):
            # Solo retirar el recurso propio, incluso si se interrumpió antes de publicar el índice.
            require(present[0] and data.is_file() and not data.is_symlink() and data.stat().st_size < 120000,
                    'Ya hay un paquete de plantillas ajeno o incompleto.')
            stored = data.read_bytes()
            decoder = zlib.decompressobj(31)
            decoded = decoder.decompress(stored, 100034)
            require(decoder.eof and not decoder.unused_data and digest(decoded) == TARGET,
                    'Se conserva un paquete de plantillas ajeno.')
            if present[1]:
                expected = HEADER + struct.pack('<Q', 1) + ROW.pack(ID, len(stored), len(decoded), 0, 1)
                require(index.is_file() and not index.is_symlink() and index.stat().st_size == len(expected)
                        and index.read_bytes() == expected, 'Se conserva un índice ajeno.')
                if enable:
                    return
                index.unlink()
            require(not enable, 'Ejecuta Retirar-boton antes de activar de nuevo.')
            data.unlink()
        elif enable:
            # Enlaces exclusivos en el mismo volumen. Nunca se reemplaza una entrada existente.
            with tempfile.TemporaryDirectory(dir=repo, prefix='.ffmp-') as name:
                tmp = Path(name)
                for target, blob in [(data,content),(index,table)]:
                    (tmp/target.name).write_bytes(blob)
                os.link(tmp/data.name, data)
                try:
                    os.link(tmp/index.name, index)
                except OSError:
                    if not os.path.lexists(index) and os.path.samefile(data,tmp/data.name):
                        data.unlink()
                    raise


if __name__ == '__main__':
    try:
        require(sys.argv[1:] in (['on'],['off']), 'Acción desconocida.')
        on = sys.argv[1] == 'on'
        toggle(Path(__file__).resolve().parent, on)
        print('Plantilla de Multijugador preparada. Abre Frostpunk.' if on else 'Plantilla retirada. Vuelve el botón superpuesto.')
    except (OSError,ValueError,KeyError,zlib.error) as error:
        sys.exit('FrostMultiplayer · '+str(error))
