"""Componer la barra de construcción privada para UIScreen, sin sistemas de ciudad."""
from contextlib import closing
from functools import lru_cache
import hashlib
from pathlib import Path
import sqlite3
import sys

if __name__ == '__main__':
    import argparse
    import json
    import zipfile
    from bench import RELEASE, SHA
    parser = argparse.ArgumentParser(description='Verificar la barra con el SDK y F4, sin abrir el juego.')
    parser.add_argument('--b8', action='store_true')
    if parser.parse_args().b8:
        RELEASE = RELEASE.with_name('FrostFramework-0.6-macOS-b8.zip')
        SHA = 'ce0764ae5465231ff862fd205dbac692b7890fe9fc764eedeec5fc8c1d9457f8'
    if hashlib.sha256(RELEASE.read_bytes()).hexdigest() != SHA:
        raise RuntimeError('Perfil de FrostFramework distinto')
    sys.path.insert(0, str(RELEASE / 'FrostFramework/Developer/AppEntry'))

import frostmesh
from frost_ids import murmur2
from integration import require
import menu_templates as ui
from recipe_reader import parse, value
from recipe_roundtrip import serialize


ROOT = Path(__file__).resolve().parents[3]
NAME = 'FFMEConstruction'
ROUTE = 'Graphics/' + NAME
MEMBER = murmur2((ROUTE.lower() + '.binarytemplate').encode())
GUID = hashlib.sha256(ROUTE.encode()).hexdigest()[:32]
MAIN = ('4172fc94', '72a5c52788282a043b31acfd137742bc006664b12a6ccac78bd547a64d9f5417')
PANEL = ('c0aa5cfe', 'e8263a83adec67a4a3a37a8f58e1f84cf06b9e78e9da275b17ced0cc5fc0e895')
TIME = ('ca0d13b2', '022c025f6653f8262ffb39c99f99747da0e09c032653a55844020aee6606da53')
INSTRUMENTS = (
    ('8cd56bb9', '29d227005b368086f7cf12dd794c727754199f7d6c5b07fdcd26fa9d4bcea403'),
    ('fee9c48e', 'fc660b2fa549a2010ae9b8555a57c2da823481fdfa9da3ef1eedeb0cda5a3c63'),
    ('27f609fb', 'f29ed973089e52e6546df871880107b2d072c43b27be7857d0c58bc562c8df6c'),
    ('eed9f7d1', '68ca03fb1ea1caf6b53b142f1f2f753a52098ef34a21efe1afb4bb92c972329e'),
    ('0f90ae57', '998eb23f761f676a5052f40f8057649ae736053593376ec6ba374951fa0ec72b'),
)
PER_PAGE = 10
TOOLS = ('RAISE LOWER LEVEL SMOOTH PAN SMALLER BIGGER WEAKER STRONGER CENTER GENERATOR '
         'PREV NEXT MOVE REMOVE UNDO SAVE REOPEN TEST PROJECTS SPEED REFRESH DAWN AM NOON PM NIGHT '
         'PAUSE ONE TWO THREE PROJECT_PREV PROJECT_NEXT PROJECT_OPEN RADIUS_TRACK POWER_TRACK').split()
LABELS = ('TITLE STATUS RADIUS POWER OBJECT CLOCK PHASE TEMPERATURE_SIGN TEMPERATURE_TENS TEMPERATURE MESSAGE PROJECT '
          'PROJECT_SCENE PROJECT_INFO PROJECT_WHEN PROJECT_INDEX').split()

# F4 BuildingComponentTemplate.Icon tile y FrostpunkEconomyConfig.goods.
# Se referencian los atlas del motor, sin copiar ni decodificar sus texturas.
BUILDINGS = {
    '41215161': (0, 6), '423053c3': (6, 3), '5b1cd890': (4, 4), '740303b2': (0, 0),
    '7853f4fd': (4, 3), '81037a91': (5, 2), '8c59d3f0': (5, 3), '8e69b712': (4, 6),
    'c17907e8': (0, 2), 'd23f4f20': (5, 4), 'e5668414': (7, 2), 'f3afc41c': (5, 5),
    'f8e7d530': (0, 4), '86688d49': (4, 0), '2e1c4cca': (2, 2), '9f371d81': (8, 6),
    '2788cec9': (5, 5), '737302b4': (4, 4), '80468b3a': (7, 0), '902bae33': (5, 4),
    '93d96ac5': (7, 3), 'a2cb6946': (0, 3), 'a4f74c5d': (1, 6), 'acbf1937': (5, 4),
    'ad8484c3': (4, 0), 'c03d1715': (0, 3), 'c0573005': (7, 3), 'cc9ec559': (3, 1),
    'f6525b65': (5, 3), 'generator': (4, 2),
    **dict.fromkeys(('1e65a05d', '3e36040a', '57055b38', '5dc47eb4', 'dcf9dbf4', 'fcc10d50'), (11, 5)),
}
GOODS = {'coal': (2, 1), 'steel': (0, 0), 'wood': (1, 1), 'core': (1, 0)}


