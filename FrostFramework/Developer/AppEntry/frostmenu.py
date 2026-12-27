"""Aplicar diseños declarativos FrostMenu/1 y FrostMenu/2 componibles sobre SessionComposer."""
from copy import deepcopy
from itertools import count
from pathlib import Path
import re
import integration as api
import menu_catalog as catalog
import menu_recipe as recipe
import tree_tables as tables
import ui

require = api.require
SPANISH = 0x93d6426a
MAIN_MENU_ID = 0x3763b071
SPLASH_ID = 0xfaae2b7c
DEFAULT_LAYOUT = (638, 369, 95, 2)
STOCK_HIDDEN = frozenset({'CONTINUE_BUTTON', 'CUSTOM_SCENARIO_BUTTON'})
REDIRECT_TARGETS = frozenset({'SCENARIO_BUTTON', 'ENDLESS_BUTTON', 'DLC_BUTTON', 'SETTINGS_BUTTON'})
CUSTOM_ID = re.compile(r'FE_[A-F0-9]{12}')
ALLOWED_V1 = frozenset('schema items x y scale gap pages labels'.split())
ALLOWED_V2 = ALLOWED_V1 | frozenset({'layout', 'version'})
SPLASH_BASE_VERSIONS = frozenset({'Frostpunk 1.6.0', 'Frostpunk 1.6.1', 'Frostpunk 1.6.2'})

PROFILE = dict(
    indices={'templates': 'e3745cf6a8ddcb3572d3fd4851e042c51a1b88f2328f458a81383225b248d434'},
    members={
        '3763b071': [
            'templates',
            recipe.BASE,
            'ada4dcf8fd6ae7bc429872b3e9b08d2896812cfff9e80abcf3592315243edabe',
        ],
        'faae2b7c': [
            'templates',
            '7e68bdd186c16102466128319b3cba55ec5135209db58ddcb1adac95ddf760b2',
            '923826953f75b62191e1ebb1abf5d4c4cc392ce5d285b21457dcfdcf1da974f7',
        ],
    },
)
DLC = {
    'da62f79f': 'Generated/GameConfig/Downloadable content entries/Season Pass/',
    'f1e73ccd': 'Generated/GameConfig/Downloadable content entries/The Rifts/',
    '251f9d26': 'UI/Menu/DownloadableContent/TheLastAutumn/',
    'f55b20b6': 'UI/Menu/DownloadableContent/OnTheEdge/',
}
NEWS = 'UI/Menu/Patch_1_6_notes_'
SECTIONS = [
    ('1_changes_header', '2_changes'),
    ('3_features_header', '4_features'),
    ('5_mechanics_header', '6_mechanics'),
    ('7_mechanics_endless_header', '8_mechanics_endless'),
]


def text(value, limit=8192):
    require(
        isinstance(value, str)
        and len(value) <= limit
        and not any(ord(c) < 32 and c not in '\n\r\t' for c in value),
        'MENU_TEXT',
    )
    return value


