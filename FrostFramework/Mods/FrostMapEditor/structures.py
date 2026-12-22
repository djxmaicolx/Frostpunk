"""Colocación en el plano XZ de Builders_14. Llamar a prime una vez por sesión."""
from collections import Counter
import math
import uuid

import frostmaps
import frostroles
from integration import require


HOUSE = '86688d49'
BUILDINGS = {
    '41215161': 'Arena de lucha', '423053c3': 'Cocina', '5b1cd890': 'Extractor de carbón',
    '740303b2': 'Tienda', '7853f4fd': 'Cabaña de cazadores', '81037a91': 'Taberna',
    '8c59d3f0': 'Taller', '8e69b712': 'Fosa de nieve', 'c17907e8': 'Aserradero',
    'd23f4f20': 'Barracón', 'e5668414': 'Baliza', 'f3afc41c': 'Puesto de recolección',
    'f8e7d530': 'Puesto médico', HOUSE: 'Casa',
}
DETAILS = {
    '2e1c4cca': 'Centro de vapor', '4556fa4f': 'Caseta del ascensor',
    '692668ea': 'Depósito de transporte en ruinas', '9f371d81': 'Farola',
    'd7071315': 'Valla', 'f9258c33': 'Estación de transbordo',
    '2d5aca7d': 'Veta de carbón', '3cf545c3': 'Veta de acero',
    '3eb1db91': 'Restos de metal', 'b923b240': 'Restos de madera',
    'c275b7db': 'Anclaje de perforadora', '43a177a0': 'Barcaza', 'ef466fb0': 'Pino',
    '2788cec9': 'Puesto de recolección', '2b352536': 'Centro de propaganda',
    '737302b4': 'Extractor de carbón', '80468b3a': 'Acería', '902bae33': 'Barracón',
    '93d96ac5': 'Mina de carbón', 'a2cb6946': 'Puesto de guardia',
    'a4f74c5d': 'Depósito de recursos', 'acbf1937': 'Barracón sin luz',
    'ad8484c3': 'Casa', 'c03d1715': 'Puesto de guardia', 'c0573005': 'Mina de carbón',
    'c13e5f3c': 'Enfermería', 'cc9ec559': 'Refugio de cazadores', 'f6525b65': 'Taller',
}
GROUPS = {
    'city': ('Infraestructura', 'Zona de obras'),
    'forest': ('Vegetación', 'Árbol'),
    'rock': ('Relieve', 'Roca'),
    'ruin': ('Ruinas', 'Ruina'),
    'deposit': ('Yacimientos', 'Mineral de hierro'),
    'wood': ('Recursos', 'Madera'), 'coal': ('Recursos', 'Carbón'),
    'steel': ('Recursos', 'Acero'), 'core': ('Recursos', 'Núcleo de vapor'),
}
_sources = {}


def _label(asset, group, path):
    if asset in BUILDINGS:
        return 'Edificios', BUILDINGS[asset]
    category, name = GROUPS[group]
    if group == 'rock':
        for part, label in (('cliff', 'Acantilado'), ('snowwall', 'Muro de nieve'),
                            ('snow', 'Nieve'), ('steps', 'Escalones'), ('crack', 'Grieta'),
                            ('icy_shelf', 'Cornisa de hielo'), ('small', 'Roca pequeña'),
                            ('middle', 'Roca mediana')):
            if part in path.rsplit('/', 1)[-1]:
                name = label
                break
    return category, DETAILS.get(asset, name)


