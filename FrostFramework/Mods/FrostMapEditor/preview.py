"""Escenas privadas del editor. No se publica ninguna clave del mapa de partida."""
from pathlib import Path
import math
import uuid
import zlib

import frostmaps
from frost_ids import murmur2
import gameplay_resources as gp
import integration as api

import canvas
from project import Project, compile_saved
from project_publish import private_ground

ORIGIN = b'CityMaps/BUILDERS/Builders_14'
EXTENSIONS = ('binaryscene', 'gi', 'opt', 'reslist')
TERRAIN = 'feaa4d843236d38fbe4f7a4a01dd5bbd'
require = api.require


def scene_index(framework, profile):
    index = api.read_verified(api.resources(framework) / 'scenes.idx')[0]
    require(api.sha(index) == profile['indices']['scenes'], 'EDITOR_SCENES_INDEX')
    return {i: row for i, *row in gp.ENTRY.iter_unpack(index[11:])}


def originals(framework, profile, index):
    # Builders_14 tiene un opt vacío. gameplay_resources.members solo admite
    # este caso en Llanura. Comprobamos la entrada vacía exacta de F1 aquí.
    opt_id = 0xbcb68dc1
    n, size, offset, flag = index[opt_id]
    require((n, size, flag) == (16, 0, 1), 'EDITOR_OPT')
    with (api.resources(framework) / 'scenes.dat').open('rb') as src:
        src.seek(offset)
        opt = src.read(n)
    require(api.sha(opt) == 'c6cc821ead1d027b62c79325f26137c7e066612deb471585358faf07b38b8142'
            and not zlib.decompressobj(31).decompress(opt, 1), 'EDITOR_OPT_BODY')
    extra = {'c6dc776f': ['scenes',
             'a548a7f780c926771f1aa333776309dc25d7ed7ecfcab93a364ce10778e0b168',
             'c34173ba379ad8c76b07863705ab0fd42da2483583e8209d28e1d98ea3ce4004']}
    keys = [canvas.SOURCE, '1f35b360', *extra]
    items = gp.members(framework, dict(profile, members=profile['members'] | extra),
                       dict.fromkeys(keys, []))['scenes']
    items[opt_id] = b''
    return {ext: items[murmur2(ORIGIN.lower() + b'.' + ext.encode())] for ext in EXTENSIONS}


def private_scene(files, city, mode, index, payload, terrain=TERRAIN, *, target=None):
    """Como frostendless, aislar también las referencias internas de la raíz."""
    raw = files['binaryscene']
    if mode in ('new','custom'):
        from visibility import hide_bounds
        raw = hide_bounds(raw,city)
    old = bytes.fromhex(city['root'])
    key = api.sha(mode.encode() + raw)
    route = target or 'CityMaps/BUILDERS/ME_' + key[:8]
    root = api.sha(route.encode())[:32]
    require(len(route) == len(ORIGIN) and raw.count(ORIGIN) == 1 and raw.count(old) > 1
            and bytes.fromhex(root) not in raw, 'EDITOR_SCENE_ID')
    scene = raw.replace(ORIGIN, route.encode()).replace(old, bytes.fromhex(root))
    result = frostmaps.Scene(scene, dict(city, root=root))
    require(all(e.parent == root or e.parent in result.items for e in result.items.values())
            and scene.count(bytes.fromhex(terrain)) == 1, 'EDITOR_BINDING')
    require(scene.replace(route.encode(), ORIGIN).replace(bytes.fromhex(root), old) == raw,
            'EDITOR_REBIND')
    ids = {}
    for ext in EXTENSIONS:
        ident = murmur2((route + '.' + ext).lower().encode('ascii'))
        require(ident not in index and ident not in payload, 'EDITOR_MEMBER_COLLISION')
        ids[ext] = f'{ident:08x}'
        payload[ident] = scene if ext == 'binaryscene' else files[ext]
    return dict(route=route, root=root, members=ids, sha256=api.sha(scene),
                entities=len(result.items), terrain=terrain)


