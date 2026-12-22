"""Lienzos de las ciudades de Steam 1.6.1 fuera del modo de campaña."""
from collections import Counter
import math
import struct
import uuid

import frostmaps
import integration as api


SOURCE = frostmaps.BUILDERS
SOURCE_SHA = '2bf86f7c18967e022cc358f5bd8862e8963e04c1a37634b7b6b47246faacaccf'

# IDs de EntityLayer de Builders_14, Var1.
LANDSCAPE = {
    8, 22, 30, 46, 64,  # acantilados, fondo y cobertura en los bordes
    18, 70, 82,         # terreno de la primera etapa, agua y orilla
    35, 36,             # detalle del terreno y calcomanías de costa y roca
}
BOUNDS = {
    11, 12, 29, 78,     # movimiento, cámara, visibilidad y cuadrícula
    66, 75, 92, 93, 94, # máscaras y grafos de colocación, oclusión y bloqueo
}
AMBIENT = {
    7, 17, 19, 21, 38, 59, 62, 69,  # sondas, luces y gradientes
    15, 47, 73, 81, 89, 90, 91,     # niebla, lluvia, gaviotas y sonido ambiental
}

# Identidad de las 14 escenas originales en MapProfile b7. Validar los IDs de
# capa por miembro: los mismos números tienen otros usos en otras ciudades.
SCENE_SET = '34265e5e00b19d1961b7ce79956731014d3c912df63d41f0aa5bb7f2f5dccf3a'

# Paisaje, límites y ambiente. Todas las capas elegidas son independientes
# de la variante. Se conservan las máscaras originales y las variantes de raíz.
PROFILES = {
    SOURCE: (LANDSCAPE, BOUNDS, AMBIENT),
    'ad2e7259': ({18, 22, 59, 68, 71, 73, 99},
                 {11, 12, 29, 45, 47, 75, 76, 79, 80},
                 {7, 19, 23, 25, 27, 28, 31, 33, 34, 37, 41, 42, 43, 65, 66, 82, 84, 86}),
    'e4fef29c': ({18, 22, 24, 35, 46, 47, 59},
                 {11, 12, 29, 45},
                 {7, 17, 19, 23, 25, 27, 28, 33, 34, 37, 41, 42, 43, 62, 65}),
    'd6a6e392': ({18, 46, 49, 50, 51},
                 {10, 11, 12, 29},
                 {7, 17, 19, 22, 23, 24, 25, 26, 27, 30, 31, 37}),
    '28f0e4a8': ({7, 29, 34, 36, 37, 40, 45, 46, 48},
                 {10, 12, 22, 28},
                 {8, 16, 19, 21, 25, 26, 27, 42, 44, 47, 50, 51, 52, 53}),
    '582e287e': ({18, 26, 31, 34, 35, 36, 39, 46},
                 {11, 12, 29, 45},
                 {7, 17, 19, 23, 25, 27, 28, 30, 37, 43, 48, 51, 52, 54}),
    '17f844ff': ({6, 7, 22, 30, 32, 33, 34, 35},
                 {10, 12, 53, 55},
                 {3, 16, 17, 19, 24, 26, 27, 36, 37, 42, 43, 44, 45, 46}),
    'fb7bd11e': ({3, 8, 28, 34, 44, 63, 64},
                 {19, 21, 22, 43},
                 {7, 10, 11, 12, 15, 23, 26, 29, 30, 37, 39, 40, 42, 57, 62}),
    '54321472': ({3, 10, 34, 63, 64},
                 {19, 21, 22, 24},
                 {7, 12, 15, 17, 23, 26, 29, 30, 31, 57, 61, 62}),
    '13c36b98': ({3, 10, 34, 63, 64},
                 {19, 21, 22, 28},
                 {7, 11, 12, 15, 17, 18, 23, 26, 29, 30, 31, 32, 33, 35, 36, 44, 57, 62}),
    '5c086a66': ({18, 22, 30, 35, 36},
                 {11, 12, 29, 40, 47, 48},
                 {4, 5, 7, 8, 13, 17, 19, 23, 24, 25, 26, 27, 31, 33, 34, 37, 38, 41, 42, 51, 52, 53, 55, 60, 64}),
    '814a3248': ({7, 29, 34, 36, 37, 40, 45, 46, 48},
                 {10, 12, 22, 28},
                 {8, 16, 18, 19, 21, 26, 27, 31, 42}),
    '06a7bdeb': ({18, 26, 31, 34, 35, 36, 39, 46},
                 {11, 12, 29, 45},
                 {7, 10, 17, 19, 23, 25, 27, 28, 30, 37, 40, 42}),
    'f3b88360': ({6, 7, 22, 30, 32, 33, 34, 35},
                 {10, 12, 53, 55},
                 {3, 16, 17, 19, 26, 27, 29, 42}),
}