def catalog(profile):
    """Un modelo por donante nativo y la variante de Casa de FrostRoles."""
    roles = profile['roles']
    rows = []
    for asset, source in [*profile['assets'].items(), (HOUSE, None)]:
        if not source and asset != HOUSE:
            continue
        mesh = roles['meshes'][asset]
        path, kind, flags, children = profile['dependencies'][mesh]
        require(kind == 1 and not flags and not children, 'EDITOR_MESH_UNSUPPORTED')
        category, name = _label(asset, source[2] if source else 'city', path)
        rows.append(dict(key=asset, asset=asset, name=name, category=category, template=mesh))
    count = Counter((r['category'], r['name']) for r in rows)
    seen = Counter()
    for row in rows:
        key = row['category'], row['name']
        if count[key] > 1:
            seen[key] += 1
            row['name'] += f' {seen[key]:02d}'
    return sorted(rows, key=lambda r: (r['category'] != 'Edificios', r['category'], r['name']))


def supported(profile, obj):
    asset = obj['asset']
    if asset == HOUSE:
        return obj.get('role') == dict(kind='Vivienda', template=profile['roles']['house']) and 'polar' in obj
    return bool(profile['assets'].get(asset)) and asset in profile['roles']['meshes']


def radial(profile, obj):
    if obj['asset'] == HOUSE:
        return True
    src = profile['assets'].get(obj['asset'])
    return bool(src and src[1] in profile['cities'][src[0]]['areas'])


def validate_blank(profile, obj, center):
    require(supported(profile, obj), 'CANVAS_OBJECT_KIND')
    if obj['asset'] == HOUSE:
        frostroles.resolve(profile, obj, True)
    elif 'role' in obj:
        require(type(obj['role']) is dict and obj['role'].get('kind') == 'Recurso', 'CANVAS_OBJECT_KIND')
        frostroles.resolve(profile, obj, True)
    else:
        require(obj['amount'] == 1 and (obj['asset'] not in profile['lots'] or 'polar' in obj),
                'CANVAS_OBJECT_KIND')
    if radial(profile, obj):
        require(center is not None, 'EDITOR_GENERATOR_REQUIRED')
        require(center == [0, 0], 'EDITOR_GENERATOR_ORIGIN')


def prime(framework, profile):
    """Leer una vez las matrices de FrostMaps, la costa y las cajas de pilas."""
    import gameplay_resources as gp
    import live_objects
    source = frostmaps.BUILDERS
    key = profile['members'][source][1]
    if key in _sources:
        return
    rows = {r['key']: r for r in catalog(profile)}
    by_scene = {}
    for asset, spec in profile['assets'].items():
        if spec:
            scene, guid, _, template = spec
            by_scene.setdefault(scene, []).append((asset, guid, template))
    from story import SCENES
    data = gp.members(framework,profile,dict.fromkeys([*by_scene,*SCENES],[]))['scenes']
    boxes = {}
    for scene, records in by_scene.items():
        loaded = frostmaps.Scene(data[int(scene, 16)], profile['cities'][scene])
        for asset, guid, template in records:
            donor = loaded.items[guid]
            require(donor.template == template, 'EDITOR_LIVE_DONOR')
            live_objects._BASES[profile['members'][scene][1], guid] = live_objects._MATRIX.unpack_from(
                donor.body, 43)[:12]
            pile = profile['grids'][scene]['piles'].get(guid)
            if pile:
                x, _, z = donor.xyz()
                boxes[asset] = [op(p[j] for p in pile) - c for op in (min, max)
                                for j, c in enumerate((x, z))]
    for key in SCENES:
        raw = data[int(key,16)]
        bounds = frostmaps.original_bounds(frostmaps.Scene(raw,profile['cities'][key]))
        _sources[profile['members'][key][1]] = rows, boxes, bounds, raw


