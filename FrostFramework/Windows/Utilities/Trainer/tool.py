"""Ajustes de sesión y ayuda en partidas mediante los lectores de FrostFramework b12."""
from copy import deepcopy
import io
import stat
import uuid
import zipfile

from utility import HOME, RUNTIME, api, bundle, encode, gp, mods, require
import frosttrees
import tree_dilemmas
import tree_scenarios
import tree_tables

KEY = 'frosttrainer_ajustes'
SAVED = 'FrostTrainer.json'
# Mismos pasos que TrainerGate. El saldo se evalúa en el juego al elegir la respuesta.
MATERIALS = {
    'coal': ('Carbón', '0bcf0b94b94337859c44bcdf67f9bee1'),
    'wood': ('Madera', '6605a1a77594c3b80a43e62770eb2342'),
    'steel': ('Acero', 'd3f79d03a4ed94918c4bfae90690ba67'),
    'steam_cores': ('Núcleos de vapor', 'd4d223367a2042b44d465141b7c4472b'),
    'raw_food': ('Comida cruda', '75b678b189c733980146920c17985216'),
    'food_rations': ('Raciones', 'febc57fb946bf4907b48b98b421b7e06'),
    'wooden_materials': ('Perfiles estructurales', '07b72ff55ba802847c440625a83313b9'),
    'steel_plates': ('Aleaciones de acero', '70d293b013abfa917740e9288fac3f55'),
    'steam_tools': ('Intercambiadores de vapor', '8a6c636316bf2186d44671d9f1ae484c')
}
BUILDERS = {'wooden_materials', 'steel_plates', 'steam_tools'}
SCENARIOS = {'all': 'Todos, incluido Infinito', 'DEFAULT': 'Un nuevo hogar', 'TechHaven': 'Las arcas',
             'REFUGEES': 'Los refugiados', 'WINTERHOME': 'La caída de Invernia',
             'BUILDERS': 'El último otoño', 'Reconquest': 'Al límite'}
RATES = {
    'research': ('Investigación', 'Divide las horas de las tecnologías activas y sus niveles.'),
    'gathering': ('Recolección', 'Multiplica el ritmo en los puestos y aserraderos del perfil.'),
    'production': ('Producción', 'Multiplica las unidades obtenidas por receta, sin cambiar el consumo.'),
    'capacity': ('Depósitos', 'Amplía el espacio de los dos tipos de depósito de recursos.'),
    'construction': ('Construcción', 'Divide las horas de obra sin modificar los costes.')
}
REPEATS = [1, 3, 7, 14, 30]
# Plantilla de elección limpia utilizada por FrostEditor/Trees/Stories.js.
DILEMMA = 'ae5cb5dd8ece8a9dba4f1ce32bfb22e1'
# Directorio predeterminado Utility - General de GameEvents (Steam 20303936).
EVENT = '350835aaa421dc843449be7425259715'


def guid(name):
    return uuid.uuid5(uuid.NAMESPACE_URL, 'FrostTrainer/1/' + name).hex


def save(state):
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w') as archive:
        item = zipfile.ZipInfo(SAVED, (2026, 12, 22, 0, 0, 0))
        item.create_system = 3
        archive.writestr(item, encode(state), zipfile.ZIP_DEFLATED)
    return out.getvalue()


def restore(raw):
    require(0 < len(raw) <= 8192, 'Abre el ZIP de ajustes de FrostTrainer.')
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        items = archive.infolist()
        require(len(items) == 1, 'Se requiere el ZIP de ajustes, distinto del mod.')
        item = items[0]
        require(item.orig_filename == SAVED and item.compress_type in (0, 8)
                and not item.flag_bits & 1 and 0 < item.file_size <= 4096
                and stat.S_IFMT(item.external_attr >> 16) in (0, stat.S_IFREG),
                'El ZIP de ajustes contiene un archivo incompatible.')
        try:
            return api.parse_json(archive.read(item))
        except RecursionError as exc:
            raise ValueError('Demasiados niveles en el archivo de ajustes.') from exc


def integer(value, options):
    return type(value) is int and value in options