# Elementos de obra o de prueba en capas mixtas. El cubo empleado como
# límite de cámara y cuadrícula se conserva, solo se excluye Cube_000 del cañón.
PROPS = {
    '64fbf0775d8b7587af4f5cfbf95a5a43',  # CLUTTER_Box_big_01
    '7b4a0ba240c8de97d846441c1f85591a',  # ENV_Refugees_broken_elevator_000
    '50b5950bba79ee95cb406bd706c3a33d',  # RES_Metal_Half_001
    'a559c789f9f3089ae148e591947e3caa',  # 1U_tech
}


def _generator(entity, net, position):
    """Conservar el centro elegido sin copiar la calle inicial de la campaña."""
    x, z = frostmaps.point(position)
    entity.position(x, z)
    start, end, _ = net['streetData']
    # F4: SerializationHelper, BaseRadius, Center y Rings. Recuperar el número
    # de anillos tras los segmentos verificados por frostmaps.street_graph.
    offset = start + 4
    for road in net['roads']:
        offset += 1 + 8 + 16 + (len(frostmaps.ARC) + 20 if road['span'] else len(frostmaps.LINE))
    radius, old_x, y, old_z, w, rings = struct.unpack_from('<5fI', entity.body, offset)
    api.require(radius == net['base'] and [old_x, old_z] == net['center']
                and 0 < rings <= 128 and offset + 24 + rings * 5 <= end, 'CANVAS_RINGS')
    block = struct.pack('<I5fI', 0, radius, x, y, z, w, rings)
    block += struct.pack('<BI', 1, 0) * rings
    entity.body[start:end] = block
    empty = dict(net, center=list(entity.xyz()[::2]),
                 streetData=[start, start + len(block), api.sha(block)])
    api.require(frostmaps.street_graph(entity.body, empty, []) == (0, 0, []),
                'CANVAS_GENERATOR_GRAPH')


def _apply_design(scene, original, net, design, compiled, profile, source):
    """Incorporar solo las altas declaradas por el proyecto sobre el lienzo."""
    center = net['id']
    api.require(set(design) - {'rules'} == {'anchors', 'objects'}
                and design['anchors'].keys() <= {center} & set(scene.city['anchors']),
                'CANVAS_UNSUPPORTED_DESIGN')
    if center in design['anchors']:
        _generator(original[center], net, design['anchors'][center])
        scene.items[center] = original[center]
    objects = {}
    for obj in design['objects']:
        key = frostmaps.validate_object(obj)
        if obj['enabled']:
            if source == SOURCE:
                import structures
                if obj['asset'] in frostmaps.MARKERS and 'role' not in obj:
                    continue
                structures.validate_blank(profile, obj, design['anchors'].get(center))
            else:
                api.require(obj.get('role', {}).get('kind') == 'Recurso', 'CANVAS_OBJECT_KIND')
            guid = uuid.uuid5(uuid.UUID(hex=scene.root), key).hex
            api.require(guid not in objects, 'CANVAS_DUPLICATE')
            objects[guid] = obj
    if compiled is None:
        api.require(not objects, 'CANVAS_MISSING_RESOURCES')
        return
    # compiled procede directamente de FrostMaps. Nunca se carga un miembro
    # binario del archivo de proyecto. El paisaje se toma siempre del original.
    edited = frostmaps.Scene(compiled, scene.city)
    api.require(edited.header == scene.header and original.keys() <= edited.items.keys()
                and edited.items.keys() - original.keys() == objects.keys(), 'CANVAS_BINDING')
    for guid, obj in objects.items():
        entity = edited.items[guid]
        if 'role' in obj:
            # FrostRoles publica una plantilla con identidad por instancia.
            api.require(entity.kind == 1281, 'CANVAS_ROLE')
        else:
            asset = obj['asset']
            template = profile['variants'].get(asset, [profile['assets'][asset][3]])[0]
            api.require(entity.template == template and entity.kind in (1, 5, 1281)
                        and profile['dependencies'][template][1] == entity.kind, 'CANVAS_DONOR')
        api.require(entity.parent == scene.root
                    and entity.name == b'FrostMaps_' + guid.encode()
                    and math.dist(entity.xyz()[::2], obj['pos']) < .002, 'CANVAS_POSITION')
        # La capa 2 predeterminada de Infinito excluye Constructores. Como en
        # frostmaps.place para parcelas, usar la capa de la red seleccionada.
        if not scene.city['campaign']:
            entity.layer = original[center].layer
        scene.items[guid] = entity


