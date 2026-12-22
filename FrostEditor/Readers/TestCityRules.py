"""Proyección local para Mapa. No copiar tablas, recetas ni calendarios en la aplicación."""
import json
import re
import sqlite3
from pathlib import Path
from collections import Counter
import balance
import buildings
import frost
import supplement
import config_index
import scenes
import spatial

LEVELS = ('Easy', 'Medium', 'Hard', 'Frostbite')


def resource(name):
    return name.lower().replace(' ', '_')


def conditions(nodes):
    # Árbol, sin evaluar expresiones nativas en el lector. Un operador desconocido bloquea.
    def requirement(node):
        kind = node['kind'].removeprefix('Frostpunk').removesuffix('Requirement')
        if kind == 'Composite':
            return dict(test=str(node['operator']), children=list(map(requirement, node['children'])))
        if kind == 'SociotechExclusion':
            return dict(test='group', key=node['group'])
        if kind in ('Building','BuildingOfCategory'):
            return dict(test=kind, key=node.get('building',node.get('category')),
                        comparison=node['comparison'], count=node['count'],
                        active=node['active'], constructed=node['constructed'])
        for key in ('law', 'unlock', 'technology', 'scenario', 'policy'):
            if key in node:
                leaf = dict(test=key, key=node[key])
                return dict(test='2', children=[leaf]) if node.get('negate') else leaf
        if kind == 'Technology' and 'id' in node:
            return dict(test='technology', key=node['id'])
        return dict(test='pending', key=kind)
    return list(map(requirement, nodes))


def forecasts(configs):
    # FrostSimulator/weather.py. Conservamos minutos de transición, sin promedios diarios.
    degree = {q['id']: int(q['name'].split('_')[0]) for q in configs['environment']['weathers']}
    tables = {r['name']: r['changes'] for r in configs['scenarios']['weather'] if 'changes' in r}

    def calendar(blocks):
        offset = 0
        result = {}
        for name, days in blocks:
            for change in tables[name]:
                if change['day'] > days:
                    continue
                clock = change['time']
                minute = (offset + change['day'] - 1) * 1440 + clock['hour'] * 60 + clock['minute']
                if minute < 144000:
                    result[minute] = (degree[change['weather']], change['weather'])
            offset += days
        return sorted(result.items())

    for level in ('easy', 'normal', 'hard', 'frostbite'):
        suffix = '' if level == 'normal' else '_' + level
        schedules = {
            'DEFAULT': [('Default'+suffix, 30), ('Story - storm preparation'+suffix, 10), ('Story - storm', 6)],
            'REFUGEES': [('Refugees'+(' - '+level if suffix else ''), 30)],
            'Builders': [('Endless_Builders_Initial12', 12)] +
                        [('Endless_Builders_%d_12' % i, 12) for i in (1, 2, 3)] * 3,
            'Serenity': [('Endless_Initial15EasyA', 15)] +
                        [(f'Endless_15-{i}Easy{v}', 15) for i in (1, 2) for v in 'ABC'] * 3,
            'Endurance': [('Endless_Initial15HardA', 15)] +
                         [(f'Endless_{n}{v}', size) for n, size in [('12Hard', 12), ('10', 10), ('8', 8)]
                          for v in ('ABC' if size == 12 else ['AHarder', 'BHarder', 'CHarder'])] * 3
        }
        for key, n in [('TechHaven', 27), ('Winterhome', 25), ('Builders', 45), ('Reconquest', 37)]:
            schedules[key.upper()] = [(key+'-'+level, n)]
        yield {key: calendar(blocks) for key, blocks in schedules.items()}


