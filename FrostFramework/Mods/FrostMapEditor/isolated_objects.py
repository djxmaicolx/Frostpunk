"""Vista de las mallas del diseño sobre el lienzo sin simulación de ciudad."""
import struct

import frostmaps
import frostmesh
from frost_ids import murmur2
from integration import require, sha

import canvas
import structures


# F4, Builders_14. Mismo MeshSolid que FrostMaps.place_static usa con FrostMesh.
DONOR = '3a3ac61d140b248fd749142e568a6a05'
GENERATOR_SITE = '4c683f1ddbdcb485ff494d29e3733be9'


def _meshes(profile):
    """Resolver los asset de FrostEditor desde su ruta en el catálogo, solo tipo 1."""
    meshes = {}
    for guid, (path, kind, flags, children) in profile['dependencies'].items():
        if kind != 1 or flags or children or not path.startswith('templates/' + frostmesh.DIRECTORY):
            continue
        route = path.removeprefix('templates/') + '.binarytemplate'
        ident = f'{murmur2(route.encode()):08x}'
        require(ident not in meshes, 'EDITOR_MESH_COLLISION')
        meshes[ident] = guid
    return meshes


def visual_scene(base, project, files, extras, stats):
    """Tras compile_saved y antes de private_ground. El proyecto queda intacto."""
    saved = project.saved_copy()
    profile = saved.profile
    city = profile['cities'][canvas.SOURCE]
    require(saved.scene == canvas.SOURCE and stats['variant'] == 'Var1'
            and extras.keys() <= {'templates'}, 'EDITOR_VISUAL_SOURCE')
    design = saved.doc['design']
    raw, report = canvas.blank(base['binaryscene'], profile)
    scene = frostmaps.Scene(raw, city)
    compiled = frostmaps.Scene(files['binaryscene'], city)
    donor = frostmaps.Scene(base['binaryscene'], city).items[DONOR]
    require(donor.kind == 1 and len(donor.body) == 238 and
            donor.template == 'fde19ae408dbe0bf014a53b5ad386508', 'EDITOR_MESH_PROFILE')
    meshes = _meshes(profile)
    placed = []
    for obj in design['objects']:
        if not obj['enabled'] or obj['asset'] in frostmaps.MARKERS:
            continue
        key = frostmaps.validate_object(obj)
        asset = obj['asset']
        if asset.startswith('ff_static_'):
            template = profile.get('editorModels', {}).get(asset, {}).get('template')
            require(template and 'role' not in obj and 'polar' not in obj
                    and profile['dependencies'].get(template, [None, None])[1] == 1,
                    'EDITOR_MESH_UNSUPPORTED')
        else:
            template = meshes.get(asset)
            require(template and structures.supported(profile, obj), 'EDITOR_MESH_UNSUPPORTED')
        guid, mesh = scene.clone(donor, key, scene.root, city['layer'])
        entity = compiled.items[guid]
        require(entity.parent == compiled.root and entity.name == mesh.name, 'EDITOR_MESH_BINDING')
        mesh.template = template
        # Pose ya resuelta por FrostMaps, incluido el giro del donante polar.
        # Nunca copiar Building, StreetNetwork ni componentes de la simulación.
        mesh.body[43:107] = entity.body[43:107]
        scene.templates.add(template)
        placed.append(dict(id=obj['id'], guid=guid, template=template, source=entity.template))
    require(len(placed) == stats['design']['objects'], 'EDITOR_MESH_COUNT')
    position = design['anchors'].get(city['center'])
    if position is not None:
        # Señalar el centro con la malla de obra, sin Generator_Builders.
        _, mesh = scene.clone(donor, 'EditorGenerator', scene.root, city['layer'])
        mesh.template = GENERATOR_SITE
        struct.pack_into('<16f', mesh.body, 43, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0,
                         position[0], 0, position[1], 1)
        scene.templates.add(mesh.template)

    # Regenerar la precarga partiendo de la costa original. No publicar las
    # plantillas con roles ni la precarga de edificios producida por FrostMaps.
    result = {}
    frostmaps.preload(scene, profile, lambda key: base['reslist'], result, report)
    reslist = result.get('scenes', {}).get(int(city['reslist'][0], 16), base['reslist'])
    output = scene.encode()
    require(not any(e.kind == 1281 for e in scene.items.values()), 'EDITOR_CITY_COMPONENT')
    report.update(entities=len(scene.items), meshes=placed, generator=position, sha256=sha(output))
    return dict(base, binaryscene=output, reslist=reslist), {}, report
