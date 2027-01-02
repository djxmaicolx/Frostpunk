"""Lee las capas SFX de las ilustraciones. Mantiene independientes las variantes del juego."""
import base64
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
import io
import math
from pathlib import Path
import re
import struct
import tempfile

QUAD = b'SFXQuadElementDefinition\0'
ELEMENT = re.compile(rb'SFX\w{1,40}ElementDefinition\0')
IMAGE = re.compile(rb'([ -~]*)\0[\0\1]{5}([ -~]+?\.dds)\0', re.I)


def track_header(block, start):
    """Localiza el valor base tras los tiempos de las claves y los bucles."""
    def count(at):
        return struct.unpack_from('<I', block, at)[0]
    keys = count(start + 5)
    cursor = start + 9 + 4 * keys
    if keys > 4096 or count(cursor) != keys:
        raise ValueError('Índice de claves')
    cursor += 4 + keys
    loops = count(cursor)
    cursor += 4
    if loops > 128:
        raise ValueError('Bucles')
    for _ in range(loops):
        cursor = block.index(0, cursor + 9) + 1
    return keys, cursor


def track(block, start):
    """Canal vectorial con 16 bytes por valor."""
    keys, cursor = track_header(block, start)
    if struct.unpack_from('<I', block, cursor + 16)[0] != keys:
        raise ValueError('Valores del canal')
    return struct.unpack_from('<3f', block, cursor), cursor + 20 + 16 * keys


def layer_style(block, start):
    """Tras el cuarto vector, el color tiene cuatro bytes y una intensidad por clave."""
    def recognized(at):
        kind, enabled = struct.unpack_from('<IB', block, at)
        return kind in (1, 2) and enabled in (0, 1)

    try:
        vector, cursor = track(block, start)
        if not recognized(start) or not recognized(cursor) or not all(map(math.isfinite, vector)):
            return {}
        keys, cursor = track_header(block, cursor)
        alpha, intensity, count = struct.unpack_from('<3xBfI', block, cursor)
        if keys != count or cursor + 12 + 8 * keys > len(block) or not math.isfinite(intensity):
            return {}
    except (ValueError, struct.error):
        # Si la extensión no se reconoce, conservar la geometría sin inferir un color.
        return {}
    style = {}
    if alpha < 255:
        style['opacity'] = alpha / 255
    if intensity < 0:
        # Aproximación estática de la sombra de intensidad negativa.
        style['multiply'] = True
    return style


def layer(block, match, texture):
    position, cursor = track(block, len(QUAD))
    rotation, cursor = track(block, cursor)
    scale, cursor = track(block, cursor)
    offset = match.end()
    width, height, x, y = struct.unpack_from('<4f', block, offset)
    # Cuando se desactiva el recorte, la plantilla conserva los últimos UV del editor.
    columns, rows = struct.unpack_from('<II', block, offset+16)
    if not (1 <= columns <= 256 and 1 <= rows <= 256):
        raise ValueError('Cuadrícula de fotogramas')
    crop = block[offset + 119] if (columns, rows) == (1, 1) else 0
    if columns * rows > 1:
        width, height, x, y = 1/columns, 1/rows, 0, 0
    elif crop == 0:
        width, height, x, y = 1, 1, 0, 0
    values = (*position, *scale[:2], *rotation, x, y, width, height)
    if cursor > match.start() or crop > 1 or not all(math.isfinite(v) and abs(v)<10000 for v in values):
        raise ValueError('Geometría no reconocida')
    grid = dict(grid=[columns, rows]) if columns * rows > 1 else {}
    style = layer_style(block[:match.start()], cursor)
    return dict(**grid, **style, id=texture['id'], name=match[1].decode().strip() or Path(texture['name']).stem,
                rect=[round(v, 7) for v in (x, y, width, height)],
                pose=[round(v, 5) for v in values[:8]])