def icon(profile, row):
    key = row['key']
    if key in BUILDINGS:
        return r'UI\Tiles\buldings_dds.dds', 16, 8, *BUILDINGS[key]
    source = profile['assets'].get(key)
    if source and source[2] in GOODS:
        return r'UI\Elements\Resources_Icos.dds', 4, 4, *GOODS[source[2]]
    # Los objetos sin ficha usan una miniatura de su malla en native_icons.
    return None


@lru_cache(maxsize=2)
def sources(templates=(MAIN, PANEL, TIME)):
    sys.path.append(str(ROOT / 'Development/Source/Archive'))
    try:
        from frostarchive_offline import Archive
    finally:
        sys.path.pop()
    directory = ROOT / 'FrostLibrary/Corpus/F1'
    archive = Archive(directory)
    url = (directory / 'FrostKnowledge.sqlite').as_uri() + '?mode=ro&immutable=1'
    result = []
    with closing(sqlite3.connect(url, uri=True)) as db:
        db.row_factory = sqlite3.Row
        require(not db.execute("SELECT 1 FROM resource WHERE pack='templates' AND id=?",
                               (f'{MEMBER:08x}',)).fetchone(), 'EDITOR_BAR_CONFLICT')
        for key, digest in templates:
            row = db.execute("SELECT * FROM resource WHERE pack='templates' AND id=?", (key,)).fetchone()
            raw = archive.read(row)
            require(hashlib.sha256(raw).hexdigest() == digest, 'EDITOR_BAR_SOURCE')
            model = parse(raw)
            require(serialize(model) == raw, 'EDITOR_BAR_RECIPE')
            result.append(model)
    return tuple(result)


def paging(rows):
    groups = {}
    seen = set()
    for i, row in enumerate(rows):
        require(row['key'] not in seen and row['name'] and row['name'].isprintable()
                and len(row['name']) <= 64, 'EDITOR_BAR_ITEM')
        seen.add(row['key'])
        groups.setdefault(row['category'], []).append(i)
    require(1 <= len(groups) <= 8, 'EDITOR_BAR_TABS')
    tabs, pages = [], []
    for ids in groups.values():
        tabs.append(len(pages))
        pages.extend(ids[i:i+PER_PAGE] for i in range(0, len(ids), PER_PAGE))
    require(len(pages) <= 32, 'EDITOR_BAR_PAGES')
    return list(groups), dict(path=ROUTE, root='FFME_BUILD', tabs=tabs, pages=pages,
                              tools=TOOLS.copy(), labels=LABELS.copy())


def instruments(b, root, panel, clock):
    from native_instruments import instruments as compose_hud
    compose_hud(b,root,clock,sources(INSTRUMENTS))