def _parcel(project, obj, lot, bounds, raw):
    """Mismo ajuste que Project.move, comprobando la parcela antes de insertarla."""
    profile, design = project.profile, project.doc['design']
    scene = frostmaps.Scene(raw, profile['cities'][project.scene])
    if not project.blank:
        scene.anchors(design['anchors'], lambda _: scene)
    grid = profile['grids'][project.scene]
    if project.blank and project.scene!=frostmaps.BUILDERS:
        # El lienzo ya no contiene pilas, parcelas ni calles de la campaña.
        network = dict(project._network(),occupied=[],roads=[])
        grid = dict(grid,piles={},nets={'normal':network})
        scene.items[network['id']].position(*design['anchors'].get(network['id'],network['center']))
    net, center, occupied, piles = frostmaps.polar_layout(scene, profile, design,
                                                         project.doc['moves'], grid)
    net = dict(net, roads=net['roads'] + design.get('streets', []))
    occupied.extend(o['polar'] for o in design['objects'] if o['enabled'] and 'polar' in o)
    x, z = (n - c for n, c in zip(obj['pos'], center))
    depth, step = lot['depth'], net['step']
    ring = round((math.hypot(x, z) - net['base']) / step - depth/2)
    # Si el clic cae sobre la obra, tomar el primer anillo edificable.
    first = math.ceil((frostmaps.reserve(net,lot)-net['base']) / step)
    ring = max(0, first, ring)
    radius = net['base'] + step*(ring + depth/2)
    require(0 <= ring <= 128 and radius > 0, 'MAP_POLAR_RESERVED_OR_DEPTH')
    width = math.ceil(lot['width']/.68) * .68 * step
    span = math.degrees(width/radius)
    angle = (math.degrees(math.atan2(z, x)) - span/2) % 360
    sector = dict(ring=ring, depth=depth, turn=0, start=angle, span=span)
    pos, rotation, outline = frostmaps.polar_pose(net, center, lot, sector)
    require(frostmaps.polar_free(net, sector, occupied, design.get('zones') or bounds, piles, outline),
            'MAP_POLAR_BLOCKED')
    height = depth*step
    obj.update(pos=pos, rotation=rotation, polar=sector, solid=True,
               footprint=[-width/2, -height/2, width/2, height/2])


def place(project, key, x, z):
    """Añadir una instancia editable. Las estructuras radiales necesitan centro."""
    profile = project.profile
    from story import SCENES
    require(project.scene in SCENES, 'EDITOR_INCOMPATIBLE_SCENE')
    source = _sources.get(profile['members'][project.scene][1])
    require(source, 'EDITOR_STRUCTURE_PROFILE')
    return place_from(project, key, x, z, source)


def place_from(project, key, x, z, source):
    """Colocar con las fichas, cajas, límites y escena del adaptador de plataforma."""
    profile = project.profile
    rows, boxes, bounds, raw = source
    require(type(key) is str and key in rows and len(project._objects) < 1500, 'EDITOR_STRUCTURE')
    # Las mallas decorativas no reservan parcelas. El campo footprint solo se
    # usa para validar obstáculos sólidos, con las cajas de las pilas de F4.
    obj = dict(id=str(uuid.uuid4()).upper(), name=rows[key]['name'], asset=key, amount=1,
               enabled=True, pos=frostmaps.point([x, z]), elevation=0, rotation=0, scale=1,
               solid=key in boxes, footprint=list(boxes.get(key, (-.5, -.5, .5, .5))))
    if radial(profile, obj):
        center = project.doc['design']['anchors'].get(project._network()['id'])
        if project.scene != frostmaps.BUILDERS:
            center = center or project._network()['center']
        elif project.blank:
            require(center is not None, 'EDITOR_GENERATOR_REQUIRED')
            require(center == [0, 0], 'EDITOR_GENERATOR_ORIGIN')
        require(math.dist(obj['pos'], center or [0, 0]) > .001, 'MAP_CENTER_COLLISION')
    lot = profile['lots'].get(key)
    if key == HOUSE:
        obj.update(role=dict(kind='Vivienda', template=profile['roles']['house']), polar={})
        _, lot = frostroles.resolve(profile, obj, project.scene==frostmaps.BUILDERS)
    if lot:
        _parcel(project, obj, lot, bounds, raw)
    frostmaps.validate_object(obj)
    project._objects.append(obj)
    project._history.append(project._objects.pop)
    return obj['id']