def collect(cache, items, read=None):
    textures = {r['name'][:-8].lower(): r for r in items if r['pack']=='textures-s3'
                and r.get('preview') and r['name'].endswith('.texture')}
    scenes, sources = [], {}
    embedded, ids = {}, {}
    for row in items:
        if row['pack'] not in ('templates','archives') or not row['path'].endswith('.binarytemplate'):
            continue
        data = read(row) if read else (cache / row['path']).read_bytes()
        if b'SFXEmbeddedSfxElementDefinition' in data:
            embedded[row['path']] = data
        if QUAD not in data:
            continue
        nodes = list(ELEMENT.finditer(data))
        layers, missing = [], []
        for i, node in enumerate(nodes):
            if node[0] != QUAD:
                continue
            block = data[node.start():nodes[i+1].start() if i+1<len(nodes) else len(data)]
            ref = IMAGE.search(block)
            if not ref:
                missing.append('Capa sin textura reconocida')
                continue
            name = ref[2].decode().replace('\\','/').lower()[:-4]
            texture = textures.get(name)
            if not texture:
                missing.append(name)
                continue
            try:
                layers.append(layer(block, ref, texture))
            except (ValueError, IndexError, struct.error):
                missing.append(name)
                continue
            sources[texture['id']] = texture
        if not layers and not missing:
            continue
        if layers and row['pack']=='templates':
            ids[data[:16]] = row['id']
        scenes.append(dict(id=row['id'], path=row['path'], layers=layers,
                           missing=missing, effects=len(nodes)-data.count(QUAD)))
    # Las animaciones contenedoras enlazan la plantilla de la ilustración por GUID.
    links = {}
    for path, data in embedded.items():
        matches = [ident for guid, ident in ids.items() if guid in data[16:]]
        if matches:
            links[path] = matches
    return scenes, sources, links


def publish_sources(cache, base, sources):
    """Convierte una vez cada textura al nivel de detalle original, sin alterar sus píxeles."""
    from CacheCatalog.extract import layered_image
    base.mkdir(exist_ok=True, parents=True)
    if base.resolve() != base:
        raise ValueError('Directorio de capas enlazado')

    def convert(item):
        ident, row = item
        name = row['sha']
        if not re.fullmatch('[a-f0-9]{64}', name):
            raise ValueError(ident)
        target = base / (name+'.js')
        if target.is_symlink():
            raise ValueError(target)
        if target.is_file():
            return
        path = cache / row['path']
        data = path.read_bytes()
        if path.suffix=='.gz':
            data = gzip.decompress(data)
        if hashlib.sha256(data).hexdigest() != name:
            raise ValueError(path)
        image = layered_image(data, original=True)
        stream = io.BytesIO()
        image.save(stream, format='PNG', compress_level=2)
        with tempfile.TemporaryDirectory(dir=base) as folder:
            temp = Path(folder) / target.name
            temp.write_bytes(b'layerSource("'+name.encode()+b'","data:image/png;base64,'+
                             base64.b64encode(stream.getvalue())+b'");')
            temp.replace(target)

    with ThreadPoolExecutor(max_workers=4) as pool:
        for _ in pool.map(convert, sources.items()):
            pass


def editor_index(cache, fingerprint):
    """El editor lee solo los efectos de su propia instalación. La caché nunca aporta código."""
    import json
    index = cache / 'Recursos/index.js'
    if cache.resolve() != cache or index.resolve() != index or index.stat().st_size >= 128 * 1024**2:
        raise ValueError('Ruta del catálogo')
    raw = index.read_bytes()
    if hashlib.sha256(raw).hexdigest() != fingerprint or not raw.startswith(b'window.CATALOG=') or not raw.endswith(b';\n'):
        raise ValueError('El catálogo cambió durante la lectura')
    rows = json.loads(raw[len(b'window.CATALOG='):-2])['items']
    effects, items, skipped = {}, [], []
    for row in rows:
        if row['pack'] == 'textures-s3':
            items.append(row)
        elif row['type'] == 'Efectos' and row['pack'] in ('templates','archives') and row['path'].endswith('.binarytemplate'):
            effects[row['path']] = row
            items.append(row)

    def read(row):
        # Un archivo ausente o ajeno al inventario no invalida el resto de la Biblioteca.
        path = cache / row['path']
        try:
            if ((cache / 'Recursos') in path.parents and path.resolve() == path and path.is_file()
                    and path.stat().st_size == row['bytes'] <= 1024**2):
                data = path.read_bytes()
                if hashlib.sha256(data).hexdigest() == row['sha']:
                    return data
        except (OSError, RuntimeError):
            pass
        skipped.append(row['path'])
        return b''

    scenes, sources, embedded = collect(cache, items, read)
    for scene in scenes:
        item = effects[scene['path']]
        scene.update(name=item['name'], title=item['title'])
    textures = {}
    for key, row in sources.items():
        match = re.match(r'(\d+) × (\d+) px', row.get('info',''))
        if not match:
            raise ValueError('Dimensiones de textura: ' + key)
        w,h = map(int, match.groups())
        if not 0 < w <= 8192 or not 0 < h <= 8192:
            raise ValueError('Dimensiones fuera del perfil')
        textures[key] = dict(path=row['path'], naturalWidth=w, naturalHeight=h)
    return dict(scenes=scenes, textures=textures, embedded=embedded, skipped=skipped)


if __name__ == '__main__':
    import json
    import sys
    json.dump(editor_index(Path(sys.argv[1]), sys.argv[2]), sys.stdout, separators=(',',':'), allow_nan=False)