def blank(raw, profile, *, source=SOURCE, variant=None, compiled=None, design=None):
    """Construir en memoria. El publicador asigna ruta y raíz privadas después."""
    api.require(source in PROFILES and profile['members'].keys() >= PROFILES.keys()
                and api.identity({k: profile['members'][k][1] for k in PROFILES}) == SCENE_SET
                and profile['members'][source][:2] == ['scenes', api.sha(raw)], 'CANVAS_SOURCE')
    city = profile['cities'][source]
    points = profile['points'][source]
    if source == SOURCE:
        variants = ['Var1']
    else:
        from project import variants as scene_variants
        variants = scene_variants(source, profile)
    variant = variants[0] if variant is None else variant
    api.require(variant in variants, 'CANVAS_VARIANT')
    mode = 'builders' if variant and variant.startswith('Builders') else 'normal'
    if design is not None:
        api.require(frostmaps.street_mode(city, design) == mode
                    and not (city['campaign'] and 'rules' in design), 'CANVAS_MODE')
    scene = frostmaps.Scene(raw, city)
    original = scene.items
    nets = profile['grids'][source]['nets']
    net = nets[mode]
    center = net['id']
    # La calle está serializada en el centro. Comprobar cada red en una
    # copia antes de retirar a sus propietarios y todos los sectores.
    segments = sum(frostmaps.street_graph(original[n['id']].body.copy(), n, [])[0]
                   for n in nets.values())
    rings = frostmaps.original_bounds(scene)
    landscape, bounds, ambient = PROFILES[source]
    allowed = landscape | bounds | ambient
    scene.items = {g: e for g, e in original.items()
                   if e.layer in allowed and e.template not in PROPS and e.name != b'Cube_000'}
    removed = original.keys() - scene.items.keys()
    api.require(points.keys() <= removed and set(city['anchors']) <= removed
                and all(n['id'] in removed for n in nets.values())
                and city['areas'].keys() <= removed
                and all(e.kind != 1281 and (e.parent == scene.root or e.parent in scene.items)
                        for e in scene.items.values()), 'CANVAS_DEPENDENCY')
    api.require(rings and frostmaps.original_bounds(scene) == rings
                and {b'CAMERA_BOUNDS', b'GRID_BOUNDS', b'PLACEMENT_MASK', b'SNOW_TERRAIN'}
                <= {e.name for e in scene.items.values()},
                'CANVAS_BOUNDS')
    counts = Counter(e.layer for e in scene.items.values())
    if design is not None:
        _apply_design(scene, original, net, design, compiled, profile, source)
    else:
        api.require(compiled is None, 'CANVAS_MISSING_DESIGN')
    output = scene.encode()
    has_center = center in scene.items
    return output, dict(source=source, source_sha256=api.sha(raw), variant=variant,
                        sha256=api.sha(output),
                        entities=len(scene.items), removed=len(removed)-has_center,
                        resources_removed=len(points), anchors_removed=len(city['anchors'])-has_center,
                        generator=has_center, added=len(scene.items.keys()-original.keys()),
                        street_segments_removed=segments, rings=[len(r) for r in rings],
                        landscape=sum(counts[k] for k in landscape),
                        bounds=sum(counts[k] for k in bounds),
                        ambient=sum(counts[k] for k in ambient))
