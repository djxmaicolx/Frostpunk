"""Poses de la vista actual, sin guardar, compilar escenas ni tocar el repositorio.

Al abrir un diseño importado, prime(framework, project) lee una sola vez las
bases de sus donantes. catalog(profile) y poses(project) trabajan en memoria.
"""
import struct
import uuid

import frostmaps
import frostroles
from integration import require
from isolated_objects import GENERATOR_SITE


_MATRIX = struct.Struct('<16f')
_IDENTITY = frostroles.IDENTITY


def catalog(profile):
    """Claves de los modelos que el usuario puede añadir durante la sesión."""
    roles = profile['roles']
    donors = [roles['specs'][template]['donor'] for template in roles['resources'].values()]
    result = {key: roles['meshes'][key] for key in donors}
    result['generator'] = GENERATOR_SITE
    require(len(result) == 5 and all(profile['dependencies'][g][1:] == [1, 0, []]
                                     for g in result.values()), 'EDITOR_LIVE_CATALOG')
    return result


def _orientation(x, z, y=1.):
    return (x, 0., z, 0., 0., y, 0., 0., -z if z else 0., 0., x, 0.)


# F4, Local location matrix de los tres donantes de Colonia de otoño. El
# perfil de gráficos redondea esta orientación y añade un desplazamiento de
# malla. FrostMaps.place utiliza la matriz de la entidad antes de esos ajustes.
_CITY = '6a180957d3c4601f5005531a230112e5acbf8bebf2586c47c1af53d1dfe86748'
_FOREST = 'dd877b3e09c2488440876a08a7b63fe4a4f99d03dadee0b9b34b4e5addafe6aa'
_BASES = {
    (_CITY, '2ee4c4e8916b3db6fd4301f64ddb850a'): _orientation(.1508503407239914, .9885565638542175),
    (_CITY, 'c3b3a6e8d71b0193f743117829090f13'): _orientation(-.9410157799720764, .33836111426353455),
    (_FOREST, '408f965b3c67359f8a461b1f69d7bb0a'): _orientation(.9999991655349731, 0., .9999991655349731),
}


def _objects(project):
    """Reproducir la elección de donante de FrostMaps y FrostRoles."""
    from story import SCENES
    require(project.scene in SCENES and (project.scene!=frostmaps.BUILDERS or project.variant=='Var1'),
            'EDITOR_INCOMPATIBLE_SCENE')
    profile = project.profile
    for obj in project.doc['design']['objects']:
        if not obj['enabled'] or obj['asset'] in frostmaps.MARKERS:
            continue
        asset = obj['asset']
        angle, scale = obj['rotation'], obj['scale']
        if asset.startswith('ff_static_'):
            require(asset in profile.get('editorModels',{}) and 'role' not in obj and
                    'polar' not in obj, 'EDITOR_MODEL_REQUIRED')
            yield obj, None, angle, scale
            continue
        if 'role' in obj:
            base, _ = frostroles.resolve(profile, obj, project.scene==frostmaps.BUILDERS)
            if obj['role']['kind'] == 'Recurso':
                # FrostRoles.place deja la rotación y la escala en la plantilla
                # del recurso y usa identidad para la instancia de ciudad.
                yield obj, None, 0., 1.
                continue
            sector = obj.get('polar')
            require(base and sector, 'EDITOR_MESH_UNSUPPORTED')
            asset = profile['roles']['specs'][base]['donor']
            bearing = profile['lots'][asset]['bearing']
            angle = sector['start'] + sector['span']/2 - bearing + sector['turn']*90
            scale = 1.
        donor = profile['assets'].get(asset)
        require(donor, 'EDITOR_MESH_UNSUPPORTED')
        yield obj, donor, angle, scale


def prime(framework, project):
    """Conservar solo las tres primeras filas de cada matriz, agrupando lecturas."""
    import gameplay_resources as gp
    profile = project.profile
    needed = {}
    for _, donor, _, _ in _objects(project):
        if donor:
            scene, guid, _, template = donor
            if (profile['members'][scene][1], guid) not in _BASES:
                needed.setdefault(scene, {})[guid] = template
    for key, items in needed.items():
        raw = gp.members(framework, profile, {key: []})['scenes'][int(key, 16)]
        scene = frostmaps.Scene(raw, profile['cities'][key])
        for guid, template in items.items():
            entity = scene.items[guid]
            require(entity.template == template, 'EDITOR_LIVE_DONOR')
            _BASES[profile['members'][key][1], guid] = struct.unpack_from('<12f', entity.body, 43)


