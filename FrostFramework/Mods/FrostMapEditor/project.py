"""Proyecto de Editor de mapas. Los originales son entradas de solo lectura.

El proyecto conserva el diseño de FrostMaps, la identidad de su escena, los
deltas FTER01 y la ficha opcional de Infinito. El historial es de la sesión.
"""
from collections import deque
from copy import deepcopy
from io import BytesIO
import json
import math
import os
from pathlib import Path
import re
import stat
import sys
import tempfile
import uuid
import zipfile

# El módulo de AppEntry de la sesión tiene prioridad sobre las fuentes.
sys.path.append(str(Path(__file__).resolve().parents[1] / 'AppEntry'))
import frostmaps as maps
import frostterrain
import mods
from integration import require, parse_json, read_verified, sha
if __package__:
    from .project_terrain import HeightField, header
else:
    from project_terrain import HeightField, header


SCHEMA = 'FrostMapProject/1'
LIMIT = 50 * 1024**2
FILES = {'design': 'Scene.frostdesign.json', 'terrain': 'Scene.frostterrain',
         'endless': 'Scene.frostendless.json'}
SIZES = {'design': 1048576, 'terrain': frostterrain.LIMIT, 'endless': 4096}
# Límites locales de las cajas de colisión, verificados con spatial.collision.
# Las claves de plantilla también fijan el donante del perfil de FrostRoles.
RESOURCES = {
    '3a90e3da434b6ea4724a77159c220192': ('Carbón', [-4.870361, -7.749786, 7.170361, 7.749786]),
    'cbe29888f319d4bdc24c1f8f426001eb': ('Núcleos de vapor', [-4.572, -4.572, 4.572, 4.572]),
    'ce0ce4a844b42f9dd2499b411c3ad3ba': ('Acero', [-4.867232, -8.581289, 12.667231, 8.581291]),
    '6164199058ee008c0c46bd3986dc8391': ('Madera', [-2.54, -6.54, 2.54, -1.46]),
}


def variants(scene, profile):
    """Nombres de Scene variations de 1.6.1. None representa una escena sin variantes."""
    if not profile['cities'][scene]['campaign']:
        count = 5 if scene == 'ad2e7259' else 3
        return [f'Var{i+1}' for i in range(count)] + ['Builders1', 'Builders2', 'Builders3']
    return {'0d8ed6c5': ['Var1'], '5c086a66': ['Var1', 'Var2', 'Var3'],
            '13c36b98': [None]}.get(scene, ['default', 'resources'])


def _json(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(',', ':')).encode()


def _read_archive(data, saved):
    # No extraer rutas suministradas por el archivo. Rechazar paquetes mixtos
    # para no perder activos, dependencias o scripts al continuar un diseño.
    with zipfile.ZipFile(BytesIO(data)) as archive:
        names = archive.namelist()
        require(2 <= len(names) <= 4 and len(set(names)) == len(names), 'EDITOR_ARCHIVE_FILES')

        def read(name, limit):
            item = archive.getinfo(name)
            require(name == item.orig_filename and item.compress_type in (0, 8)
                    and not item.flag_bits & 1 and 0 < item.file_size <= limit
                    and stat.S_IFMT(item.external_attr >> 16) in (0, stat.S_IFREG),
                    'EDITOR_ARCHIVE_MEMBER')
            return archive.read(item)

        if saved:
            key = 'Project.json'
            require(key in names, 'EDITOR_MANIFEST')
            spec = parse_json(read(key, 16384))
            require(type(spec) is dict and spec.get('schema') == SCHEMA and
                    set(spec) == {'schema', 'blank', 'variant', 'id', 'name', 'content'},
                    'EDITOR_SCHEMA')
            prefix = ''
            files = {name: kind for kind, name in FILES.items()}
        else:
            keys = [n for n in names if re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}/mod[.]json', n)]
            require(len(keys) == 1, 'EDITOR_MANIFEST')
            key = keys[0]
            prefix = key[:-len('mod.json')]
            spec = parse_json(read(key, 16384))
            require(type(spec) is dict and spec.get('type') == 'bundle'
                    and spec.get('dependencies') == [], 'EDITOR_BUNDLE')
            with tempfile.TemporaryDirectory() as work:
                content = mods.contents(Path(work) / prefix[:-1], spec)
            files = {}
            for name in content:
                for pattern, kind in ((mods.MAP, 'design'), (mods.TERRAIN, 'terrain'),
                                      (mods.ENDLESS, 'endless')):
                    if pattern.fullmatch(name):
                        files[name] = kind
                        break
                require(name in files, 'EDITOR_UNSUPPORTED_MEMBER')
        content = spec['content']
        require(type(content) is dict and set(content) <= files.keys()
                and {key, *(prefix + name for name in content)} == set(names),
                'EDITOR_ARCHIVE_DECLARATION')
        result = {}
        for name, digest in content.items():
            kind = files[name]
            raw = read(prefix + name, SIZES[kind])
            require(kind not in result and sha(raw) == digest, 'EDITOR_ARCHIVE_DIGEST')
            result[kind] = raw
        require('design' in result, 'EDITOR_MISSING_DESIGN')
        return spec, result


