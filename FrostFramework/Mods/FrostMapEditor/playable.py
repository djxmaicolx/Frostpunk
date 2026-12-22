"""Construir una ciudad jugable privada sin reasignar ninguna ciudad de campaña."""
from pathlib import Path
import frostmaps
from integration import read_json, require, sha
import canvas
import preview
import hot_play
from project import Project, compile_saved
from project_publish import private_ground


def _restore_startup(base, edited, placed, profile):
    """Reponer solo en la prueba el armazón de campaña de Builders_14.

    La escena de edición carece de red de calles inicial y de parcelas de
    obra. La de prueba conserva ambas junto con el almacén, las secuencias
    y los muelles. No reintroducir las 88 fuentes de recursos del original.
    """
    scene = frostmaps.Scene(base, edited.city)
    points = profile['points'][canvas.SOURCE]
    require(len(points) == 88 and points.keys() <= scene.items.keys(), 'PLAY_POINTS')
    for guid in points:
        del scene.items[guid]
    for item in placed:
        guid = item['guid']
        require(guid not in scene.items and edited.items[guid].parent == scene.root, 'PLAY_PLACEMENT')
        scene.items[guid] = edited.items[guid]
    raw = scene.encode()
    require(all(bytes.fromhex(guid) not in raw for guid in points), 'PLAY_POINT_REFERENCE')
    return raw, len(points)


def prepare(fw, project: Project, scratch: Path, number=0):
    """Devolver (payload, informe) para el VFS de la misma sesión."""
    saved = project.saved_copy()
    require(saved.scene == canvas.SOURCE and saved.variant == 'Var1', 'EDITOR_INCOMPATIBLE_SCENE')
    profile = read_json(Path(frostmaps.__file__).with_name('MapProfile.json'))
    city = profile['cities'][canvas.SOURCE]
    design = saved.doc['design']
    center = city['center']
    anchors = design['anchors']
    require(not saved.blank or center in anchors, 'PLAY_GENERATOR_REQUIRED')
    require(frostmaps.point(anchors.get(center, [0, 0])) == [0, 0], 'PLAY_GENERATOR_ORIGIN')
    require(not any(obj['enabled'] and obj.get('role', {}).get('kind') == 'Generador'
                    for obj in design['objects']), 'PLAY_GENERATOR_DUPLICATE')
    index = preview.scene_index(fw, profile)
    base = preview.originals(fw, profile, index)
    files, extras, layers, stats = compile_saved(saved, fw, scratch, base=base)
    edited = frostmaps.Scene(files['binaryscene'], city)
    placed, markers = preview.check_objects(edited, design, stats['design'])
    removed = 0
    warnings = ['La prueba usa la campaña de El último otoño con su DLC y su población inicial.']
    if saved.blank:
        files['binaryscene'], removed = _restore_startup(base['binaryscene'], edited, placed, profile)
        warnings.append('Solo en la prueba se conservan el almacén, la calle inicial, los muelles, '
                        'la obra y las secuencias de campaña. Se retiran los 88 recursos originales.')
    if markers:
        warnings.append('Los marcadores de diseño no generan entidades jugables.')
    if layers:
        warnings.append('Los cambios del terreno corresponden a la etapa inicial, antes de la nieve.')

    ready = frostmaps.Scene(files['binaryscene'], city)
    generator = ready.items[center]
    require(set(city['anchors']) <= ready.items.keys() and generator.xyz()[::2] == (0., 0.)
            and sum(item.template == generator.template for item in ready.items.values()) == 1
            and city['areas'].keys() <= ready.items.keys(), 'PLAY_STARTUP')
    slot = hot_play.slot(number)
    doc = slot['document']
    extras = hot_play.rebind(files,extras,doc,placed)
    files, extras, ground = private_ground(fw,files,extras,layers,document=doc)
    del extras['templates'][hot_play.frostmesh.CATALOG]
    members = {}
    scene = preview.private_scene(files,city,'play',index,members,ground['guid'],target=slot['route'])
    if design.get('rules') is not None:
        warnings.append('Se aplican las reglas de inicio de El último otoño a la ciudad privada.')
    info = dict(stats['design'], rules=False)
    report = dict(scene, scenario_id=slot['scenario'], city_id=slot['city'], title=saved.name,
                  blank=saved.blank, saved_sha256=saved._saved[1], variant=saved.variant,
                  design=info, terrain=stats['terrain'], placed=placed, markers=markers,
                  warnings=warnings, removed=removed, runtime_verified=False)
    return dict(extras, scenes=members), report
