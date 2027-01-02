"""FrostMapEditor para Steam 20303936. Los cambios se mantienen en el proyecto."""
from base64 import b64encode
from copy import copy
from io import BytesIO
from pathlib import Path
import math
import re
import struct
import tempfile
import zipfile

import frostmaps
import frostterrain
if __name__ == 'FrostMapEditor.tool':
    from panel_host import HOME, RUNTIME, api, bundle, gp, mods, require
    from platform_windows import sha, win
    from MapDocuments.project import Project, RESOURCES, FILES, LIMIT, variants
    from MapDocuments.project_terrain import SIDE
    from MapDocuments import structures
else:
    from utility import HOME, RUNTIME, api, bundle, gp, mods, require, sha, win
    from project import Project, RESOURCES, FILES, LIMIT, variants
    from project_terrain import SIDE
    import structures


TITLES = {
    '0d8ed6c5': 'El último otoño', '13c36b98': 'Nuevo hogar', '06a7bdeb': 'Las Arcas',
    '814a3248': 'Refugiados', 'f3b88360': 'La caída de Invernia', '5c086a66': 'Al límite',
    'ad2e7259': 'Fosas', 'e4fef29c': 'Cañón', 'd6a6e392': 'Riscos', '28f0e4a8': 'Montañas de nieve',
    '582e287e': 'Arboleda helada', '17f844ff': 'Roca colgante', 'fb7bd11e': 'Llanura', '54321472': 'Cráter'
}

# En Al límite, Steam 20303936 comparte las entidades con 1.6.1 pero no estas
# cuatro plantillas de roca. Los GUID de 1.6.1 tampoco figuran en su catálogo.
MISSING_ROCKS = {'149b44e7', '8461098c', '8e219341', 'b4c427ef'}


def _height(project, profile):
    """Verificar la textura local de cada escena antes de aplicar cualquier pincel."""
    folder = api.resources(HOME)
    index = api.read_verified(folder/'textures-s3.idx')[0]
    require(sha(index) == win.INDEX['textures-s3'], 'TERRAIN_INDEX')
    entries = {i: row for i, *row in gp.ENTRY.iter_unpack(index[11:])}
    key, digest = profile[project.scene]['entries']['H']
    with win.direct(folder/'textures-s3.dat').open('rb') as stream:
        raw = frostterrain.original(stream, entries, int(key, 16), digest, True)
    project.bind_height(raw, profile)