def check_objects(scene, design, report):
    # Validar cada instancia por su identidad derivada de la del proyecto.
    placed = []
    markers = []
    for obj in design['objects']:
        if not obj['enabled']:
            continue
        key = frostmaps.validate_object(obj)
        if obj['asset'] in frostmaps.MARKERS:
            markers.append(obj['id'])
            continue
        guid = uuid.uuid5(uuid.UUID(hex=scene.root), key).hex
        entity = scene.items[guid]
        x, _, z = entity.xyz()
        require(entity.name == b'FrostMaps_' + guid.encode()
                and math.dist([x, z], obj['pos']) < .002, 'EDITOR_OBJECT_POSITION')
        placed.append(dict(id=obj['id'], guid=guid, template=entity.template, position=[x,z]))
    require(len(placed) == report['objects'], 'EDITOR_OBJECT_COUNT')
    return placed, markers


def live_catalog(profile, project):
    import live_objects
    import structures
    catalog = live_objects.catalog(profile)
    catalog.update({row['asset']:row['template'] for row in structures.catalog(profile)})
    catalog.update({key:v['template'] for key,v in profile.get('editorModels',{}).items()})
    for obj in project._objects:
        require(not obj['enabled'] or obj['asset'] in frostmaps.MARKERS or obj['asset'] in catalog,
                'EDITOR_MESH_UNSUPPORTED')
    return catalog


def live_scene(files, base, profile, catalog):
    # La capa 4 mezcla muelles con ajustes de imagen. Solo recuperar el
    # perfil que señala la propia cabecera de Builders al entrar.
    city = profile['cities'][canvas.SOURCE]
    scene = frostmaps.Scene(files['binaryscene'], city)
    initial = '02385700bbe76fbddb4a28d6588fd834'
    source = frostmaps.Scene(base['binaryscene'], city)
    fse = source.items[initial]
    require(initial not in scene.items and fse.kind == 9 and fse.layer == 4 and
            fse.name == b'FSE_07-10_000' and fse.parent == scene.root and
            scene.header[56:72].hex() == fse.template, 'EDITOR_INITIAL_FSE')
    scene.items[initial] = fse
    dawn = 'e9a6c39d8a01b185524efb841cbbd67e'
    require(source.items[dawn].kind == 9 and source.items[dawn].template ==
            '3b2b81c93d0f50a4b64f16882bb72115', 'EDITOR_DAWN_FSE')
    scene.items[dawn] = source.items[dawn]
    for guid in ('dcac05bfc139e4b16b4e06c7d18f1535','faf5df24da7aa688be4a1da17c09942d',
                 '162210e483f9a8bf494c7185d2055404'):
        item = source.items[guid]
        require(item.kind==9 and item.layer==4 and item.parent==scene.root,'EDITOR_CYCLE_FSE')
        scene.items[guid]=item
    # La luz cenital de la excavación está en la capa de obra. Es una
    # entidad de raíz independiente y se precarga en la lista original.
    centre='eab7287908696895e64a1649adbce963'
    light=source.items[centre]
    require(light.name==b'CENTRAL LIGHT' and light.kind==8 and light.layer==63
            and light.template=='22cff7b0c6cc6180c440b54502bf3678'
            and light.parent==scene.root and centre not in scene.items,'EDITOR_AUTUMN_LIGHT')
    scene.items[centre]=light
    import live_objects
    scene.templates.update(live_objects.preload(profile,catalog))
    for guid,item in scene.items.items():
        if guid not in source.items:
            scene.templates.add(item.template)
    changes = {}
    frostmaps.preload(scene,profile,lambda key:base['reslist'],changes,{})
    deps = changes.get('scenes',{}).get(int(city['reslist'][0],16),base['reslist'])
    return dict(files, binaryscene=scene.encode(),reslist=deps)


