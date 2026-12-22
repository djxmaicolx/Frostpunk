"""Iconos locales de construcción del perfil FrostMaps. Solo para la sesión.

El lector F4 y el de AppEntry comparten nombres de módulo. Ejecutar el
primero aislado permite compilar el mod sin sustituir el lector del juego.
El proceso no crea imágenes en disco ni consulta la instalación.
"""
import base64
from contextlib import closing
import hashlib
import json
from pathlib import Path
import sqlite3
import struct
import subprocess
import sys
import zipfile


ROOT = Path(__file__).resolve().parents[3]
BUILDINGS = ('b97ba46d', 'ui/tiles/buldings_dds.texture', 4096, 2048)
RESOURCES = ('a26ce979', 'ui/elements/resources_icos.texture', 512, 512)
SIZE = 64

# Otros donantes de FrostMaps con una silueta de edificio conocida en F4.
EXTRA = {
    '9f371d81': 'Lantern_01',
    **dict.fromkeys(('1e65a05d', '3e36040a', '57055b38', '5dc47eb4', 'dcf9dbf4', 'fcc10d50'),
                    'Gen01_ConstructionSite'),
    '2e1c4cca': 'SteamHub', '2788cec9': 'GatheringPost', '737302b4': 'Coal Thumper',
    '80468b3a': 'SteelMine', '902bae33': 'Bunkhouse', '93d96ac5': 'CoalMine',
    'a2cb6946': 'Guardpost', 'a4f74c5d': 'ResourceDepot', 'acbf1937': 'Bunkhouse',
    'ad8484c3': 'House', 'c03d1715': 'Guardpost', 'c0573005': 'CoalMine',
    'cc9ec559': 'FlyingHuntersHut', 'f6525b65': 'EngineersLab',
}


def catalog():
    """Devuelve tiles[GUID] = [columna, fila], desde arriba, y png en Base64."""
    data = subprocess.check_output([sys.executable, '-I', '-B', __file__, '--catalog'], timeout=45)
    return json.loads(data)


def check(ok):
    if not ok:
        raise ValueError('EDITOR_CONSTRUCTION_ICONS')


def level(db, archive, texture, width):
    key, name, w, h = texture
    row = db.execute("SELECT * FROM resource WHERE pack='textures-s3' AND id=?", (key,)).fetchone()
    check(row and row['resolved'] == name)
    raw = archive.read(row)
    x, y, fmt, n = struct.unpack_from('<II4sI', raw)
    check((x, y, fmt, n) == (w, h, b'DXT5', w.bit_length()))
    # La cabecera tiene 16 descriptores. Los niveles van de menor a mayor.
    start = 144
    result = None
    for i, (x, y, size) in enumerate(struct.iter_unpack('<HHI', raw[16:16 + n * 8])):
        check((x, y) == (1 << i, max(1, h >> (n - 1 - i))))
        check(size == max(4, x) * max(4, y))
        if x == width:
            result = raw[start:start + size]
        start += size
    check(start == len(raw) and result)
    return result