def _samples(field):
    """Para la vista, 512 × 512 muestras binary16. El proyecto edita las 4096 × 4096."""
    result = bytearray(2 * (SIDE // 8)**2)
    for i, z in enumerate(range(4, SIDE, 8)):
        start = 144 + 2 * (z * SIDE + 4)
        row = field.data[start:start + 2*SIDE - 8]
        result[i*1024:(i+1)*1024:2] = row[::16]
        result[i*1024+1:(i+1)*1024:2] = row[1::16]
    return b64encode(result).decode('ascii')


def _open(raw, profile):
    require(0 < len(raw) <= LIMIT, 'Archivo vacío o superior a 50 MiB.')
    if raw.startswith(b'PK'):
        with zipfile.ZipFile(BytesIO(raw)) as z:
            project = 'Project.json' in z.namelist()
        suffix = '.frostproject' if project else '.zip'
        if not project:
            # b12 admite un mod que solo cambie el relieve. El archivo no
            # contiene diseño, pero la cabecera FTER01 identifica la escena.
            folder = mods.read_archive(raw)
            require(isinstance(folder, api.PackedFolder) and folder.spec['dependencies'] == [],
                    'Usa un ZIP de mapa sin dependencias.')
            if not any(mods.MAP.fullmatch(k) for k in folder.files):
                require(all(mods.TERRAIN.fullmatch(k) or mods.ENDLESS.fullmatch(k)
                            for k in folder.files), 'Se requiere un ZIP de mapa.')
                terrain, = [v.data for k, v in folder.files.items() if mods.TERRAIN.fullmatch(k)]
                endless = next((api.parse_json(v.data) for k, v in folder.files.items()
                                if mods.ENDLESS.fullmatch(k)), None)
                p = Project.new(terrain[6:14].decode('ascii'), profile)
                return Project(profile, p.doc, blank=False, ident=folder.name, name=folder.spec['name'],
                               terrain=terrain, endless=endless)
    else:
        suffix = '.frostdesign.json'
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp).resolve() / ('Mapa' + suffix)
        path.write_bytes(raw)
        return Project.open(path, profile)


def _export(p):
    parts = p._files()
    design = p.doc['design']
    if not (p.doc['moves'] or design['anchors'] or design['objects'] or design.get('zones')
            or design.get('streets') or (p.profile['cities'][p.scene]['campaign'] and design.get('rules'))):
        # El lector de FrostMaps rechaza un diseño sin cambios. No fabricar
        # una colocación o un movimiento para acompañar al relieve.
        parts.pop('design')
    key = p.ident if re.fullmatch('[a-z][a-z0-9_]{0,45}', p.ident) else 'map_' + sha(p.ident.encode())[:32]
    return bundle(key, p.name, {'Maps/' + FILES[k]: v for k, v in parts.items()})


def _title(value):
    require(type(value) is str and value.isprintable() and 0 < len(value.strip()) <= 96,
            'Escribe un nombre de 1 a 96 caracteres.')
    return value.strip()


def _restore(table, key, value):
    if value is None:
        table.pop(key, None)
    else:
        table[key] = value


class Tool:
    def __init__(self):
        self.profile = profile = api.read_json(RUNTIME/'MapProfile.json')
        self.terrain = api.read_json(RUNTIME/'TerrainProfile.json')
        self.rows = {r['key']: r for r in structures.catalog(profile)}
        self.project = None
        self.revision = 0
        self.scenes = gp.members(HOME, profile, dict.fromkeys(TITLES, []))['scenes']
        self.boxes = {}
        for scene in TITLES:
            piles = profile['grids'][scene]['piles']
            refs = [(k, v[1], v[3]) for k, v in profile['assets'].items() if v and v[0] == scene]
            if refs:
                raw = self.scenes[int(scene, 16)]
                loaded = frostmaps.Scene(raw, profile['cities'][scene])
                for asset, guid, template in refs:
                    donor = loaded.items[guid]
                    if asset in MISSING_ROCKS:
                        require(scene == '5c086a66' and donor.template != template, 'EDITOR_ROCK_PROFILE')
                        self.rows.pop(asset, None)
                        continue
                    require(donor.template == template, 'EDITOR_LIVE_DONOR')
                    if guid not in piles:
                        continue
                    center = donor.xyz()[::2]
                    self.boxes[asset] = [op(p[j] for p in piles[guid]) - c
                                         for op in (min, max) for j, c in enumerate(center)]

    def _load(self, p):
        scene = p.scene
        city = self.profile['cities'][scene]
        raw = self.scenes[int(scene, 16)]
        native = frostmaps.Scene(raw, city)
        points = self.profile['points'][scene]
        frostmaps.move_resources(raw, points, p.doc['moves'])
        original = {}
        for key, offset in points.items():
            obj = native.items[key]
            require(raw[offset-111:offset-95] == bytes.fromhex(key)
                    and struct.unpack_from('<3f', raw, offset) == obj.xyz(), 'MAP_POINT_ID')
            original[key] = dict(pos=obj.xyz()[::2], label=obj.name.decode('utf8', 'replace'))
        design = p.doc['design']
        anchors = design['anchors']
        native.anchors(anchors, lambda s: frostmaps.Scene(self.scenes[int(s, 16)], self.profile['cities'][s]))
        bounds = frostmaps.original_bounds(native)
        if 'zones' in design:
            native.zones(design['zones'], lambda s: frostmaps.Scene(self.scenes[int(s, 16)], self.profile['cities'][s]))
        for obj in p._objects:
            require(obj['asset'] in self.rows or obj['asset'] in frostmaps.MARKERS,
                    'El proyecto necesita un modelo no incluido en el catálogo de Windows.')
            if 'role' in obj:
                frostmaps.frostroles.resolve(self.profile, obj, scene == frostmaps.BUILDERS)
        if p.terrain:
            patch = api.PackedMember(FILES['terrain'], p.terrain, sha(p.terrain))
            frostterrain.apply(HOME, {}, patch, patch.digest, scene)
        _height(p, self.terrain)
        key = self.terrain[scene]['entries']['H']
        self.shared = [TITLES[k] for k, t in self.terrain.items() if k != scene and t['entries']['H'] == key]
        self.original = original
        self.source = self.rows, self.boxes, bounds, raw
        self.project = p
        self.revision += 1
        return self._state(full=True)

    def _state(self, *, full=False, height=False, selected=None):
        p = self.project
        design = p.doc['design']
        net = p._network()
        bounds = design.get('zones') or self.source[2]
        # La geometría no demuestra acceso por calle. Avisar sin impedir el
        # trabajo deliberado en el exterior, por ejemplo, en una costa.
        outside = [o['id'] for o in p._objects if o['enabled'] and
                   o.get('role', {}).get('kind') == 'Recurso' and bounds and
                   (not frostmaps.inside(o['pos'], bounds[0]) or
                    any(frostmaps.inside(o['pos'], ring) for ring in bounds[1:]))]
        out = dict(revision=self.revision, scene=p.scene, name=p.name, id=p.ident, variant=p.variant,
                   objects=p._objects, moves=p.doc['moves'], selected=selected, undo=bool(p._history),
                   outside=outside,
                   center=design['anchors'].get(net['id'], net['center']), endless=p.endless,
                   modifiedHeight=bool(p._height.patch or p._height.strokes))
        if full:
            out.update(points=self.original, bounds=bounds,
                       fixed=net['id'] not in self.profile['cities'][p.scene]['anchors'],
                       frame=p._height.frame, shared=self.shared, blank=p.blank,
                       originalCenter=net['center'], step=net['step'], base=net['base'])
        if full or height:
            out['samples'] = _samples(p._height)
        return out

    def _move(self, key, pos):
        p = self.project
        if key == 'center':
            p.set_generator(*pos)
        elif key in self.original:
            require(not p.blank, 'Los lienzos vacíos de Mac excluyen los recursos originales.')
            before = list(self.original[key]['pos'])
            after = list(struct.unpack('<ff', struct.pack('<ff', *pos)))
            changes = p.doc['moves']
            old = changes.get(key)
            move = None if before == after else dict(before=before, after=after)
            require(move != old, 'La posición sigue igual.')
            _restore(changes, key, move)
            p._history.append(lambda: _restore(changes, key, old))
        else:
            p.move(key, *pos)

    def _edit(self, cmd):
        p = self.project
        op = cmd['op']
        selected = None
        if op in ('resource', 'structure', 'move'):
            pos = frostmaps.point(cmd['pos'])
            scale, _, x, z = p._height.frame
            require(max(abs(pos[0]-x), abs(pos[1]-z)) <= 32*scale, 'Fuera del mapa.')
            if op == 'resource':
                selected = p.place_resource(cmd['key'], *pos, cmd.get('amount', 1))
            elif op == 'structure':
                # En el ZIP se mantienen las parcelas del escenario base.
                overlay = copy(p)
                overlay.blank = False
                selected = structures.place_from(overlay, cmd['key'], *pos, self.source)
            else:
                selected = cmd['id']
                self._move(selected, pos)
        elif op == 'amount':
            selected = cmd['id']
            index = p._index(selected)
            old = p._objects[index]
            require(old.get('role', {}).get('kind') == 'Recurso', 'Selecciona una pila añadida.')
            updated = dict(old, amount=cmd['amount'])
            frostmaps.validate_object(updated)
            frostmaps.frostroles.resolve(self.profile, updated, p.scene == frostmaps.BUILDERS)
            p._objects[index] = updated
            p._history.append(lambda: p._objects.__setitem__(index, old))
        elif op == 'remove':
            p.remove(cmd['id'])
        elif op == 'stroke':
            path = cmd['points']
            require(type(path) is list and 1 <= len(path) <= 256, 'EDITOR_STROKE_POINTS')
            for pos in path:
                frostmaps.point(pos)
            require(frostmaps.number(cmd['radius'], .5, 20)
                    and sum(math.dist(a, b) for a, b in zip(path, path[1:])) <= 500,
                    'Divide el trazo en gestos de hasta 500 m con radio de 0,5 a 20 m.')
            p.stroke(cmd['tool'], path, cmd['radius'], cmd['strength'])
        elif op == 'undo':
            require(p.undo(), 'Sin cambios para deshacer.')
        elif op == 'rename':
            name = _title(cmd['name'])
            previous = p.name
            p.name = name
            p._history.append(lambda: setattr(p, 'name', previous))
        elif op == 'endless':
            require(p.scene == 'fb7bd11e', 'La ficha propia requiere Llanura.')
            old = p.endless
            if cmd['enabled'] is True:
                require(p.terrain and p.terrain[78:79] == b'H', 'Cambia primero la altura de Llanura.')
                labels = {k: cmd[k].strip() for k in ('name', 'description', 'info')}
                require(all(v.isprintable() and '|' not in v and 0 < len(v) <= limit
                            for v, limit in zip(labels.values(), (64, 256, 160))), 'ENDLESS_LABEL')
                p.endless = dict(schema='FrostEndless/1', **labels)
            else:
                require(cmd['enabled'] is False, 'ENDLESS_LABEL')
                p.endless = None
            p._history.append(lambda: setattr(p, 'endless', old))
        else:
            raise ValueError('Acción de mapa desconocida.')
        self.revision += 1
        return self._state(height=op in ('stroke', 'undo'), selected=selected)

    def action(self, route, data):
        if route == 'catalog':
            scenes = [dict(key=k, title=v, campaign=bool(self.profile['cities'][k]['campaign']),
                           variants=variants(k, self.profile)) for k, v in TITLES.items()]
            resources = {k: RESOURCES[v][0] for k, v in self.profile['roles']['resources'].items()}
            return dict(scenes=scenes, resources=resources, structures=list(self.rows.values()),
                        current=self._state(full=True) if self.project else None)
        if route == 'open':
            return self._load(_open(data, self.profile))
        require(type(data) is dict, 'Se requiere un objeto JSON.')
        if self.project:
            require(data.get('revision') == self.revision, 'Otra ventana ha editado el mapa. Actualiza la página.')
        if route == 'edit' and data.get('op') == 'new':
            key = data['scene']
            p = Project.new(key, self.profile, variant=data.get('variant'), name=TITLES[key])
            p.blank = False
            return self._load(p)
        require(self.project, 'Crea o abre un mapa.')
        if route == 'edit':
            return self._edit(data)
        if route == 'save':
            with tempfile.TemporaryDirectory() as temp:
                path = Path(temp).resolve()/'Mapa.frostproject'
                return self.project.save(path).read_bytes()
        if route == 'export':
            return _export(self.project)
        raise ValueError('Acción de mapa desconocida.')