def _design(raw, profile):
    """El mismo lector limitado que usa FrostFramework, sin publicar en Maps."""
    base = parse_json(raw)
    require(type(base) is dict, 'MAP_INVALID_FORMAT')
    suffix = '.frostmap.json' if base.get('schema') == 'FrostMap/1' else '.frostdesign.json'
    with tempfile.TemporaryDirectory() as work:
        path = Path(work).resolve() / ('Scene' + suffix)
        path.write_bytes(raw)
        (doc, _), = maps.read_projects(profile, [path]).values()
    if doc['schema'] == 'FrostMap/1':
        doc.update(schema='FrostDesign/1', design=dict(anchors={}, objects=[]))
    keys = [maps.validate_object(o) for o in doc['design']['objects']]
    require(len(keys) == len(set(keys)), 'MAP_DUPLICATE_OBJECT')
    for move in doc['moves'].values():
        require(type(move) is dict and set(move) == {'before', 'after'} and
                maps.point(move['before']) != maps.point(move['after']), 'MAP_INVALID_MOVE')
    return doc


class Project:
    def __init__(self, profile, doc, *, blank, name, ident, variant=None, terrain=None, endless=None):
        self.profile, self.doc = profile, doc
        self.scene = doc['scene']
        self.blank, self.name, self.ident = blank, name, ident
        require(type(blank) is bool and type(ident) is str and
                re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}', ident) and type(name) is str
                and 0 < len(name) <= 96 and name.isprintable(), 'EDITOR_METADATA')
        options = variants(self.scene, profile)
        mode = maps.street_mode(profile['cities'][self.scene], doc['design'])
        candidates = [v for v in options if bool(v and v.startswith('Builders')) == (mode == 'builders')]
        if variant == '' and candidates == [None]:
            variant = None  # El descriptor nativo usa cadena vacía sin variación.
        self.variant = candidates[0] if variant is None else variant
        require(self.variant in candidates, 'EDITOR_VARIANT')
        if terrain is not None:
            require(len(terrain) > 78 and terrain.startswith(header(self.scene, doc['sha'])),
                    'EDITOR_TERRAIN_ID')
        if endless is not None:
            require(self.scene == 'fb7bd11e' and terrain and terrain[78:79] == b'H' and
                    type(endless) is dict and endless.get('schema') == 'FrostEndless/1' and
                    set(endless) == {'schema', 'name', 'description', 'info'}, 'EDITOR_ENDLESS')
        self._terrain, self.endless = terrain, endless
        self._height = None
        self._history = deque(maxlen=64)
        self._saved = None

    @classmethod
    def new(cls, scene, profile, *, variant=None, name='Nuevo mapa'):
        require(scene in profile['cities'], 'EDITOR_SCENE')
        design = dict(anchors={}, objects=[])
        if variant and variant.startswith('Builders'):
            design['rules'] = dict(scenario='custom', mode='Builders', hour=8, minute=0,
                                   temperature=-20, population={}, supplies={}, available=[],
                                   researched=[], buildings={})
        doc = dict(schema='FrostDesign/1', scene=scene, sha=profile['members'][scene][1],
                   moves={}, design=design)
        return cls(profile, doc, blank=True, ident='map_' + uuid.uuid4().hex,
                   name=name, variant=variant)

    @classmethod
    def open(cls, path, profile):
        path = Path(path).absolute()
        saved = path.suffix.lower() == '.frostproject'
        archive = saved or path.suffix.lower() == '.zip'
        raw, record = read_verified(path, max_bytes=LIMIT if archive else SIZES['design'])
        if archive:
            spec, parts = _read_archive(raw, saved)
        else:
            require(path.name.lower().endswith(('.frostdesign.json', '.frostmap.json')), 'EDITOR_FORMAT')
            spec = dict(id='map_' + uuid.uuid4().hex, name=path.name.rsplit('.', 2)[0])
            parts = {'design': raw}
        p = cls(profile, _design(parts['design'], profile), name=spec['name'], ident=spec['id'],
                blank=spec['blank'] if saved else False, variant=spec.get('variant'),
                terrain=parts.get('terrain'),
                endless=parse_json(parts['endless']) if 'endless' in parts else None)
        if saved:
            p._saved = (path, record['sha256'])
        return p

    @property
    def terrain(self):
        return self._height.encode() if self._height else self._terrain

    def bind_height(self, raw, terrain_profile):
        require(self._height is None, 'EDITOR_HEIGHT_BOUND')
        self._height = HeightField(raw, self.scene, self.doc['sha'], terrain_profile, self._terrain)

    def brush(self, tool, x, z, radius, strength=1):
        self.stroke(tool, [[x, z]], radius, strength)

    def stroke(self, tool, points, radius, strength=1):
        """Puntos XZ de un único gesto. Solo entra en el historial al completarse."""
        require(type(points) is list and 1 <= len(points) <= 256, 'EDITOR_STROKE_POINTS')
        for point in points:
            maps.point(point)
        require(self._height is not None, 'EDITOR_HEIGHT_REQUIRED')
        self._history.append(self._height.stroke(tool, points, radius, strength))

    @property
    def _objects(self):
        return self.doc['design']['objects']

    def _index(self, key):
        for index, obj in enumerate(self._objects):
            if obj['id'] == key:
                return index
        raise KeyError(key)

    def place_resource(self, kind, x, z, amount=1):
        roles = self.profile['roles']
        base = roles['resources'].get(kind)
        require(base in RESOURCES and len(self._objects) < 1500, 'EDITOR_RESOURCE')
        name, box = RESOURCES[base]
        item = dict(asset=roles['specs'][base]['donor'], amount=amount, footprint=box.copy(),
                    role=dict(kind='Recurso', template=kind), name=name, pos=[x, z],
                    id=str(uuid.uuid4()).upper(), enabled=True, elevation=0,
                    rotation=0, scale=1, solid=True)
        maps.validate_object(item)
        maps.frostroles.resolve(self.profile, item, self.scene == maps.BUILDERS)
        self._objects.append(item)
        self._history.append(self._objects.pop)
        return item['id']

    def remove(self, key):
        index = self._index(key)
        item = self._objects.pop(index)
        self._history.append(lambda: self._objects.insert(index, item))

    def _network(self):
        mode = maps.street_mode(self.profile['cities'][self.scene], self.doc['design'])
        return self.profile['grids'][self.scene]['nets'][mode]

    def move(self, key, x, z):
        index = self._index(key)
        old = self._objects[index]
        obj = deepcopy(old)
        obj['pos'] = maps.point([x, z])
        require(obj.get('role', {}).get('kind') != 'Generador', 'EDITOR_USE_GENERATOR')
        if 'polar' in obj:
            net = self._network()
            cx, cz = self.doc['design']['anchors'].get(net['id'], net['center'])
            sector = obj['polar']
            lot = self.profile['lots'].get(obj['asset'])
            if 'role' in obj:
                _, lot = maps.frostroles.resolve(self.profile, obj, self.scene == maps.BUILDERS)
            require(lot, 'MAP_POLAR_ASSET')
            # Ajustar al anillo más próximo sin perder el sentido de la entrada.
            depth = sector['depth']
            ring = round((math.hypot(x - cx, z - cz) - net['base']) / net['step'] - depth / 2)
            radius = net['base'] + net['step'] * (ring + depth / 2)
            require(0 <= ring <= 128 and radius > 0, 'MAP_POLAR_RESERVED_OR_DEPTH')
            width = lot['depth'] if sector['turn'] % 2 else lot['width']
            span = math.degrees(math.ceil(width / .68) * .68 * net['step'] / radius)
            sector.update(ring=ring, span=span, start=(math.degrees(math.atan2(z-cz, x-cx))-span/2) % 360)
            obj['pos'], obj['rotation'], _ = maps.polar_pose(net, [cx, cz], lot, sector)
        maps.validate_object(obj)
        self._objects[index] = obj
        self._history.append(lambda: self._objects.__setitem__(index, old))
        return obj['pos'].copy()

    def set_generator(self, x, z):
        net = self._network()
        key = net['id']
        require(key in self.profile['cities'][self.scene]['anchors'], 'EDITOR_FIXED_CENTER')
        design = self.doc['design']
        require(not design.get('streets') and not any('polar' in o or
                o.get('role', {}).get('kind') == 'Generador' for o in self._objects),
                'EDITOR_CENTER_IN_USE')
        old = design['anchors']
        updated = dict(old)
        if maps.point([x, z]) == net['center'] and not self.blank:
            updated.pop(key, None)
        else:
            updated[key] = [x, z]
        design['anchors'] = updated
        self._history.append(lambda: design.update(anchors=old))

    def undo(self):
        if not self._history:
            return False
        self._history.pop()()
        return True

    def _files(self):
        files = {'design': _json(self.doc)}
        terrain = self.terrain
        if terrain:
            files['terrain'] = terrain
        if self.endless:
            require(terrain and terrain[78:79] == b'H', 'EDITOR_ENDLESS_HEIGHT')
            files['endless'] = _json(self.endless)
        require(all(len(raw) <= SIZES[k] for k, raw in files.items()), 'EDITOR_PROJECT_SIZE')
        return files

    def save(self, path):
        """Crear una copia o actualizar exclusivamente la revisión que se abrió."""
        path = Path(path).absolute()
        require(path.suffix.lower() == '.frostproject' and path.resolve() == path, 'EDITOR_DESTINATION')
        files = self._files()
        spec = dict(schema=SCHEMA, id=self.ident, name=self.name, blank=self.blank,
                    variant=self.variant, content={FILES[k]: sha(v) for k, v in files.items()})
        with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
            stage = Path(tmp) / path.name
            with zipfile.ZipFile(stage, 'x', compression=zipfile.ZIP_DEFLATED) as out:
                out.writestr('Project.json', _json(spec))
                for kind, raw in files.items():
                    out.writestr(FILES[kind], raw)
            verified = Project.open(stage, self.profile)
            if self._saved and self._saved[0] == path:
                require(read_verified(path, max_bytes=LIMIT)[1]['sha256'] == self._saved[1],
                        'EDITOR_PROJECT_CHANGED')
                os.replace(stage, path)
            else:
                os.link(stage, path)
            self._saved = (path, verified._saved[1])
        return path

    def export(self, directory):
        """Entradas para FrostFramework. El llamante aplica blank y variant a la escena."""
        directory = Path(directory).absolute()
        require(directory.resolve() == directory, 'EDITOR_EXPORT_DIRECTORY')
        directory.mkdir(exist_ok=True)
        files = self._files()
        paths = {k: directory / FILES[k] for k in files}
        require(not any(os.path.lexists(p) for p in paths.values()), 'EDITOR_EXPORT_EXISTS')
        for kind, path in paths.items():
            with path.open('xb') as f:
                f.write(files[kind])
        return paths

    def saved_copy(self):
        """La prueba separada usa el último guardado, nunca la copia en edición."""
        require(self._saved is not None, 'EDITOR_SAVE_FIRST')
        copy = Project.open(self._saved[0], self.profile)
        require(copy._saved == self._saved, 'EDITOR_PROJECT_CHANGED')
        return copy