def _changes_detailed(plan, lang, *, partial=False):
    updates = {}
    news_claims = []
    dlc_claims = []

    def change(key, value):
        original = lang[key.encode()]
        if text(value) not in (
            original,
            catalog.clean(original),
            original.replace('|old|', '').replace('|Point|', '•').strip(),
        ):
            updates[key.encode()] = value.replace('•', '|Point|')
            return True
        return False

    allowed = catalog.catalog(lambda k: lang[k.encode()])['texts']
    titles = plan.get('labels', {})
    require(isinstance(titles, dict) and titles.keys() <= allowed.keys(), 'MENU_UNKNOWN_LABEL')
    for key, value in titles.items():
        change(key, value)

    pages = plan.get('pages')
    version = None
    if pages is not None:
        require(isinstance(pages, dict), 'MENU_SCHEMA')
        news_list = pages.get('news')
        if news_list is not None or not partial:
            require(isinstance(news_list, list) and len(news_list) >= 1, 'MENU_NEWS')
            news = news_list[0]
            require(isinstance(news, dict), 'MENU_NEWS')
            if 'name' in news or not partial:
                if text(news['name'], 90) != 'Frostpunk 1.6.1':
                    version = news['name']
            if 'heading' in news or not partial:
                if change('UI/Menu/whats_new_header', news['heading']):
                    news_claims.append('whats_new_header')
            if 'description' in news or not partial:
                if change(NEWS + '0_description', news['description']):
                    news_claims.append('0_description')
            if 'sections' in news or not partial:
                sections = news['sections']
                if partial and isinstance(sections, dict):
                    for idx_key, entry in sorted(sections.items()):
                        idx = int(idx_key)
                        require(0 <= idx < len(SECTIONS) and isinstance(entry, dict), 'MENU_NEWS')
                        name_k, body_k = SECTIONS[idx]
                        if 'name' in entry and change(NEWS + name_k, entry['name']):
                            news_claims.append(f'section_{idx}_header')
                        if 'text' in entry and change(NEWS + body_k, entry['text']):
                            news_claims.append(f'section_{idx}_body')
                else:
                    require(isinstance(sections, list) and len(sections) <= 100, 'MENU_NEWS')
                    for i, (name_k, body_k) in enumerate(SECTIONS):
                        if partial and i >= len(sections):
                            break
                        entry = sections[i] if i < len(sections) else dict(name='', text='')
                        if 'name' in entry or not partial:
                            if change(NEWS + name_k, entry['name']):
                                news_claims.append(f'section_{i}_header')
                        if 'text' in entry or not partial:
                            value = text(entry['text'])
                            if i == 3:
                                for extra in sections[4:]:
                                    value += '\n\n' + text(extra['name']) + '\n' + text(extra['text'])
                            if change(NEWS + body_k, value):
                                news_claims.append(f'section_{i}_body')
        dlc_list = pages.get('dlc')
        if dlc_list is not None or not partial:
            require(isinstance(dlc_list, list), 'MENU_SCHEMA')
            seen = set()
            for item in dlc_list:
                require(isinstance(item, dict), 'MENU_SCHEMA')
                slot = item.get('slot', item.get('art'))
                if slot not in DLC:
                    continue
                require(slot not in seen, 'MENU_DLC_DUPLICATE')
                seen.add(slot)
                prefix = DLC[slot]
                name_field = 'Display name' if prefix.startswith('Generated') else 'Name'
                if 'name' in item or not partial:
                    if change(prefix + name_field, item['name']):
                        dlc_claims.append(f'{slot}/name')
                if 'description' in item or not partial:
                    if change(prefix + 'Description', item['description']):
                        dlc_claims.append(f'{slot}/description')
                if slot != 'da62f79f' and ('features' in item or not partial):
                    if change(prefix + 'Features', item['features']):
                        dlc_claims.append(f'{slot}/features')
    return updates, version, news_claims, dlc_claims


def changes(plan, lang):
    updates, version, _, _ = _changes_detailed(plan, lang, partial=(plan.get('schema') == 'FrostMenu/2'))
    return updates, version


def _check_number(value, lo, hi):
    require(type(value) is int and lo <= value <= hi, 'MENU_LAYOUT_VALUE')
    return value


def _extract_layout(plan, is_v2):
    """Extraer geometría (x, y, scale, gap) y detectar si modifica el layout base."""
    raw = {}
    if is_v2 and 'layout' in plan:
        lay = plan['layout']
        require(isinstance(lay, dict) and set(lay) <= {'x', 'y', 'scale', 'gap'}, 'MENU_SCHEMA')
        for k in lay:
            require(k not in plan, 'MENU_SCHEMA')
        raw.update(lay)
    for k in ('x', 'y', 'scale', 'gap'):
        if k in plan:
            raw[k] = plan[k]
    if not is_v2:
        require(all(k in raw for k in ('x', 'y', 'scale', 'gap')), 'MENU_SCHEMA')
    bounds = {'x': (220, 1060), 'y': (140, 580), 'scale': (45, 125), 'gap': (0, 20)}
    resolved = {}
    changed = set()
    for key, default in zip(('x', 'y', 'scale', 'gap'), DEFAULT_LAYOUT):
        if key in raw:
            val = _check_number(raw[key], *bounds[key])
            resolved[key] = val
            if val != default:
                changed.add(key)
        else:
            resolved[key] = default
    return resolved, changed