def compose(profile, rows, icons=None):
    if icons is None:
        import native_icons
        icons = native_icons.prepare(profile, {}, rows)
    main, panel, clock = sources()
    categories, plan = paging(rows)
    b = ui.Builder(main, panel, clock)
    tree = b.target
    tree.update(guid_raw=GUID, recipes=[], presets=[])
    # Mantener del MainScreen solo las propiedades de UIScreen, entre ellas
    # Dock, Aspect scaling y los anclajes del lienzo virtual de 1280 × 720.
    root = {'offset': None}
    hud = [main['screen'], *main['recipes']]
    parts = [panel['screen'], *panel['recipes']]
    require(hud[97]['name'] == 'CONSTRUCTION_BUTTON' and parts[79]['name'] == 'BUILDING_BUTTON'
            and parts[112]['name'] == 'TAB_BUTTON', 'EDITOR_BAR_CONTROLS')

    def clone(i, owner, name=None):
        return b.clone(panel, parts[i], owner, name)

    def control(button, x, y, scale=1):
        b.set(button, Position=(x, y, 0, 8), Scale=(scale, scale), Hidden=False, Disabled=0,
              Tooltip=None, Transparent=False, **{'Bi-state': True, 'Focusable with mouse': True})

    import native_dock
    native_dock.dock(b, root, main, clock, plan, categories)
    bar = native_dock.construction(b, root, panel)

    for i, label in enumerate(categories):
        tab = clone(112, bar, f'FFME_TAB_{i}')
        control(tab, 632 + (i-(len(categories)-1)/2)*112, 16)
        for child in (117, 118, 119, 120):
            clone(child, tab)
        text = clone(121, tab)
        b.set(text, Text=label, Localized=False, **{'Font size': 10 if len(label)>12 else 12})

    for index, ids in enumerate(plan['pages']):
        for j, idx in enumerate(ids):
            row = rows[idx]
            # El grupo intermedio oculto dejaba sin área seleccionable a todas
            # sus fichas. Cada botón tiene identidad única y visibilidad propia.
            btn = clone(79, bar, f'FFME_PICK_{index}_{j}')
            control(btn, 632 + (j-(len(ids)-1)/2)*114, 94)
            if index:
                b.runtime_visibility(btn)
            for child in (82, 83, 84, 85):
                clone(child, btn)
            tile = clone(86, btn)
            texture, cols, lines, x, y = icons[row['key']]
            b.set(tile, Texture=texture, **{'Tile count X': cols, 'Tile count Y': lines,
                                            'Tile index X': x, 'Tile index Y': y})
            text = clone(87, btn)
            b.set(text, Text=row['name'], Localized=False, Position=(1, 90), Size=(108, 30, 0, 0),
                  **{'Wrap text': True, 'Anchor bottom': False, 'Font size': 10 if len(row['name'])>16 else 11})

    for i, key, x in ((135, 'FFME_PREV', 28), (141, 'FFME_NEXT', 1236)):
        arrow = clone(i, bar, key)
        control(arrow, x, 96, .8)
        for child in range(i+1, i+4):
            clone(child, arrow)
    cancel = clone(122, bar, 'FFME_CANCEL')
    control(cancel, 1222, 17)
    for i in (123, 124):
        graphic = clone(i, cancel)
        b.set(graphic, Scale=(1, 1))

    instruments(b, root, panel, clock)
    raw = serialize(tree)
    verify(raw, rows, plan)
    return raw, plan