def shipment_route(rows, out, debug, game):
    # El proveedor se selecciona por nombre en la escena regional. Conservar
    # las coordenadas XYZ sin el redondeo de los marcadores de Tierrahelada.
    station, = [k for k, row in rows.items() if any(
        e[:2] == ['ShipmentRequest', 'Transport template'] for e in row['edges'])]
    fields = {k:v for c,k,v in rows[station]['edges'] if c == 'ShipmentRequest'}
    place = fields['Transport starting place selector']
    frost.require(place.startswith('Entity name '), 'Selector de envío desconocido')
    name = place[len('Entity name '):]
    flag, = [k for k, row in rows.items() if row['name'] == name and row['kind'] == 'Plantilla 2']
    carrier = fields['Transport template']
    speed, = [v for c,k,v in rows[carrier]['edges'] if (c,k) == ('OutpostTransport','Base movement speed')]
    match = re.fullmatch(r'Rate ([0-9.]+) · Time unit 1', speed)
    frost.require(match and float(match[1]) > 0, 'Velocidad regional sin unidad de día')
    worlds = (out/'Trees/Worlds.js').read_bytes()
    frost.require(worlds.startswith(b'const WORLDS=') and worlds.endswith(b';'), 'Escenas regionales')
    world, = [w for w in json.loads(worlds[13:-1]) if w['city'] == '0d8ed6c5']
    db = frost.db_open()
    db.row_factory = sqlite3.Row
    try:
        catalog = scenes.templates(db)
        row = db.execute("select * from resource where pack='scenes' and id=?", (world['id'],)).fetchone()
        frost.require(row['sha'] == world['sha'] and world['id'] == world['layout'], 'Escena de envíos')
        model = scenes.read_scene(row, scenes.entities.Codec(scenes.profile.schema()), catalog)
    finally:
        db.close()
    positions = spatial.hierarchy(model, catalog)
    start, = [x for x in model['items'].values() if x['kind']==2 and x['name']==name and x['template']==flag]
    city = model['items'][world['center']['id']]
    masks = {o['Id']:o['Scene variation mask'] for o,*_ in scenes.corpus.objects(model['scene'])
             if o['$type']=='EntityLayer'}
    frost.require(all(masks[x['layer']] & v['bit'] for x in (start,city) for v in world['variants']),
                  'La ruta no es común a todas las variantes')
    def event(trigger, title):
        key, = [k for k,r in rows.items() if r['kind']=='gameevents · directories' and r['name']==title and
                any(f=='triggers' and t.startswith('kind '+trigger+' ·') for _,f,t in r['edges'])]
        return key
    sent = event('ShipmentOrderedEventTrigger','U: Progress Quest Telegraph Station')
    arrived = event('OrderedShipmentReachedCityEventTrigger','U: Incoming transports count')
    count, = [v for c,k,v in rows[arrived]['edges'] if k=='effects']
    effect = re.fullmatch(r'kind SetVariableEffect · is_global True · variable (.+) · operator 1 · value kind ConstantIntegerExpression · value 1', count)
    frost.require(effect and ['Estado','enabled','True'] in rows[arrived]['edges'] and
                  ['Datos','probability','1.0'] in rows[arrived]['edges'], 'Contador de llegadas sin contrato')
    factor = debug['Expedition speed multiplier']
    debug_row, = [r for r in rows.values() if r['kind']=='debug · Config']
    debug_row['edges'].append(['Datos','Expedition speed multiplier',str(factor)])
    group = 'Transporte · análisis estático'
    rows[station]['edges'].extend([[group,'Solicitud aceptada · un envío a la vez',sent],
                                  [group,'Recepción del transporte identificado',arrived]])
    rows[carrier]['edges'].extend([[group,'Movimiento lineal XYZ desde',flag],
                                  [group,'Destino alcanzado y espacio para toda la carga',arrived]])
    rows[arrived]['edges'].append([group,'Antes del abono de recursos y del rescate de pasajeros',carrier])
    return dict(station=station, carrier=carrier, origin=start['guid'], destination=city['guid'],
                start=positions[start['guid']][3][:3], end=positions[city['guid']][3][:3],
                rate=float(match[1]), factor=factor, hour=game['Game hour duration'],
                sent=sent, arrived=arrived, counter=effect[1])