def compile_saved(project, framework, scratch, *, base=None):
    """Componer la revisión guardada de Builders_14 antes de asignar claves privadas.

    No instalar esta salida directamente. El primer resultado va a private_scene.
    El tercero conserva IDs originales de textura hasta que se asigne una plantilla
    privada. Ni las texturas ni las reglas de campaña entran en el suplemento.
    """
    import gameplay_resources as gp
    import canvas

    saved = project.saved_copy()
    scene = saved.scene
    require(scene == canvas.SOURCE and saved.variant == 'Var1' and
            saved.doc['sha'] == canvas.SOURCE_SHA, 'EDITOR_INCOMPATIBLE_SCENE')
    profile = gp.api.read_json(Path(maps.__file__).with_name('MapProfile.json'))
    reslist = profile['cities'][scene]['reslist'][0]
    keys = {'binaryscene': scene, 'reslist': reslist}
    if base is None:
        raw = gp.members(framework, profile, dict.fromkeys(keys.values(), []))['scenes']
        base = {name: raw[int(key, 16)] for name, key in keys.items()}
    require(all(sha(base[name]) == profile['members'][key][1] for name, key in keys.items()),
            'EDITOR_BASE_CHANGED')
    files = dict(base)
    doc = saved.doc
    design = doc['design']
    rules = design.pop('rules', None)
    if saved.blank:
        require(not doc['moves'] and set(design) == {'anchors', 'objects'},
                'CANVAS_UNSUPPORTED_DESIGN')
    custom = [o for o in design['objects'] if o['asset'].startswith('ff_static_')]
    if custom:
        design['objects'] = [o for o in design['objects'] if not o['asset'].startswith('ff_static_')]
    active = [o for o in design['objects'] if o['enabled']]
    markers = {}
    for obj in active:
        if obj['asset'] in maps.MARKERS:
            markers[obj['asset']] = markers.get(obj['asset'], 0) + 1
    stats = dict(objects=0, markers=markers, moves=0, rules=False, anchors=len(design['anchors']))
    native = any(o['asset'] not in maps.MARKERS for o in active)
    if not saved.blank:
        native |= bool(doc['moves'] or design['anchors'] or design.get('zones') or design.get('streets'))
    extras = {}
    textures = {}
    terrain_report = None
    compiled = None
    scratch = Path(scratch).absolute()
    require(scratch.resolve() == scratch and scratch.is_dir(), 'EDITOR_SCRATCH')
    with tempfile.TemporaryDirectory(dir=scratch) as name:
        work = Path(name)
        if native:
            # El lienzo coloca el centro en su propia red vacía. No ajustar los
            # sectores de almacenes de campaña que el filtro retirará.
            source = deepcopy(doc) if saved.blank else doc
            if saved.blank:
                source['design']['anchors'] = {}
            path = work / FILES['design']
            path.write_bytes(_json(source))
            payload, info = maps.payloads(framework, gp.members, project=path)
            stats = info[scene]
            require(set(payload) <= {'scenes', 'templates'} and 'scenes' in payload and
                    payload['scenes'].keys() <= {int(k, 16) for k in keys.values()} and
                    not stats.get('landship') and not stats.get('rules'), 'EDITOR_EXTRA_CONTENT')
            compiled = payload['scenes'][int(scene, 16)]
            files['binaryscene'] = compiled
            files['reslist'] = payload['scenes'].get(int(reslist, 16), base['reslist'])
            if 'templates' in payload:
                require(stats.get('roles'), 'EDITOR_EXTRA_TEMPLATES')
                extras['templates'] = payload['templates']
            stats['anchors'] = len(design['anchors'])
        patch = saved.terrain
        if patch:
            path = work / FILES['terrain']
            path.write_bytes(patch)
            terrain_report = frostterrain.apply(framework, textures, path, sha(patch), scene)
    removed = None
    if saved.blank:
        files['binaryscene'], removed = canvas.blank(
            base['binaryscene'], profile, compiled=compiled, design=design)
    if custom:
        import model_instances
        model_instances.append(files,saved.profile,base,custom,stats)
    stats['scene_sha256'] = sha(files['binaryscene'])
    report = dict(blank=saved.blank, variant=saved.variant, filter=removed, design=stats,
                  terrain=terrain_report, rules_skipped=rules is not None)
    return files, extras, textures.get('textures-s3', {}), report
