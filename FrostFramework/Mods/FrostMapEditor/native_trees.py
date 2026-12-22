"""Libro y árbol del editor. Liquid resuelve las claves de texto y los atlas.

No se instancia TechnologyPanel ni SociotechPanel. Sus controladores requieren
una ciudad. Se montan sus recetas de presentación con los lectores de AppEntry
y se usan los GUID de configuración para seleccionar e inspeccionar cada nodo.
"""
from contextlib import closing
from functools import lru_cache
import hashlib
import math
import re
from pathlib import Path
import sqlite3
import sys

from integration import require
from recipe_reader import parse, value
from recipe_roundtrip import serialize
import tree_scenarios
import tree_society
import tree_tables

ROOT = Path(__file__).resolve().parents[3]
SCENES = {
    '0d8ed6c5': 'BUILDERS', '13c36b98': 'DEFAULT', '06a7bdeb': 'TechHaven',
    '814a3248': 'REFUGEES', 'f3b88360': 'WINTERHOME', '5c086a66': 'Reconquest',
}
MEMBERS = (
    ('templates', 'e0396796', '18ea4fa867ec221574731f15abb6478ac9177ff9cf3ac67c4ed7603a5f11e523', parse, serialize),
    ('templates', 'e92f3284', '861be6c45f92112a949607cdfb6542ac2c8ffac6a60acfa8991291568679364b', parse, serialize),
    ('common', '7e91730e', 'd520933e09f4b7b75dcb34f0ddfc2917c9e669ea46d70caa94aef14999bbb66e',
     tree_tables.parse_tech, tree_tables.encode_tech),
    ('common', 'aee5c154', '4b6b710b2ead9765be00bf20133fbaf734b5af8eb278d952c139d87b30a6872f',
     tree_society.parse, tree_society.serialize),
    ('common', 'e4b887d4', 'e1dacd463e9523133ccccb26f2898b39403975039076afcaa7839c8f241ca511',
     tree_scenarios.parse, tree_scenarios.serialize),
    ('localizations', '93d6426a', '208a7a103b8226fb38df6a3bb865d6375ff3aae2927bba3b0210339900b66b7b',
     tree_tables.parse_lang, tree_tables.encode_lang),
)
# EconomyConfig e367b2e4, goods[].icon. El indicador está en la propia ficha.
RESOURCES = {'Wood': (1, 1), 'Steel': (0, 0), '70d293b013abfa917740e9288fac3f55': (2, 2),
             '8a6c636316bf2186d44671d9f1ae484c': (3, 2)}
ICE, WHITE, GOLD = 'b7dbeeff', 'faf9f5ff', 'ffda92ff'


@lru_cache(maxsize=1)
def sources():
    sys.path.append(str(ROOT / 'Development/Source/Archive'))
    try:
        from frostarchive_offline import Archive
    finally:
        sys.path.pop()
    directory = ROOT / 'FrostLibrary/Corpus/F1'
    archive = Archive(directory)
    uri = (directory / 'FrostKnowledge.sqlite').as_uri() + '?mode=ro&immutable=1'
    result = []
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.row_factory = sqlite3.Row
        for pack, key, digest, decode, encode in MEMBERS:
            row = db.execute('SELECT * FROM resource WHERE pack=? AND id=?', (pack, key)).fetchone()
            raw = archive.read(row)
            require(hashlib.sha256(raw).hexdigest() == digest, 'EDITOR_TREE_SOURCE')
            model = decode(raw)
            require(encode(model) == raw, 'EDITOR_TREE_PROFILE')
            result.append(model)
    result[-1] = {key.decode(errors='surrogateescape'): text for _, key, text in result[-1]}
    return tuple(result)


def laws_in_book(row, category, scenario, locked):
    """Catálogo de historia. Requisitos de políticas y misiones quedan para la ciudad."""
    if not row['enabled'] or row['id'] in locked or ' - Endless]' in row['name']:
        return False
    if (category in ('Labour', 'ADMINISTRATION')) != (scenario['name'] == 'BUILDERS'):
        return False
    return all((r['scenario'] == scenario['id']) != r['negate']
               for r in row['show_requirements'] if r['kind'] == 'FrostpunkScenarioRequirement')