def _analyze_items(plan, stock_keys, is_v2):
    """Validar y extraer deltas por botón (FE_*, redirecciones, texto, visibilidad y orden)."""
    raw_items = plan.get('items')
    if raw_items is None:
        require(is_v2, 'MENU_SCHEMA')
        return dict(
            present=False,
            items=[],
            order_changed=False,
            redirects={},
            custom=[],
            vis_changes={},
            text_changes={},
            notices=0,
        )
    require(isinstance(raw_items, list), 'MENU_SCHEMA')
    items_copy = deepcopy(raw_items)
    stock_set = set(stock_keys)
    default_vis = {k: (k not in STOCK_HIDDEN) for k in stock_keys}
    notices = sum(
        bool(i.get('visible')) and isinstance(i.get('id'), str)
        and i['id'].startswith('FE_') and not i.get('target')
        for i in items_copy if isinstance(i, dict)
    )

    taken = set()
    redirects = {}
    by_id = {}
    for item in items_copy:
        require(isinstance(item, dict) and isinstance(item.get('id'), str), 'MENU_SCHEMA')
        iid = item['id']
        require(iid not in by_id, 'MENU_DUPLICATE_ITEM')
        by_id[iid] = item
    for item in items_copy:
        target = item.get('target')
        if not target:
            continue
        require(
            target in REDIRECT_TARGETS
            and bool(CUSTOM_ID.fullmatch(item['id']))
            and target not in taken,
            'MENU_INVALID_REDIRECT',
        )
        if target in by_id:
            require(by_id[target].get('visible') is False, 'MENU_INVALID_REDIRECT')
        taken.add(target)
        redirects[target] = item['id']

    effective = [dict(i, id=i.get('target') or i['id']) for i in items_copy if i['id'] not in taken]
    ids = [i['id'] for i in effective]
    require(len(ids) == len(set(ids)), 'MENU_DUPLICATE_ITEM')
    if not is_v2:
        require(len(stock_set) == 10 and 10 <= len(effective) and stock_set <= set(ids), 'MENU_SCHEMA')

    custom = []
    vis_changes = {}
    text_changes = {}
    for item in effective:
        key = item['id']
        is_custom = key not in stock_set
        require(not is_custom or bool(CUSTOM_ID.fullmatch(key)), 'MENU_INVALID_ITEM')
        if 'visible' in item:
            require(type(item['visible']) is bool, 'MENU_INVALID_ITEM')
        else:
            require(is_v2 and not is_custom, 'MENU_INVALID_ITEM')
        txt = item.get('text', '')
        require(isinstance(txt, str) and len(txt) <= 56 and not any(ord(ch) < 32 for ch in txt), 'MENU_TEXT')
        if is_custom:
            require(bool(txt.strip()) and 'visible' in item, 'MENU_INVALID_ITEM')
            custom.append(item)
        else:
            if 'visible' in item and item['visible'] != default_vis[key]:
                vis_changes[key] = item['visible']
            if txt.strip():
                text_changes[key] = txt.strip()

    stock_in_plan = [iid for iid in ids if iid in stock_set]
    order_changed = (len(stock_in_plan) == len(stock_keys)) and (stock_in_plan != stock_keys)
    return dict(
        present=True,
        items=effective,
        order_changed=order_changed,
        redirects=redirects,
        custom=custom,
        vis_changes=vis_changes,
        text_changes=text_changes,
        notices=notices,
    )


def _min_offset(tree):
    offs = [0]
    for node in ui.walk(tree['screen']):
        offs.append(node['offset'])
        for preset in node['presets']:
            offs.append(preset['offset'])
    return min(offs)