def material_change(resource, amount, capacity):
    # 4 equivale a ≥ y 3 a ≤. Tope base conservador incluso si hay depósitos extra.
    condition = dict(kind='IntegerComparisonExpression',
                     left=dict(kind='FrostpunkResourceAmountExpression', resource=resource),
                     comparison=4 if amount < 0 else 3,
                     right=dict(kind='ConstantIntegerExpression', value=max(0, capacity if amount > 0 else 0) - amount))
    effect = dict(kind='FrostpunkChangeResourcesEffect', resource=resource, change_type=0,
                  addition=dict(kind='ConstantIntegerExpression', value=amount),
                  multiplier=dict(kind='ConstantFloatExpression', value=1))
    return condition, effect


def morale_change(points):
    # Selector y razón de HopeUp. Se conserva el factor unitario y el descontento.
    return dict(kind='FrostpunkModifySocialAttitudesEffect', difficulty=False,
                citizens=dict(kind='FrostpunkAllAgentsSelector', agent=0, dead=2, absent=0),
                hope=dict(change=points / 100, factor=1, duration=dict(value=0, unit=2),
                          reason='fffe6460077e5ea9a34af8f3aaf6acb9'),
                discontent=dict(change=0, duration=dict(value=3, unit=1), reason='0' * 32))