def catalog():
    _, _, tech, society, scenarios, _ = sources()
    scenarios_by_name = {r['name']: r for r in scenarios['scenarios'] if r['enabled']}
    require(scenarios_by_name.keys() == set(SCENES.values()), 'EDITOR_TREE_SCENARIOS')
    setups = tree_society.index(scenarios['technologies'])
    books = tree_society.index(scenarios['laws'])
    sets = tree_society.index(tech['scenarios'])
    by_id = tree_society.index(tech['entries'] + society['laws'])
    keys = list(by_id)
    indexes = {key: i for i, key in enumerate(keys)}
    # Una página se comparte entre escenarios solo si coinciden sus GUID.
    pages, headers, profiles = [], [], {}
    for scene, scenario_name in SCENES.items():
        scenario = scenarios_by_name[scenario_name]
        setup = setups[scenario['technologies'][0]]
        allowed = set(sets[setup['tech_set']]['ids']) | set(setup['starting'])
        book = books[scenario['laws'][0]] if scenario['laws'] else dict(locked=[], starting=[])
        initial = [indexes[key] for key in setup['starting'] + book['starting']]
        profile = profiles[scene] = dict(start=initial)
        for mode, categories in (('tech', tech['tabs']), ('laws', reversed(society['categories']))):
            labels, page_ids = [], []
            for cat in categories:
                if mode == 'tech':
                    rows = [r for r in tech['entries'] if r['state'] and r['id'] in allowed
                            and (r['tab'] == cat['id'] or r['tag'] == 'GOAL_ENTRY')]
                    if all(r['tag'] == 'GOAL_ENTRY' for r in rows):
                        continue
                    rows.sort(key=lambda r: (r['cell'][1], r['cell'][0]))
                else:
                    rows = [r for r in society['laws'] if r['category'] == cat['id']
                            and laws_in_book(r, cat['name'], scenario, book['locked'])]
                    if not rows:
                        continue
                page = [indexes[r['id']] for r in rows]
                if page not in pages:
                    pages.append(page)
                page_ids.append(pages.index(page))
                labels.append(cat.get('label') or cat.get('display'))
            require(len(page_ids) == (4 if mode == 'tech' else 2), 'EDITOR_TREE_TABS')
            if labels not in headers:
                headers.append(labels)
            profile[mode] = [headers.index(labels), *page_ids]
        require(set(initial) <= {n for m in ('laws', 'tech') for p in profile[m][1:]
                                 for n in pages[p]}, 'EDITOR_TREE_START')
    refs = [[indexes[k] for k in links(r)] for r in by_id.values()]
    require(all(len(refs[n]) <= 2 and set(refs[n]) <= set(page) for page in pages for n in page),
            'EDITOR_TREE_LINK')
    return dict(scenes=profiles, pages=pages, keys=keys, refs=refs), headers, list(by_id.values())


def links(row):
    if 'cell' in row:
        return [r['id'] for r in row['needs'] if r['kind'] == 'FrostpunkTechnologyRequirement']
    return [r['law'] for r in tree_society.walk(row['requirements']) if r['kind'] == 'FrostpunkSociotechRequirement']


def layout(rows):
    # La cuadrícula del panel tecnológico usa pasos de dos. Las leyes o las
    # variantes que comparten posición necesitan zonas de clic independientes.
    tech = 'cell' in rows[0]
    cols, lines = (11, 6) if tech else (8, 7)
    w, h = 924 / cols, 546 / lines
    grid = {r['id']: (r['cell'] if tech else [r['grid']['x'], r['grid']['y']]) for r in rows}
    left, top = (0, 0) if tech else [min(v) for v in zip(*grid.values())]
    right, bottom = (20, 10) if tech else [max(v) for v in zip(*grid.values())]
    free = {(x, y) for x in range(cols) for y in range(lines)}
    centers = {}
    for key, (x, y) in grid.items():
        u, v = (x-left)*(cols-1)/(right-left), (y-top)*(lines-1)/(bottom-top)
        cell = min(free, key=lambda a: ((a[0]-u)**2+1.6*(a[1]-v)**2, a))
        free.remove(cell)
        centers[key] = (16+w*(cell[0]+.5), 122+h*(cell[1]+.5))
    return centers, w-3, h-3


