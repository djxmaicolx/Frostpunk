"""Prueba del Tool.pyz de b12. Solo lee las tablas y compone en memoria."""
from copy import deepcopy
from pathlib import Path
import io
import struct
import sys
import zipfile


def reject(fn, *args):
    try:
        fn(*args)
    except (ValueError, RuntimeError, zipfile.BadZipFile):
        return
    raise AssertionError('Se aceptaron ajustes incompatibles')


def check(tool):
    from utility import HOME, RUNTIME, api, gp, mods
    import tree_gameevents as ge
    import tree_dilemmas as dl
    import tree_tables as tables
    import frosttrees as ft

    def compile_mod(raw):
        folder = mods.read_archive(raw)
        assert folder.name == 'frosttrainer_ajustes'
        packages = list(mods.resolve([(folder, folder.spec)], []))
        return gp.compile_content(HOME, packages, legacy=False)

    catalog = tool.action('catalog', {})
    base = catalog['state']
    assert all(v == 1 for v in base['rates'].values()) and len(catalog['resources']) == 9
    assert {k: v['count'] for k, v in catalog['rates'].items()} == dict(
        research=172, gathering=15, construction=103, production=28, capacity=10)
    reject(tool.action, 'export', base)
    for key, bad in [('schema', 'FrostTrainer/2'), ('profile', '0' * 64), ('day', 0),
                     ('day', True), ('hour', 24), ('repeat', 99), ('scenario', 'other'),
                     ('hope', 2), ('extra', []), ('rates', dict(base['rates'], research=False)),
                     ('resources', dict(base['resources'], coal=1)),
                     ('resources', dict(base['resources'], steam_cores=-50)),
                     ('resources', dict(base['resources'], steam_tools=1))]:
        reject(tool.action, 'edit', dict(base, **{key: bad}))
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w') as archive:
        archive.writestr('../FrostTrainer.json', b'{}')
    reject(tool.action, 'open', buf.getvalue())
    reject(tool.action, 'open', b'x' * 8193)
    sample = deepcopy(base)
    sample['rates']['gathering'] = 2
    payload, info = compile_mod(tool.action('export', sample))
    assert set(payload) == {'templates'} and info['fields'] == 15 and not info.get('trees')
    state = deepcopy(base)
    state.update(day=4, hour=17, repeat=30, scenario='BUILDERS', hope=10)
    state['rates'] = dict.fromkeys(state['rates'], 4)
    state['resources'] = {k: item['steps'][-1] for k, item in catalog['resources'].items()}
    state['resources']['wood'] = -50
    saved = tool.action('save', state)
    reject(tool.action, 'open', saved[:-18])
    assert tool.action('open', saved) == tool.action('edit', state) == {'state': state}
    fresh = type(tool)()
    assert fresh.action('open', saved) == {'state': state}
    raw = fresh.action('export', state)
    reject(tool.action, 'open', raw)
    payload, info = compile_mod(raw)
    assert info['fields'] == 156 and info['trees']['changes'] == 174
    assert set(payload) == {'common', 'templates', 'localizations'}
    profile = api.read_json(RUNTIME / 'GameplayProfile.json')
    for key, (member, position, fmt, original) in profile['fields'].items():
        _, group, resource = key.split('.')
        if group not in ('production', 'capacity', 'gathering') and resource != 'hours':
            continue
        data = payload[profile['members'][member][0]][int(member, 16)]
        after, = struct.unpack_from(fmt, data, position)
        assert after == (original / 4 if resource == 'hours' else original * 4)
    common = payload['common']
    originals = tool.read_tables('event', 'dilemma', 'tech')
    techs = tables.parse_tech(common[0x7e91730e])['entries']
    for src, dst in zip(tables.parse_tech(originals['tech'])['entries'], techs, strict=True):
        assert ft.clean(dst) == ft.clean(dict(src, hours=src['hours'] / (4 if src['state'] else 1)))
    # El evento y el dilema se añaden sin sustituir sus plantillas ni alterar otros nodos.
    def added(name, codec, key, title):
        doc = codec.parse(common[key])
        target, = [d for d in doc['directories'] if d['entries'] and d['entries'][-1]['name'] == title]
        item = target['entries'].pop()
        assert codec.serialize(doc) == originals[name]
        return item
    event = added('event', ge, 0x51306bed, 'FrostTrainerSchedule')
    dilemma = added('dilemma', dl, 0x5ee5324d, 'FrostTrainerAid')
    assert event['enabled'] and event['probability'] == 1
    assert event['effects'][0]['dilemma'] == dilemma['id'] and dilemma['max_occurrences'] == 30
    assert event['conditions'][0]['scenario'] == '0ceac2f7219f89964a45446bc21662c6'
    assert len({t['id'] for t in event['triggers']}) == 30 and not event['conditions'][0]['negate']
    assert [t['moment'] for t in event['triggers']] == [dict(day=d, time=dict(hour=17, minute=0)) for d in range(4, 34)]
    all_changes, supplies, morale, skip = dilemma['choices']
    assert skip['default'] and not skip['effects'] and not skip['conditions']
    assert not any(c['default'] for c in (all_changes, supplies, morale))
    assert len(supplies['effects']) == len(supplies['conditions']) == 9
    assert ft.clean(all_changes['effects']) == ft.clean(supplies['effects'] + morale['effects'])
    for test, effect in zip(supplies['conditions'], supplies['effects']):
        resource = test['left']['resource']
        assert resource == effect['resource'] and effect['change_type'] == 0 and effect['multiplier']['value'] == 1
        limit = 900 if resource == '0bcf0b94b94337859c44bcdf67f9bee1' else 300
        if resource in ('07b72ff55ba802847c440625a83313b9', '70d293b013abfa917740e9288fac3f55',
                        '8a6c636316bf2186d44671d9f1ae484c'):
            limit = 100
        delta = effect['addition']['value']
        assert test['comparison'] == (3 if delta > 0 else 4)
        assert test['right']['value'] + delta == (limit if delta > 0 else 0)
    mood, = morale['effects']
    assert not morale['conditions'] and not mood['difficulty'] and abs(mood['hope']['change'] - .1) < 1e-6
    assert not mood['discontent']['change']
    for lang in (0x781880b4, 0x93d6426a):
        labels = {key: title for _, key, title in tables.parse_lang(payload['localizations'][lang])}
        assert labels[dilemma['display'][1:].encode()] == 'FrostTrainer'
        assert labels[skip['text'][1:].encode()] == 'Sin cambios'
    print('FrostTrainer · guardar, reabrir, rechazos, 156 campos, 172 investigaciones, 30 fechas, 4 respuestas y dos idiomas OK')
    return raw


if __name__ == '__main__':
    home = Path(sys.argv[1]).resolve()
    sys.argv[0] = str(home / 'Mods/FrostTrainer/Tool.pyz')
    sys.path.insert(0, sys.argv[0])
    import utility
    utility.platform.initialize(home.parent, home)
    utility.verify(None)
    from tool import Tool
    check(Tool())