def generate(configs, cards, rows, out):
    src = configs['scenarios']
    eco = configs['economy']
    blue = configs['blueprints']
    catalog = json.loads((out/'Catalog.json').read_bytes())['objects']
    titles = json.loads((out/'Technologies.json').read_bytes())
    indexed = {k: {r['id']: r for r in src[k]} for k in
               ('resources', 'populations', 'capacities', 'technologies', 'laws', 'buildings', 'unlocks')}
    classes = {q['id']: q['name'] for q in configs['population']['classes']}
    goods = {q['id']: q for q in eco['goods']}
    names = {k: resource(v['name']) for k, v in goods.items()}
    patch = supplement.read()['templates']
    overrides = {entry['template']:{q['kind']:q for q in entry['components']}
                 for group in src['overrides'] for entry in group['entries']}

    def amounts(items):
        total = Counter()
        for item in items:
            total[names[item['resource']]] += item['amount']
        return dict(total)

    def plan(key, card, variant):
        guid = key + ('@'+variant['scenario'] if variant['scenario'] else '')
        edges = rows[guid]['edges']
        fields = catalog[key]['fields']

        def field(group):
            return {f['resource']: f['base'] for f in fields if f['group'] == group}

        def values(group, name):
            return [c for a, b, c in edges if a == group and b == name]

        def first(group, name, default=''):
            return next(iter(values(group, name)), default)

        def extract(pattern, group, name):
            hit = re.search(pattern, first(group, name))
            return float(hit[1]) if hit else 0

        recipes = [c.rsplit(' · ', 1)[-1] for a, b, c in edges
                   if a in ('Production', 'ResourceExtraction') and b == 'Receta']
        shifts = [b for a, b, c in edges if a == 'Workplace' and b.startswith('Turno ')]
        # Leer la estructura tipada. Un texto localizado no conserva la anidación de las condiciones.
        raw = patch.get(int(card['member'],16)) or frost.ARCHIVE.unpack('templates',card['member'])
        diff = overrides.get(key,{}) if variant['scenario'] else {}
        structure = diff.get(buildings.BUILDING) or buildings.component(raw,buildings.BUILDING)
        e = diff.get(buildings.ECONOMICS) or buildings.component(raw,buildings.ECONOMICS)
        gates = conditions(structure['show']+structure['construction'])
        assert structure['remove_time']['unit']==2
        heaters = []
        if 'Heater' in card['components']:
            for h in buildings.component(raw,buildings.HEATER)['levels']:
                heaters.append(dict(radius=h['radius'],needs=conditions(h['requirements']),
                                    coal=amounts(h['upkeep']).get('coal',0)))
        # Mismos grupos de actividad de PlayerCard. La dotación sin mejoras usa la primera rama.
        places = {}
        for a, b, c in edges:
            if a == 'PlaceForAgent' and b.startswith('Actividad ') and c.startswith('Plazas '):
                places.setdefault(b.split()[-1], int(c.split()[1].split('–')[-1]))
        jobs = ('16ca240853304ba3ad4bed86649ef173', '291888f81dc3e692dc4230ed9e7c9323',
                '06cdb7bf6e628f830f492d32571083e4')
        limit = next((places[k] for k in jobs if k in places), 0)
        if not limit and 'Workplace' in card['components']:
            group = re.search(r'Workplace (\d+)', ' '.join(card['sets']))
            if group:
                limit = int(group[1])
            elif len(places) == 1:
                limit = next(iter(places.values()))
        if card['template'] == 'Ambulatorium':
            limit = max(int(c.split()[1].split('–')[-1]) for a,b,c in edges
                        if b == 'Actividad '+jobs[0] and c.startswith('Plazas '))
        temp = structure['temperature']
        minimum = next((i for i, t in enumerate(configs['environment']['temperatures']) if t['id'] == temp), 0)
        return guid, dict(template=card['template'], recipes=recipes, shifts=shifts, gates=gates,
                          phase=extract(r'Time ([.\d]+)', 'GeneratorConstruction', 'Base construction time'),
                          storage=field('capacity'), gather=field('gathering'), components=card['components'],
                          workforce=limit, minimum=int(extract(r'Required workers · (\d+)', 'Workplace', 'Asignación')),
                          beds=places.get('1a78b9d28f66f0965c4c58eaf6c6b5eb', 0),
                          patients=places.get('b2f8737614dcc29cfa4e9f3d5f9746c5', 0),
                          insulation=int(extract(r'Modificación (-?\d+)', 'TemperatureModification', 'Temperatura')),
                          temperature=minimum, hunt=extract(r'comida base (\d+)', 'HuntSending', 'Caza'),
                          duration=extract(r'([.\d]+) h', 'HuntSending', 'Caza'),
                          heater=extract(r'mantenimiento ([.\d]+)', 'Heater', 'Level range0'),
                          radius=extract(r'Radio ([.\d]+)', 'Heater', 'Level range0'),
                          dismantle=structure['deconstructible'], last=structure['last'], remove=structure['remove_time']['value'],
                          categories=structure['categories'], activation=amounts(e['activation']), refund=e.get('refund'),
                          upkeep=amounts(e.get('upkeep',[])), heaters=heaters, conversions=structure['conversions'],
                          street='calle' in variant['access'].lower(), area='área específica' in variant['access'],
                          delay=extract(r'espera · ([.\d]+)', 'Production', 'Cambio de receta'))

    def recipe(item, mods):
        key = item['id']
        mod = mods.get(key, {})
        def adjusted(v, prop):
            return balance.apply(v, mod[prop]) if prop in mod else v
        outputs = []
        if 'rate' in item:
            rate = adjusted(item['rate']['value'], 'rate')
            hours = 1/rate if rate else 0
            name = next((n for n in ('Coal', 'Steel', 'Wood', 'SteamCore') if n in item['name']), '')
            if name:
                outputs.append(dict(key='steam_cores' if name == 'SteamCore' else resource(name), count=1, steps=1))
        else:
            hours = adjusted(item['duration']['value'], 'duration')
            for p in item['products']:
                if 'resource' in p:
                    output = names[p['resource']]
                elif 'social_class' in p:
                    output = classes[p['social_class']]
                elif p['kind'] == 'FrostpunkFoodRationProduct':
                    output = 'food_rations'
                elif p['kind'] == 'FrostpunkGatherableResourceProduct':
                    output = 'pile_' + next((r for r in ('coal','steel','wood') if r in item['name'].lower()), '')
                else:
                    continue
                count = int(adjusted(p['amount'], 'produced')) if 'amount' in p else 1
                outputs.append(dict(key=output, count=max(0, count), steps=p['steps']))
        return dict(title=rows.get(key, {}).get('name') or item['name'], hours=hours, produced=mod.get('produced'),
                    rate=rate if 'rate' in item else None,
                    upfront=item.get('upfront', False), needs=conditions(item['requirements']),
                    cost=amounts(item.get('cost', [])), outputs=outputs)

    profiles = {}
    plans = dict(plan(k, card, v) for k, card in cards.items() for v in card['variants'])
    for band, timelines in zip(LEVELS, forecasts(configs)):
        for mode, timeline in timelines.items():
            endless = mode in ('Endurance', 'Serenity', 'Builders')
            scenario = next(r for r in src['scenarios'] if r['name'].upper() == ('ENDLESS DEFAULT' if endless else mode))
            ident = scenario['id']
            def select(setting):
                return balance.selected(configs['difficulty'], setting, band, ident)
            def choose(key, fallback):
                return next((indexed[key][k] for k in scenario[key]), fallback)
            def byname(key, name):
                return next(v for v in src[key] if v['name'] == name)
            def starting(key):
                return [k for ref in scenario[key] for k in indexed[key][ref]['starting']]
            if endless:
                pop = byname('populations', 'Custom_Endless'+('' if mode=='Endurance' else '_'+mode))
                bank = byname('resources', 'Custom_Endless_Serenity' if mode=='Serenity' else 'Custom_Endless')
                locks = byname('buildings','Endless')['locked']
            else:
                pop = choose('populations', None)
                bank = choose('resources', None)
                locks = choose('buildings', {'locked':[]})['locked']
            populations = Counter()
            for item in pop['distribution']:
                populations[classes[item['social_class']]] += item['count']
            stock = balance.stock(bank, {'goods':goods}, select('Economy_StartingResources'))
            caps = amounts(choose('capacities', byname('capacities', 'Default'))['amounts'])
            changes = {}
            for setting in ('Economy_Coal','Economy_Food','Economy_Others','Technology','Health'):
                for modifier in select(setting):
                    if 'target' not in modifier:
                        continue
                    target = modifier['target']
                    if target in changes:
                        # Un puesto o muelle puede modificar carbón en una tabla y madera/acero en otra.
                        # Conservar ambos grupos. El último diccionario por edificio perdía el carbón.
                        both = changes[target]['rates'] + modifier['rates']
                        assert len({m['resource'] for m in both}) == len(both)
                        changes[target] = dict(modifier, rates=both)
                    else:
                        changes[target] = modifier
            rates = {b['id']:recipe(b, changes) for group in ('production', 'extraction') for b in blue[group]}
            tech = {}
            region = ('Default_Endless_Builders' if mode=='Builders' else 'Default_Endless') if endless else bank['name']
            for row in configs['technologies']['entries']:
                if region not in row['scenarios']:
                    continue
                key = row['id']
                m = changes.get(key)
                hours = balance.apply(row['hours'], m['research']) if m else row['hours']
                cost = {resource(k): int(n*(m['cost_multiplier'] if m else 1)) for k, n in row['cost']}
                tech[key] = dict(title=titles.get(key) or row['name'], hours=hours, cost=cost,
                                 needs=conditions(row['needs']))
            risk = []
            for t in configs['environment']['temperatures']:
                m = changes.get(t['id'])
                risk.append(balance.apply(t['illness'], m['illness']) if m else t['illness'])
            activity, gathering = {}, {}
            for key, data in plans.items():
                m = changes.get(key.split('@')[0], {})
                if data['hunt']:
                    activity[key] = {'hunt':int(balance.apply(data['hunt'], m['food'])) if 'food' in m else data['hunt']}
                if data['gather']:
                    boosts = {names[r['resource']]:r['rate'] for r in m.get('rates', [])}
                    gathering[key] = boosts
                    activity[key] = {k:balance.apply(n,boosts[k]) if k in boosts else n for k,n in data['gather'].items()}
            phases = {k:balance.apply(plans[k]['phase'],r['duration']) for r in select('Generator')
                      for k in r['templates'] if k in plans and plans[k]['phase']}
            profile = dict(stock={names[v['id']]:v['initial'] for v in stock['amounts']}, phases=phases,
                           population=dict(populations), capacity=caps, weather=[[t,item[0]] for t,item in timeline],
                           weatherIDs=[item[1] for _,item in timeline], risk=risk,
                           recipes=rates, activity=activity, gathering=gathering, tech=tech, locks=locks, scenario=ident, mode=mode,
                           known=starting('technologies') + starting('laws') + starting('unlocks'))
            assert profile['weather'] and len(risk) == 6 and len(rates) == 76 and tech
            profiles.setdefault(mode if endless else ident, []).append(profile)
    steam = {str(s['heat']):dict(coal=amounts(s['cost']).get('coal',0), needs=conditions(s['requirements']))
             for s in eco['steam'] if s['heat'] > 0}
    laws = {v['id']:dict(title=v['name'], exclusion=v['exclusion'] or '', hours=v['base_time']['value'],
                         needs=conditions(v['requirements']+v['show_requirements']))
            for v in configs['society']['laws'] if v['enabled'] and v.get('signable')}
    schema = json.loads(Path(__file__).with_name('ConfigLayout.json').read_bytes())
    classes_schema = frost.layout()['classes'] | schema['classes']
    def config(name):
        return config_index.decode(classes_schema, schema['roots'][name], frost.key('configs/frostpunk'+name+'config.bin'))[0]
    ev = config('evacuation')
    evacuation = dict(limit=ev['Citizens transport limit'], step=ev['Citizens transport change value'],
                      policies={classes[e['Social class']]:e['Requirement']['Policy'] for e in ev['Transport social classes']
                                if e['Requirement']['$type']=='FrostpunkPolicyRequirement'})
    assert len(evacuation['policies']) == len(ev['Transport social classes'])
    game = config('game')
    data = dict(profiles=profiles, plans=plans, steam=steam, laws=laws, evacuation=evacuation,
                gridSize=game['Grid cell size'], shipment=shipment_route(rows,out,config('debug'),game),
                cancel=eco['settings']['cancel_refund'], dismantle=eco['settings']['dismantle_refund'])
    assert len(profiles) == 9 and all(len(p)==4 for p in profiles.values())
    (out/'TestCityRules.json').write_text(json.dumps(data, ensure_ascii=False, separators=(',',':'), allow_nan=False))