def compose(b, root, main, panel, clock):
    technology, law, _, society, _, es = sources()
    plan, headers, entries = catalog()
    tech = [technology['screen'], *technology['recipes']]
    social = [law['screen'], *law['recipes']]
    parts = [panel['screen'], *panel['recipes']]
    require(tech[162]['name'] == social[96]['name'] == 'TECH_ENTRY'
            and tech[62]['name'] == 'TAB_BUTTON' and social[102]['name'] == 'ORNAMENT',
            'EDITOR_TREE_RECIPES')
    # Conservar los estados de botones y anillos de los paneles. No cargar sus
    # UITemplateView, controladores de campaña ni la cola de investigación.
    for model, nodes, ids in ((technology, tech, (62, 66, 71, 162, 163, 164)),
                              (law, social, (19, 96, 106))):
        for i in ids:
            src = nodes[i]
            b.presets[id(model), src['offset']] = [p for p in model['presets']
                                                  if p['owner_offset'] == src['offset']]

    def piece(owner, src, name, x, y, w, h, z=2, **fields):
        origin = technology if src is tech else law if src is social else panel
        key, index = name
        node = b.clone(origin, src[index], owner, key)
        button = node['class_name'] == 'UIButtonRecipe'
        b.set(node, Position=(x, y, 0, z), Anchor=(0, 0), Scale=(1, 1), Size=(w, h),
              Hidden=False, Disabled=0, Transparent=not button and node['class_name']=='UIElementRecipe',
              Tooltip=None, **{'Anchor by': 0, 'Displayed shortcut': 0, 'Focusable with mouse': button,
              'Bi-state': True, 'Clip children': False, 'Anchor bottom': False, 'Anchor right': False})
        b.set(node, **fields)
        if node['class_name'] == 'UIElementRecipe':
            b.set(node, **{'Anchor by': 1})
        # Los paneles de juego intercalan cinemáticas de una jerarquía que en
        # edición no existe. Mantener solo las transiciones de estado locales.
        node['events'] = {}
        node['animations'] = []
        return node

    def layer(parent, name, z):
        owner = piece(parent, parts, (name, 1), 0, 0, 1280, 720, z)
        b.runtime_visibility(owner)
        return owner

    def box(owner, name, x, y, w, h, color, z=1, angle=0):
        return piece(owner, parts, (name, 20), x, y, w, h, z, Texture=r'UI\White_Box_01.dds',
                     Color=color+'0000803f', Rotation=(0, 0, angle), **{'Tile count X': 1, 'Tile count Y': 1,
                     'Tile index X': 0, 'Tile index Y': 0})

    def text(owner, name, title, x, y, w, h, size=12, color=WHITE, src=tech, index=208):
        local = title.startswith('@')
        require(not local or es.get(title[1:]), 'EDITOR_TREE_TEXT '+title)
        return piece(owner, src, (name, index), x, y, w, h, 11, Text=title.removeprefix('@'),
                     Localized=local, Color=color+'0000803f', **{'Font size': size, 'Wrap text': True,
                     'Upper case': False, 'Adjust width': False, 'Adjust height': False,
                     'Character spacing': 0.8, 'Line spacing': 1.0, 'Outline width': 0.0,
                     'Vertical alignment': 2, 'Horizontal alignment': 2, 'Shadow color': '000000ee0000803f'})

    def caption(row):
        return row['texts'][0] if 'cell' in row else row['display']

    # El fundido de TREE_PANEL usa sus modos SHOW_ANIM0 y SHOW_ANIM3.
    pane = piece(root, social, ('FFME_TREES', 19), 0, 0, 1280, 720, 80)
    pane['events'] = {'OnShow': social[19]['events']['OnShow']}
    b.runtime_visibility(pane)
    piece(pane, tech, ('BLUR', 3), 640, 360, 1700, 1200, 1)
    box(pane, 'SHADE', 640, 360, 1700, 1400, '081320ed', 2)
    start = layer(pane, 'START', 9)
    text(start, 'INITIAL', 'Disponible desde el inicio', 1105, 632, 274, 30, 14, GOLD)
    box(pane, 'INFO_BG', 1105, 392, 302, 542, '00050beb', 4)
    for i, y in enumerate((119, 667)):
        box(pane, 'RULE_'+str(i), 640, y, 1246, 1, 'c7e9f9af', 5)
    piece(pane, tech, ('BANNER', 36), 640, 34, 458, 93, 3, Scale=(1, -1))
    for i in (0, 1):
        piece(pane, tech, ('FLOWER_'+str(i), 39+i), 477+i*326, 35, 83, 64, 4, Scale=(-1 if not i else 1, 1))
    close = piece(pane, tech, ('CLOSE', 47), 1180, 44, 148, 36, 12)
    for i in (48, 50, 53):
        piece(close, tech, ('BORDER_'+str(i), i), 74, 18, 147, 36)
    piece(close, tech, ('X', 49), 23, 18, 32, 32, 4)
    text(close, 'CLOSE_TXT', '@UI/Buttons/Close', 87, 18, 88, 30, 14)
    text(pane, 'HINT', 'Selecciona un nodo para ver sus detalles. Usa la rueda para cambiar de rama.',
         466, 690, 888, 25, 13, ICE)

    for i, tabs in enumerate(headers):
        group = layer(pane, f'H{i}', 5)
        is_tech = len(tabs) == 4
        if not is_tech:
            piece(group, social, ('BOOK_BG', 7), 476, 392, 924, 545, 1, Color='ffffff770000803f')
            piece(group, social, ('CREST', 307), 1104, 88, 270, 34)
        else:
            for j in range(1, 6):
                piece(group, tech, (f'LEVEL_{j}', 98), 478, 122+91*j, 911, 40, 2)
        title = '@UI/OtherPanels/TechnologyHUD/Title' if is_tech else '@UI/OtherPanels/Sociotech/Title'
        text(group, 'HEADER', title, 640, 34, 294, 42, 23, GOLD, tech, 37)
        for j, label in enumerate(tabs):
            tab = piece(group, tech, (f'T{j}', 62), 478+220*(j-(len(tabs)-1)/2), 89, 217, 38, 6)
            for k in (66, 71):
                piece(tab, tech, ('EDGE_'+str(k), k), 108.5, 19, 218, 41)
            text(tab, 'NAME', label, 108.5, 19, 197, 33, 13, WHITE, tech, 70)

    for i, indexes in enumerate(plan['pages']):
        group = layer(pane, f'P{i}', 6)
        rows = [entries[n] for n in indexes]
        centers, width, height = layout(rows)
        is_tech = 'cell' in rows[0]
        for j, row in enumerate(rows):
            x, y = centers[row['id']]
            for k, key in enumerate(links(row)):
                if key not in centers:
                    continue
                u, v = centers[key]
                if is_tech and not entries[plan['keys'].index(key)]['cell'][0]:
                    continue
                distance = math.hypot(u-x, v-y)
                angle = math.degrees(math.atan2(v-y, u-x))
                box(group, f'LINK{j}_{k}', (x+u)/2, (y+v)/2-14, distance-28, 1.4, 'b5dce48f', 1, angle)
            node = piece(group, tech if is_tech else social, (f'N{j}', 162 if is_tech else 96),
                         x, y, width, height, 5)
            cx, cy = width/2, height/2-14
            if is_tech:
                if row['tag'] == 'GOAL_ENTRY':
                    piece(node, tech, ('TIER', 113), cx, cy, 52, 52, 3)
                    text(node, 'NUMBER', 'I II III IV V'.split()[row['cell'][1]//2-1], cx, cy, 29, 24, 16, GOLD)
                else:
                    piece(node, tech, ('GEAR', 171), cx, cy, 66, 66)
                    piece(node, tech, ('FRAME', 174), cx, cy, 66, 66, 3, Color='d6e8efff0000803f')
                    piece(node, tech, ('ICON', 172), cx, cy, 27, 27, 4,
                          **{'Tile index X':row['icon'][0], 'Tile index Y':row['icon'][1]})
            else:
                piece(node, social, ('FILL', 105), cx, cy, 49, 49)
                piece(node, social, ('ORNAMENT', 102), cx, cy, 57, 57, 3, Color='fff0ceeb0000803f',
                      **{'Tile index X':row['ornament']['x'], 'Tile index Y':row['ornament']['y']})
                piece(node, social, ('RING', 106), cx, cy, 51, 51, 4)
            piece(node, tech, ('FOCUS', 163), cx, cy, 58, 58, 6)
            piece(node, tech, ('HOVER', 164), cx, cy, 56, 56, 7)
            title = caption(row)
            text(node, 'NAME', title, cx, height-16, width, 32,
                 10 if len(es[title[1:]]) < 35 else 9, WHITE, tech if is_tech else social, 198 if is_tech else 161)

    by_id = tree_society.index(entries)
    for n in sorted(set().union(*plan['pages'])):
        row = entries[n]
        info = layer(pane, f'D{n}', 8)
        tech_row = 'cell' in row
        text(info, 'NAME', caption(row), 1105, 175, 272, 66, 18, GOLD,
             tech if tech_row else social, 208 if tech_row else 180)
        description = row['texts'][1] if tech_row else row['description']
        localized = es[description[1:]]
        # El controlador de la ciudad sustituye estos parámetros. En edición
        # conservar la descripción común, sin presentar cifras simuladas.
        if '{Count}' in localized:
            description = localized.split(' (')[0].strip() + '.'
        elif '|#if ' in localized:
            description = re.sub(r'\|#if [^|]+\|.*?\|#else\|(.+?)\|#endif\|', r'\1 ', localized)
        text(info, 'DESCRIPTION', description, 1105, 287, 274, 150, 13 if len(localized)>175 else 14,
             WHITE, tech if tech_row else social, 215 if tech_row else 182)
        if tech_row:
            require(row['mode'] == 2, 'EDITOR_TREE_TIME')
            text(info, 'TIME', f"{row['hours']:g} h", 1005, 391, 72, 30, 15, ICE)
            for j, (resource, amount) in enumerate(row['cost']):
                x, y = RESOURCES[resource]
                piece(info, tech, (f'GOOD_{j}', 213), 1061+97*j, 391, 30, 30, 4,
                      **{'Tile index X':x, 'Tile index Y':y, 'Tile count X':4, 'Tile count Y':4})
                text(info, f'COST_{j}', str(amount), 1102+97*j, 391, 45, 28, 16)
            short = row['texts'][2]
            if short and es.get(short[1:]) and not re.search(r'[|{}]', es[short[1:]]):
                text(info, 'EXTRA', short, 1105, 457, 274, 82, 12, ICE)
        else:
            time = row['base_time']
            unit = ('s', 'd', 'h')[time['unit']]
            text(info, 'TIME', f"Espera base   {time['value']:g} {unit}", 1105, 379, 265, 26, 13, ICE)
            for j, effects in enumerate((row['positive'], row['negative'])):
                item = next((k for k in effects if k and es.get(k[1:]) and '|' not in es[k[1:]]), None)
                if item:
                    text(info, f'EFFECT{j}', item, 1105, 421+j*55, 274, 53, 12, 'b6e4ccff' if not j else 'f8bf96ff')
        refs = links(row)
        if refs:
            text(info, 'LINK_LABEL', 'NODOS RELACIONADOS', 1105, 523, 264, 21, 11, ICE)
            for j, key in enumerate(refs):
                ref = piece(info, tech, (f'R{j}', 62), 1105, 551+35*j, 274, 33, 12)
                for k in (66, 71):
                    piece(ref, tech, ('EDGE_'+str(k), k), 137, 16.5, 274, 33)
                text(ref, 'NAME', caption(by_id[key]), 137, 16.5, 264, 31, 12, WHITE)
    return plan