def compile_pair(framework, path, scratch, steam_index):
    """El diseño se compila por FrostMaps sin activar reglas ni registrar una campaña."""
    import visual_catalog
    profile = api.read_json(Path(frostmaps.__file__).with_name('MapProfile.json'))
    visual_catalog.bind(framework, profile, steam_index)
    city = profile['cities'][canvas.SOURCE]
    index = scene_index(framework, profile)
    base = originals(framework, profile, index)
    payload = {}
    raw, removed = canvas.blank(base['binaryscene'], profile)
    import user_models, model_instances
    models, imported = user_models.load(framework,profile)
    model_instances.bind(profile,models)
    project = Project.open(path, profile) if path is not None else Project.new(canvas.SOURCE, profile)
    catalog = live_catalog(profile,project)
    clean = live_scene(dict(base,binaryscene=raw),base,profile,catalog)
    if not project._saved:
        project.save(scratch / 'Imported.frostproject')
    files, extras, terrain, stats = compile_saved(project, framework, scratch, base=base)
    from isolated_objects import visual_scene
    files, extras, visual = visual_scene(base, project, files, extras, stats)
    require(not extras, 'EDITOR_VISUAL_EXTRAS')
    files = live_scene(files,base,profile,catalog)
    # Una sola plantilla privada para el contexto gráfico del editor. Se
    # transfiere el campo de altura propio de cada documento en cada visita.
    # No compartir pintura de materiales con el lienzo nuevo.
    require(terrain.keys() <= {0x9fc30ac4}, 'EDITOR_LIVE_MATERIALS')
    private, extras, ground = private_ground(framework,files,{},terrain,document='custom')
    primary = ground
    from project_publish import _preload
    clean['reslist'] = _preload(clean['reslist'],ground['stem'])
    clean['binaryscene'] = clean['binaryscene'].replace(bytes.fromhex(TERRAIN),bytes.fromhex(ground['guid']))
    new = private_scene(clean,city,'new',index,payload,primary['guid'])
    assets = {obj['id']:obj['asset'] for obj in project._objects}
    initial = {assets[item['id']]+'/'+item['id']:item['guid'] for item in visual['meshes']}
    if visual['generator'] is not None:
        initial['generator/generator'] = uuid.uuid5(uuid.UUID(hex=city['root']),'EditorGenerator').hex
    decoded = frostmaps.Scene(private['binaryscene'], city)
    placed, markers = check_objects(decoded, project.doc['design'], stats['design'])
    existing = private_scene(private, city, 'custom', index, payload, ground['guid'])
    require(len(payload) == 8 and payload.keys().isdisjoint(index)
            and set(extras) <= {'templates', 'textures-s3'}, 'EDITOR_OVERWRITE')
    import hot_play, structures
    bundle = dict(extras,scenes=payload)
    model_instances.merge(bundle,models,imported)
    plays = hot_play.register(framework,profile,bundle)
    import native_build
    import live_objects
    rows = [dict(row,parts=live_objects.parts(profile,row['asset']))
            for row in structures.catalog(profile)] + models
    bar = native_build.compile_bar(framework, profile, bundle, rows, steam_index)
    return bundle, dict(plays=plays, models=models, buildings=rows, bar=bar,
        new=new, custom=existing, filter=removed,
        placed=placed, markers=markers, design=stats['design'], ground=ground, title=project.name,
        primary=primary, catalog=catalog, initial=initial, blank=project.blank, visual=visual, rules_skipped=stats['rules_skipped'])


def compile_editor(fw, path, scratch):
    from steam_assets import run

    steam_index = scratch / "SteamIndex.sqlite"
    run(fw, steam_index, "index", {})
    import story
    profile=api.read_json(fw/'Developer/AppEntry/MapProfile.json')
    if path is not None and path.suffix.lower()=='.frostproject':
        original=api.read_json(fw/'Developer/AppEntry/MapProfile.json')
        import model_instances, user_models
        model_instances.bind(original,user_models.load(fw,original)[0])
        current=Project.open(path,original)
        key=current.scene
        require(key==canvas.SOURCE or (current.blank and current.variant==story.variants(key,profile)[0]),
                'EDITOR_INCOMPATIBLE_SCENE')
    else:
        key=canvas.SOURCE
    # La costa vacía sirve de base privada al elegir una historia de nieve.
    bundle, report = compile_pair(fw, path if key==canvas.SOURCE else None, scratch, steam_index)
    report['customSource']=story.SCENES.index(key)
    if key!=canvas.SOURCE:
        report['title']=current.name
    story.append(fw, scratch, bundle, report)
    return bundle, report