class Tool:
    def __init__(self):
        profile = api.read_json(RUNTIME / 'GameplayProfile.json')
        self.profile = api.identity(profile)
        self.groups = {k: {} for k in RATES}
        for key, (_, _, _, base) in profile['fields'].items():
            _, group, resource = key.split('.')
            if group in self.groups and (group != 'construction' or resource == 'hours'):
                self.groups[group][key] = base
        self.trees = api.read_json(RUNTIME / 'TreeProfile.json')
        tables = self.read_tables('tech', 'campaign')
        techs = tree_tables.parse_tech(tables['tech'])['entries']
        self.groups['research'] = {t['id']: t['hours'] for t in techs if t['state'] == 1 and t['hours'] > 0}
        scenarios = tree_scenarios.parse(tables['campaign'])
        self.scenarios = {s['name']: s['id'] for s in scenarios['scenarios'] if s['enabled']}
        require(set(self.scenarios) == SCENARIOS.keys() - {'all'} and all(self.groups.values()),
                'Las tablas de este juego no coinciden con el perfil b12.')
        self.limits = {row['name']: {x['resource']: x['amount'] for x in row['amounts']}
                       for row in scenarios['capacities']}
        self.resources = {}
        for key, (title, resource) in MATERIALS.items():
            builders = key in BUILDERS
            steps = [0, 1, 5] if builders or key == 'steam_cores' else [-50, 0, 50, 100]
            cap = min(self.limits[name][resource] for name in ('Default', 'Builders'))
            require(cap >= max(steps), 'Capacidad incompatible.')
            self.resources[key] = dict(title=title, builders=builders, steps=steps, limit=cap)
        self.base = dict(schema='FrostTrainer/1', profile=self.profile, scenario='all',
                         rates=dict.fromkeys(RATES, 1), resources=dict.fromkeys(MATERIALS, 0),
                         hope=0, day=1, hour=12, repeat=1)

    def read_tables(self, *names):
        keys = {name: frosttrees.TABLE[name] for name in names}
        original = gp.members(HOME, self.trees, dict.fromkeys(keys.values(), []))['common']
        return {name: original[int(key, 16)] for name, key in keys.items()}

    def validate(self, state):
        require(isinstance(state, dict) and state.keys() == self.base.keys()
                and state['schema'] == self.base['schema'] and state['profile'] == self.profile,
                'Versión o perfil de ajustes incompatible.')
        rates, resources = state['rates'], state['resources']
        require(isinstance(rates, dict) and rates.keys() == RATES.keys()
                and all(integer(v, (1, 2, 4)) for v in rates.values()), 'Multiplicador no admitido.')
        require(isinstance(state['scenario'], str) and state['scenario'] in SCENARIOS
                and integer(state['day'], range(1, 1000)) and integer(state['hour'], range(24))
                and integer(state['repeat'], REPEATS) and integer(state['hope'], (0, 5, 10)),
                'Revisa la campaña, el horario y el ánimo.')
        require(isinstance(resources, dict) and resources.keys() == MATERIALS.keys()
                and all(integer(v, self.resources[k]['steps']) for k, v in resources.items()),
                'Cantidad o material no admitido.')
        require(state['scenario'] == 'BUILDERS' or not any(resources[k] for k in BUILDERS),
                'Los materiales del generador requieren El último otoño.')

    def aid(self, state):
        # El lector de b12 verifica la tabla y asigna GUID propios a respuestas y disparadores.
        original = tree_dilemmas.parse(self.read_tables('dilemma')['dilemma'])
        source, = [e for d in original['directories'] for e in d['entries'] if e['id'] == DILEMMA]
        seed, = frosttrees.clean(source['choices'])
        require(not any(seed[k] for k in ('conditions', 'show', 'effects', 'outcomes')), 'Plantilla incompatible.')
        choices, checks, supplies, summary = [], [], [], []
        for key, (title, resource) in MATERIALS.items():
            amount = state['resources'][key]
            if amount:
                check, effect = material_change(resource, amount, self.resources[key]['limit'])
                checks.append(check)
                supplies.append(effect)
                summary.append(f'{title} {amount:+d}')
        morale = []
        if state['hope']:
            morale.append(morale_change(state['hope']))
            summary.append(f"Ánimo +{state['hope']}")

        def choice(name, title, effects, conditions):
            choices.append(dict(seed, id=guid(name), name=name, text={'$text': title}, default=not effects,
                                conditions=conditions, effects=effects,
                                disabled={'$text': 'Revisa las existencias y el límite base.'} if conditions else None))

        choice('Apply', 'Aplicar los ajustes', supplies + morale, checks)
        if supplies and morale:
            choice('Supplies', 'Solo materiales', supplies, checks)
            choice('Morale', 'Solo ánimo', morale, [])
        choice('Skip', 'Sin cambios', [], [])
        decision = dict(type='dilemma', id=guid('Aid'), copy=DILEMMA,
                        set=dict(name='FrostTrainerAid', display={'$text': 'FrostTrainer'},
                                 subtitle={'$text': 'Ayuda de la ciudad'}, description={'$text': ' · '.join(summary)},
                                 max_occurrences=state['repeat'], foreground=seed['foreground'], choices=choices))
        times = [dict(kind='FrostpunkTimeEventTrigger', id=guid('Day' + str(d)),
                      moment=dict(day=d, time=dict(hour=state['hour'], minute=0)))
                 for d in range(state['day'], state['day'] + state['repeat'])]
        scope = []
        if state['scenario'] != 'all':
            scope.append(dict(kind='FrostpunkCurrentScenarioCheckExpression', negate=False,
                              scenario=self.scenarios[state['scenario']]))
        event = dict(type='event', id=guid('Schedule'), copy=EVENT,
                     set=dict(name='FrostTrainerSchedule', comments=None, enabled=True, probability=1,
                              triggers=times, conditions=scope,
                              effects=[dict(kind='FrostpunkCreateDilemmaEffect', dilemma=decision['id'])]))
        return [event, decision]

    def export(self, state):
        files, fields, edits = {}, {}, []
        for name, group in self.groups.items():
            rate = state['rates'][name]
            if rate == 1:
                continue
            if name == 'research':
                edits.extend(dict(type='tech', id=key, set=dict(hours=base / rate)) for key, base in group.items())
            else:
                fields.update({key: base / rate if name == 'construction' else base * rate
                               for key, base in group.items()})
        if fields:
            files[mods.GAMEPLAY] = encode(dict(schema='FrostGameplay/1', profile=self.profile,
                                               mods={KEY: dict(enabled=True, changes=fields)}))
        if state['hope'] or any(state['resources'].values()):
            edits.extend(self.aid(state))
        if edits:
            files['Campaigns/' + KEY + '.frosttree.json'] = encode(dict(schema='FrostTrees/1', changes=edits))
        return bundle(KEY, 'FrostTrainer · Ajustes', files)

    def action(self, route, data):
        if route == 'catalog':
            return dict(state=deepcopy(self.base), resources=self.resources, repeats=REPEATS, scenarios=SCENARIOS,
                        rates={k: dict(title=t, help=h, count=len(self.groups[k])) for k, (t, h) in RATES.items()})
        if route == 'open':
            data = restore(data)
        self.validate(data)
        if route == 'save':
            return save(data)
        if route == 'export':
            return self.export(data)
        require(route in ('open', 'edit'), 'Operación no admitida.')
        return dict(state=data)