def _compose_chained(base_main, curr_main, layout_vals, layout_changed, item_delta):
    """Aplicar deltas incrementales sobre 0x3763b071 conservando cambios de mods previos."""
    base_tree = ui.parse(base_main)
    base_box = recipe.layout(base_tree)
    base_source = {n['name']: n for n in base_box['children']}

    curr_tree = ui.parse(curr_main)
    require(ui.serialize(curr_tree) == curr_main, 'MENU_MAIN_BASE')
    curr_box = recipe.layout(curr_tree)
    counter = count(_min_offset(curr_tree) - 1, -1)

    def duplicate_from_base(src_name):
        node = deepcopy(base_source[src_name])
        for child in ui.walk(node):
            child['offset'] = next(counter)
            for preset in child['presets']:
                preset.update(offset=next(counter), owner_offset=child['offset'])
        return node

    if layout_changed & {'x', 'y'}:
        position = list(curr_box['properties']['Position']['value'])
        for i, key in enumerate(('x', 'y')):
            if key in layout_changed:
                position[i] = layout_vals[key]
        recipe.assign(curr_box, 'Position', position)
    if 'scale' in layout_changed:
        scale = layout_vals['scale'] / 100
        recipe.assign(curr_box, 'Scale', [scale, scale, 1, 0])
    if 'gap' in layout_changed:
        recipe.assign(curr_box, 'Vertical', layout_vals['gap'])

    existing_buttons = [n for n in curr_box['children'] if n['name'] != 'DOTS_UNDERLINE']
    btn_map = {n['name']: n for n in existing_buttons}

    story = ('NEWGAME_BUTTON', 'CONTINUE_BUTTON')
    for key, vis in item_delta['vis_changes'].items():
        node = btn_map[key]
        if key in story:
            node['properties']['Hidden']['value'] = not vis
        else:
            recipe.assign(node, 'Hidden', not vis)
    for key, label_txt in item_delta['text_changes'].items():
        node = btn_map[key]
        label = recipe.caption(node)
        recipe.assign(label, 'Text', label_txt)
        recipe.assign(label, 'Localized', False)

    if not (item_delta['custom'] or item_delta['order_changed'] or item_delta['vis_changes']
            or 'gap' in layout_changed):
        return _serialize_main(curr_tree)


    ordered_names = [n['name'] for n in existing_buttons]
    for item in item_delta['custom']:
        key = item['id']
        require(key not in btn_map, 'MENU_DUPLICATE_ITEM')
        node = duplicate_from_base('LOADGAME_BUTTON')
        node['name'] = key
        recipe.assign(node, 'Hidden', not item['visible'])
        label = recipe.caption(node)
        recipe.assign(label, 'Text', item['text'].strip())
        recipe.assign(label, 'Localized', False)
        btn_map[key] = node
        ordered_names.append(key)

    if item_delta['order_changed']:
        declared = [i['id'] for i in item_delta['items']]
        extras = [name for name in ordered_names if name not in set(declared)]
        ordered_names = [name for name in declared if name in btn_map] + extras


    children = []
    shown = 0
    for name in ordered_names:
        node = btn_map[name]
        if not node['properties']['Hidden']['value']:
            if shown:
                children.append(duplicate_from_base('DOTS_UNDERLINE'))
            shown += 1
        children.append(node)
    require(shown > 0, 'MENU_NO_VISIBLE_ITEMS')
    curr_box['children'] = children
    current_gap = curr_box['properties']['Vertical']['value']
    recipe.assign(curr_box, 'Size', [350, max(370, shown * 32 + (shown - 1) * (8 + current_gap * 2)), 0, 0])

    return _serialize_main(curr_tree)


def _serialize_main(curr_tree):
    result = ui.serialize(curr_tree)
    require(len(result) <= 2000000, 'MENU_LIMIT')
    check = ui.parse(result)
    require(ui.serialize(check) == result and check['guid'] == curr_tree['guid'], 'MENU_MAIN_RESULT')
    return result