def verify(raw, rows, plan):
    tree = parse(raw)
    require(serialize(tree) == raw and tree['guid_raw'] == GUID, 'EDITOR_BAR_ROUNDTRIP')
    top = [n for n in tree['recipes'] if n['parent_offset'] is None]
    names = {n['name']: n for n in top}
    tools = {'FFME_T_'+k for k in plan['tools']}
    labels = {'FFME_L_'+k for k in plan['labels']}
    frames = {'FFME_B_SIDE', 'FFME_B_CLOCK', 'FFME_B_MESSAGE', 'FFME_B_PROJECTS'}
    require(len(names) == len(top) and names.keys() == tools | labels | frames | {'FFME_DOCK', 'FFME_BUILD'}
            and all(value(n, 'Hidden') == (k == 'FFME_BUILD') for k, n in names.items()), 'EDITOR_BAR_INITIAL')
    areas = []
    for key in tools | labels:
        node = names[key]
        cls = 'UIButtonRecipe' if key in tools else 'UITextRecipe'
        require(node['class_name'] == cls and not value(node, 'Disabled') and value(node, 'Anchor by') == 0,
                'EDITOR_BAR_CONTROL_CLASS')
        x, y = value(node, 'Position')[:2]
        w, h = value(node, 'Size')[:2]
        sx,sy=value(node,'Scale')[:2]
        w,h=w*abs(sx),h*abs(sy)
        l, r, t, d = x-w/2, x+w/2, y-h/2, y+h/2
        project = key.startswith('FFME_T_PROJECT_') or key.startswith('FFME_L_PROJECT')
        inside = (1019 <= l < r <= 1275 and 92 <= t < d <= 392) if project else (
            5 <= l < r <= 261 and 92 <= t < d <= 542 or 187 <= l < r <= 1093 and d <= 94 or
            352 <= l < r <= 928 and 504 <= t < d <= 544)
        require(w > 0 and h > 0 and 0 <= t < d < 545 and inside, 'EDITOR_BAR_BOUNDS '+key+' '+str((l,r,t,d)))
        require(all(r <= left or l >= right or d <= up or t >= down
                    for left, right, up, down in areas), 'EDITOR_BAR_OVERLAP '+key+' '+str((l,r,t,d)))
        areas.append((l, r, t, d))
    controls = {}
    for n in tree['recipes']:
        require(n['class_name'] in {'UIElementRecipe', 'UIButtonRecipe', 'UITextRecipe', 'UIPictureRecipe'}
                and not value(n, 'Prefab') and not value(n, 'Class name')
                and not value(n, 'Tooltip'), 'EDITOR_BAR_DEPENDENCY')
        if n['class_name'] == 'UIButtonRecipe':
            require(value(n, 'Bi-state') and not value(n, 'Disabled') and value(n, 'Focusable with mouse')
                    and not value(n, 'Transparent'),
                    'EDITOR_BAR_BUTTON')
            controls[n['path']] = n
    expected = {'FFME_BUILD/FFME_CANCEL', 'FFME_BUILD/FFME_PREV', 'FFME_BUILD/FFME_NEXT'}
    expected.update('FFME_DOCK/FFME_'+key for key in plan['dock'])
    expected.update(tools)
    expected.update('FFME_BUILD/FFME_TAB_' + str(i) for i in range(len(plan['tabs'])))
    paths = {n['path']: n for n in tree['recipes']}
    for key, times in (('FFME_DOCK', (.50, .50)), ('FFME_BUILD', (.60, .25))):
        node = names[key]
        steps = {p['name']:p for p in tree['presets'] if p['owner_offset']==node['offset']}
        for event, total in zip(('OnShow','OnHide'), times):
            sequence = node['events'][event]['body']['presets']
            require(abs(sum(p['Time']['value'] for p in sequence)-total)<.001 and
                    all(p['Preset name']['value'] in steps for p in sequence), 'EDITOR_DOCK_TIME')
            first, last = (steps[p['Preset name']['value']] for p in (sequence[0], sequence[-1]))
            delta = value(first,'Position')[1]-value(last,'Position')[1]
            require(delta == (100 if key=='FFME_DOCK' else 92)*(1 if event=='OnShow' else -1),
                    'EDITOR_DOCK_SLIDE')
    require(len(names['FFME_BUILD']['sounds'])==2 and
            all(controls['FFME_DOCK/FFME_'+key]['sounds'] for key in plan['dock']), 'EDITOR_DOCK_EVENTS')
    import native_instruments
    native_instruments.verify(paths,sources(INSTRUMENTS),sources()[2])
    for key in ('FFME_B_SIDE', 'FFME_B_PROJECTS', 'FFME_B_CLOCK', 'FFME_L_CLOCK', 'FFME_T_PAUSE'):
        require(set(paths[key]['events']) == {'OnShow', 'OnHide'}, 'EDITOR_HUD_EVENTS')
    for key in ('RADIUS_TRACK', 'POWER_TRACK'):
        path = 'FFME_T_'+key
        require(value(paths[path], 'Size')[:2] == [148, 24] and
                paths[path+'/DRAG_ELEMENT']['class_name'] == 'UIElementRecipe', 'EDITOR_HUD_TRACK')
    for key in ('SMALLER', 'WEAKER', 'BIGGER', 'STRONGER'):
        base = 'FFME_T_'+key+'/'
        require(value(paths[base+'SIGN'], 'Text') == ('+' if key in ('BIGGER','STRONGER') else '-')
                and value(paths[base+'stroke'], 'Texture').endswith('SelectionPanelAtlas.dds'),
                'EDITOR_HUD_STEPPER')
    for key in ['FFME_B_CLOCK/Background_'+name for name in ('NIGHT', 'DAY')] + [
            f'FFME_B_PROJECTS/MAP_{i}' for i in range(6)]:
        require(paths[key]['class_name'] == 'UIElementRecipe' and
                value(paths[key], 'Hidden') != key.endswith('_DAY'), 'EDITOR_HUD_BACKDROP')
    for i, page in enumerate(plan['pages']):
        for slot, item in enumerate(page):
            button = f'FFME_BUILD/FFME_PICK_{i}_{slot}'
            require(value(paths[button], 'Hidden') == bool(i), 'EDITOR_BAR_VISIBILITY')
            expected.add(button)
            require(value(paths[button+'/TEXT'], 'Text') == rows[item]['name']
                    and value(paths[button+'/PICTURE'], 'Texture'), 'EDITOR_BAR_BINDING')
    require(controls.keys() == expected, 'EDITOR_BAR_LINKS')
    # Coordenadas exactas del documento ya serializado. Liquid proyecta las
    # esquinas cuando omite un candidato durante un cambio de página.
    def bounds(node):
        x, y = value(node, 'Position')[:2]
        w, h = value(node, 'Size')[:2]
        sx, sy = value(node,'Scale')[:2]
        w, h = w*sx, h*sy
        if not value(node,'Anchor by'):
            x, y = x-w/2, y-h/2
        return [round(f,4) for f in (x,y,w,h)]
    plan['frames'] = {key:bounds(names[key]) for key in sorted(frames)}
    clock_keys=('PAUSE','ONE','TWO','THREE','DAWN','AM','NOON','PM','NIGHT')
    plan['clockTools']={key:bounds(names['FFME_T_'+key]) for key in clock_keys}
    require(all(value(names['FFME_T_'+key],'Anchor top') for key in clock_keys)
            and value(names['FFME_B_CLOCK'],'Anchor top'),'EDITOR_CLOCK_ANCHOR')
    plan['buttons'] = {node['name']:bounds(node) for key,node in controls.items()
                       if key.startswith('FFME_BUILD/')}
    for i, ids in enumerate(plan['pages']):
        edge = 0
        for j in range(len(ids)):
            x,y,w,h=plan['buttons'][f'FFME_PICK_{i}_{j}']
            require(edge<=x and x+w<=1264 and y>=30 and y+h<=168, 'EDITOR_TILE_BOUNDS')
            edge=x+w