def cell(target, pos, source, columns, tile):
    # BC3 codifica bloques independientes de 4×4 píxeles. Conservar solo
    # los bloques de las fichas que el editor puede mostrar.
    x, y = tile
    u, v = pos
    check(0 <= x < columns and 0 <= y < len(source) // (SIZE * SIZE * columns)
          and 0 <= u < 16 and 0 <= v < 8)
    stride = SIZE * 4
    for line in range(SIZE // 4):
        i = ((y * (SIZE // 4) + line) * columns + x) * stride
        j = ((v * (SIZE // 4) + line) * 16 + u) * stride
        target[j:j + stride] = source[i:i + stride]


def png(blocks):
    # Mismo decodificador DDS que utiliza tree_assets. Un único fotograma
    # por tubería evita archivos temporales y conserva el canal alfa.
    ffmpeg = next((p for p in (Path('/opt/homebrew/bin/ffmpeg'), Path('/usr/local/bin/ffmpeg'))
                   if p.is_file()), None)
    if not ffmpeg:
        raise RuntimeError('EDITOR_ICONS_FFMPEG')
    width, height = 16 * SIZE, 8 * SIZE
    header = struct.pack('<31I', 124, 0x81007, height, width, len(blocks), 0, 1, *([0] * 11),
                         32, 4, int.from_bytes(b'DXT5', 'little'), 0, 0, 0, 0, 0, 4096, 0, 0, 0, 0)
    dds = b'DDS ' + header + blocks
    data = subprocess.check_output(
        [ffmpeg, '-v', 'error', '-f', 'image2pipe', '-c:v', 'dds', '-frame_size', str(len(dds)),
         '-i', 'pipe:0', '-frames:v', '1', '-pix_fmt', 'rgba', '-c:v', 'png', '-f', 'image2pipe',
         'pipe:1'], input=dds, timeout=15)
    check(data[:8] == b'\x89PNG\r\n\x1a\n' and
          struct.unpack_from('>2I2B', data, 16) == (width, height, 8, 6))
    return base64.b64encode(data).decode('ascii')


def extract():
    sys.path[:0] = [str(ROOT / 'Development/Source/MapEditor'), str(ROOT / 'Development/Source/Archive'),
                    str(ROOT / 'FrostLibrary/Tools/FrostDecompiler/F4')]
    from bench import RELEASE, SHA
    import construction
    import economy
    import frost
    check(hashlib.sha256(RELEASE.read_bytes()).hexdigest() == SHA)
    with zipfile.ZipFile(RELEASE) as release:
        profile = json.loads(release.read('FrostFramework/Developer/AppEntry/MapProfile.json'))
        roles = profile['roles']
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        icons = level(db, frost.ARCHIVE, BUILDINGS, 16 * SIZE)
        goods = level(db, frost.ARCHIVE, RESOURCES, 4 * SIZE)
    indexes = construction.resources()[construction.CURRENT]
    model = construction.b.parse(frost.load(indexes['buildings']))
    settings = model['settings']
    check(settings['tiles'] == {'x': 16, 'y': 8} and settings['icons'] == 'UI/Tiles/buldings_dds.dds')
    templates, _ = construction.read_templates()
    economy_icons = {r['name']: r['icon'] for r in economy.parse(frost.load(indexes['economy']))['goods']}
    out = bytearray(16 * 8 * SIZE * SIZE)
    tiles = {}
    for guid, spec in roles['specs'].items():
        if spec['kind'] == 'Recurso':
            continue
        # La obra de El último otoño no tiene componente Building. Para el
        # marcador se usa su fase final con el generador ya construido.
        source = '2ce53acfdd7532aa744c629f16186bd4' if guid == roles['generator'] else guid
        tile = templates[source]['components']['building']['icon']
        tiles[guid] = [tile['x'], tile['y']]
        cell(out, tiles[guid], icons, 16, tiles[guid])
    tiles['generator'] = tiles[roles['generator']]
    for asset, name in EXTRA.items():
        template, = [r for r in templates.values() if r['name'] == name]
        index = template['components']['building']['icon']
        tiles[asset] = [index['x'], index['y']]
        cell(out, tiles[asset], icons, 16, tiles[asset])
    for i, (name, guid) in enumerate(sorted(roles['resources'].items())):
        icon = economy_icons[name]
        check(icon['texture'] == r'UI\Elements\Resources_Icos.dds'
              and icon['count'] == {'x': 4, 'y': 4})
        index = icon['index']
        pos = [15, i]
        check(pos not in tiles.values())
        cell(out, pos, goods, 4, (index['x'], index['y']))
        tiles[guid] = tiles[name] = pos
    for guid, spec in roles['specs'].items():
        asset = spec['donor']
        if asset:
            tiles.setdefault(asset, tiles[guid])
    # La malla de barracón y la variante de Casa comparten el donante.
    tiles['d23f4f20'] = tiles['16cf34d7b28d649c874e25c03692b52a']
    tiles['86688d49'] = tiles[roles['house']]
    for asset, member in profile['assets'].items():
        if not member:
            continue
        resource = {'coal': 'Coal', 'wood': 'Wood', 'core': 'Steam Cores', 'steel': 'Steel'}.get(member[2])
        if resource:
            tiles[asset] = tiles[resource]
    check(roles['specs'].keys() <= tiles.keys())
    return {'tiles': tiles, 'png': png(out)}


if __name__ == '__main__':
    result = extract()
    if sys.argv[1:] == ['--catalog']:
        print(json.dumps(result, separators=(',', ':')))
    else:
        print(len(set(map(tuple, result['tiles'].values()))), 'iconos de 64 px ·',
              len(base64.b64decode(result['png'])), 'bytes')