def apply(framework, members, payload, path, digest, *, composer=None, owner=None):
    raw, info = api.read_verified(path, max_bytes=1048576)
    require(info['sha256'] == digest, 'MENU_CHANGED')
    plan = api.parse_json(raw)
    schema = plan.get('schema') if isinstance(plan, dict) else None
    require(
        isinstance(plan, dict)
        and schema in ('FrostMenu/1', 'FrostMenu/2')
        and set(plan) <= (ALLOWED_V2 if schema == 'FrostMenu/2' else ALLOWED_V1),
        'MENU_SCHEMA',
    )
    is_v2 = schema == 'FrostMenu/2'
    owner_name = owner or Path(str(path)).stem

    def load_tpl(fam, ident):
        return members(framework, PROFILE, {f'{ident:08x}': []})[fam][ident]

    if composer is not None:
        base_main = composer.get_base_member('templates', MAIN_MENU_ID, load_tpl)
        curr_main = composer.get_member('templates', MAIN_MENU_ID, load_tpl)
    else:
        base_main = load_tpl('templates', MAIN_MENU_ID)
        curr_main = payload.get('templates', {}).get(MAIN_MENU_ID, base_main)

    tree_profile = None

    def load_lang(fam, ident):
        nonlocal tree_profile
        if tree_profile is None:
            tree_profile = api.read_json(Path(__file__).with_name('TreeProfile.json'))
        return members(framework, tree_profile, {f'{ident:08x}': []})[fam][ident]

    try:
        stock_keys = [
            i['name']
            for i in recipe.layout(ui.parse(base_main))['children']
            if i['name'] != 'DOTS_UNDERLINE'
        ]
        layout_vals, layout_changed = _extract_layout(plan, is_v2)
        item_delta = _analyze_items(plan, stock_keys, is_v2)
        main = (
            layout_changed
            or item_delta['order_changed']
            or bool(item_delta['redirects'])
            or bool(item_delta['custom'])
            or bool(item_delta['vis_changes'])
            or bool(item_delta['text_changes'])
        )
        notices = item_delta['notices']
        updates, version, news_claims, dlc_claims = {}, None, [], []
        if is_v2 and plan.get('version') is not None:
            v_str = text(plan['version'], 90)
            if v_str != 'Frostpunk 1.6.1':
                version = v_str
        rows = None
        if plan.get('pages') or plan.get('labels'):
            if composer is not None:
                base_lang = composer.get_base_member('localizations', SPANISH, load_lang)
            else:
                original_lang = load_lang('localizations', SPANISH)
                base_lang = payload.get('localizations', {}).get(SPANISH, original_lang)
            rows = tables.parse_lang(base_lang)
            require(tables.encode_lang(rows) == base_lang, 'MENU_LANGUAGE_BASE')
            updates, page_version, news_claims, dlc_claims = _changes_detailed(
                plan, {k: v for _, k, v in rows}, partial=is_v2
            )
            if page_version is not None:
                version = page_version
    except (AttributeError, IndexError, KeyError, TypeError) as error:
        raise ValueError('MENU_INVALID_DATA') from error

    require(
        main or updates or version is not None,
        'Menú sin cambios compatibles. Revisa los elementos solo de vista previa.',
    )


    if composer is not None:
        for prop in sorted(layout_changed):
            composer.claim('ui:node', f'3763b071:MENU_LAYOUT/{prop}', owner_name)
        if item_delta['order_changed']:
            composer.claim('ui:node', '3763b071:MENU_LAYOUT/order', owner_name)
        for target, fe_id in sorted(item_delta['redirects'].items()):
            composer.claim('ui:node', f'3763b071:MENU_LAYOUT/{target}', owner_name)
            composer.claim('ui:node', f'3763b071:MENU_LAYOUT/{fe_id}', owner_name)
        for item in item_delta['custom']:
            composer.claim('ui:node', f"3763b071:MENU_LAYOUT/{item['id']}", owner_name)
        for btn_id in sorted(item_delta['vis_changes']):
            composer.claim('ui:node', f'3763b071:MENU_LAYOUT/{btn_id}/Hidden', owner_name)
        for btn_id in sorted(item_delta['text_changes']):
            composer.claim('ui:node', f'3763b071:MENU_LAYOUT/{btn_id}/Text', owner_name)
        for sec in news_claims:
            composer.claim('ui:node', f'menu:news/{sec}', owner_name)
        for slot_field in dlc_claims:
            composer.claim('ui:node', f'menu:dlc/{slot_field}', owner_name)
        if version is not None:
            composer.claim('menu:splash_version', 'VERSION_TEXT', owner_name)
            composer.claim('ui:node', 'faae2b7c:VERSION_TEXT/Text', owner_name)

    templates = {}
    if main:
        if curr_main == base_main and not is_v2:
            composed = recipe.compose(base_main, plan)
        else:
            composed = _compose_chained(
                base_main, curr_main, layout_vals, layout_changed, item_delta
            )
        templates[MAIN_MENU_ID] = composed

    if version is not None:
        if composer is not None:
            curr_splash = composer.get_member('templates', SPLASH_ID, load_tpl)
        else:
            curr_splash = load_tpl('templates', SPLASH_ID)
        tree = ui.parse(curr_splash)
        require(ui.serialize(tree) == curr_splash, 'MENU_SPLASH_BASE')
        nodes = [n for n in ui.walk(tree['screen']) if n['name'] == 'VERSION_TEXT']
        target_label = 'Frostpunk 1.6.2' if (
            api.platform_io or any(n['properties']['Text']['value'] == 'Frostpunk 1.6.2' for n in nodes)
        ) else 'Frostpunk 1.6.0'
        candidates = [n for n in nodes if n['properties']['Text']['value'] == target_label]
        require(len(candidates) == 1, 'MENU_SPLASH_BASE')
        recipe.assign(candidates[0], 'Text', version)
        out = ui.serialize(tree)
        require(ui.serialize(ui.parse(out)) == out, 'MENU_SPLASH_RESULT')
        templates[SPLASH_ID] = out

    if templates:
        if composer is not None:
            for ident, body in templates.items():
                composer.put_ui_panel(ident, body, [owner_name])
        else:
            target = payload.setdefault('templates', {})
            require(templates.keys().isdisjoint(target), 'MENU_TEMPLATE_CONFLICT')
            target.update(templates)

    if updates:
        if composer is not None:
            composer.merge_lang(SPANISH, updates, owner_name, load_lang)
        else:
            out = tables.encode_lang([(a, k, updates.get(k, v)) for a, k, v in rows])
            require(tables.encode_lang(tables.parse_lang(out)) == out, 'MENU_LANGUAGE_RESULT')
            payload.setdefault('localizations', {})[SPANISH] = out

    return dict(
        templates=[format(k, '08x') for k in templates],
        spanish=len(updates),
        decorative=notices,
    )