def compile_bar(profile, bundle, rows):
    """Añadir al último catálogo privado, preservando los registros previos."""
    parts = bundle['templates']
    require(MEMBER not in parts and GUID not in profile['dependencies'], 'EDITOR_BAR_CONFLICT')
    import native_icons
    raw, plan = compose(profile, rows, native_icons.prepare(profile, bundle, rows))
    # F2 EntityTemplateDirectory::FindStub busca con strcasecmp. El SDK ordena
    # bytes, de modo que el nombre debe ir en minúsculas como ff_role_*.
    table = frostmesh.catalog(parts[frostmesh.CATALOG], [(GUID, NAME.lower())], {GUID: 10})
    parts.update({frostmesh.CATALOG: table, MEMBER: raw})
    return plan


if __name__ == '__main__':
    import structures
    import gameplay_resources as gp
    import struct
    sys.path.extend([str(ROOT/'Development/Source/Archive'), str(ROOT/'FrostLibrary/Tools/FrostDecompiler/F4')])
    import construction
    import frost
    with zipfile.ZipFile(RELEASE) as sdk:
        profile = json.loads(sdk.read('FrostFramework/Developer/AppEntry/MapProfile.json'))
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        info = frost.load(db.execute("SELECT * FROM resource WHERE pack='templates' AND id='fdf27723'").fetchone())
    entries = [(hashlib.sha256(str(i).encode()).hexdigest()[:32], f'ff_role_{i:04d}') for i in range(512)]
    base = frostmesh.catalog(info, entries)
    templates, _ = construction.read_templates()
    for guid, spec in profile['roles']['specs'].items():
        if guid in templates:
            asset = '86688d49' if guid in (profile['roles']['house'], profile['roles']['autumnHouse']) else spec['donor']
            tile = templates[guid]['components']['building']['icon']
            require(BUILDINGS[asset] == (tile['x'], tile['y']), 'EDITOR_BAR_TILE')
    for count in (0, frostmesh.MAX_MODELS):
        rows = structures.catalog(profile)
        rows.extend(dict(rows[i], name=f'Modelo de prueba {i}', key=f'custom{i}', category='Mis modelos')
                    for i in range(count))
        parts = {frostmesh.CATALOG: base}
        plan = compile_bar(profile, {'templates': parts}, rows)
        table, raw = parts[frostmesh.CATALOG], parts[MEMBER]
        start = table.index(b'Graphics\0', 250000) + 9
        size = struct.unpack_from('<I', table, start)[0]
        end = start + 4 + 16 * size
        require(size == 513 and table[end-16:end] == bytes.fromhex(GUID), 'EDITOR_BAR_DIRECTORY')
        require(sorted(sum(plan['pages'], [])) == list(range(len(rows))), 'EDITOR_BAR_PAGING')
        require(frost.ui.serialize(frost.ui.parse(raw)) == raw, 'EDITOR_BAR_F4')
        data, _ = gp.pack(parts)
        print(len(rows), 'fichas,', len(plan['tabs']), 'pestañas,',
              len(plan['pages']), 'páginas,', len(data), 'bytes en el paquete de prueba')