def parts(profile, asset):
    """F7 recoge la matriz de cada pieza ya orientada con su donante."""
    roles = profile['roles']
    main = roles['meshes'][asset]
    group = roles['visuals'].get(asset, [[main, _IDENTITY]])
    require(1 <= len(group) <= 16 and group[0][0] == main, 'EDITOR_VISUAL_GROUP')
    result = []
    for guid, transform in group:
        require(profile['dependencies'][guid][1:] == [1, 0, []] and len(transform) == 16 and
                max(abs(transform[i]) for i in (3,7,11)) < .0001 and abs(transform[15]-1)<.0001,
                'EDITOR_VISUAL_PART')
        # Los datos redondeados de F7 incluyen pequeñas desviaciones de W.
        # Mantener una matriz afín exacta, también al adjuntarla a otra pose.
        matrix = list(transform)
        matrix[3] = matrix[7] = matrix[11] = 0
        matrix[15] = 1
        result.append([guid, matrix])
    source = profile['assets'].get(asset)
    if source and (source[2] in ('forest', 'deposit') or asset == '4556fa4f'):
        # Las coordenadas de grupo de un bosque o un yacimiento pertenecen
        # al paisaje donante. Centrar la primera pieza en el puntero sin
        # alterar la escala, orientación ni separación de las secundarias.
        offset = result[0][1][12:15]
        for _, matrix in result:
            matrix[12:15] = [v - d for v,d in zip(matrix[12:15],offset)]
    return result


def preload(profile, catalog):
    """Incluir las piezas secundarias en la precarga de cada escena privada."""
    result = set(catalog.values())
    for key in catalog:
        if key in profile['roles']['meshes']:
            result.update(guid for guid, _ in parts(profile, key))
    return result


def poses(project, *, rendered=False):
    """Matrices float32 en orden Liquid, traslación X,Y,Z en los índices 12–14."""
    profile = project.profile
    city = profile['cities'][project.scene]
    root = uuid.UUID(hex=city['root'])
    result = []
    seen = set()
    for obj, donor, angle, scale in _objects(project):
        key = frostmaps.validate_object(obj)
        require(key not in seen, 'MAP_DUPLICATE_OBJECT')
        seen.add(key)
        x, z = obj['pos']
        y = obj['elevation']
        # Las mallas externas conservan la altura explícita del importador.
        if rendered and not obj['asset'].startswith('ff_static_'):
            # La orientación del donante ya forma parte de F7. Aplicarla otra
            # vez aquí giraría el edificio y sus puertas en sentidos distintos.
            from live_view import sample
            require(project._height is not None, 'EDITOR_HEIGHT_REQUIRED')
            level = sample(project._height, x, z)
            if level is not None:
                y += level
            matrix = frostroles.local(_IDENTITY, obj['rotation'], obj['scale'])
            matrix[12:15] = (x, y, z)
            matrix = _MATRIX.unpack(_MATRIX.pack(*matrix))
        elif obj['asset'].startswith('ff_static_'):
            entity = frostmaps.Entity(b'', '', '', 1, 0, bytes(43) + _MATRIX.pack(*_IDENTITY))
            entity.transform(x, z, y, angle, scale)
            matrix = _MATRIX.unpack_from(entity.body, 43)
        elif donor:
            scene, guid, _, _ = donor
            basis = _BASES.get((profile['members'][scene][1], guid))
            require(basis is not None, 'EDITOR_LIVE_DONOR_REQUIRED')
            # Usar el mismo cálculo y redondeo que frostmaps.place.
            entity = frostmaps.Entity(b'', '', '', 1, 0, bytes(43) + _MATRIX.pack(*basis, 0, 0, 0, 1))
            entity.transform(x, z, y, angle, scale)
            matrix = _MATRIX.unpack_from(entity.body, 43)
        else:
            matrix = _MATRIX.unpack(_MATRIX.pack(*_IDENTITY[:12], x, y, z, 1))
        result.append(dict(id=obj['id'], asset=obj['asset'], matrix=list(matrix),
                           guid=uuid.uuid5(root, key).hex))
    center = project.doc['design']['anchors'].get(city['center'])
    if center is not None:
        x, z = frostmaps.point(center)
        matrix = _MATRIX.unpack(_MATRIX.pack(*_IDENTITY[:12], x, 0, z, 1))
        result.append(dict(id='generator', asset='generator', matrix=list(matrix),
                           guid=uuid.uuid5(root, 'EditorGenerator').hex))
    return result
