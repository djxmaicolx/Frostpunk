"""Empaqueta únicamente los datos necesarios para editar, con la localización instalada."""
from pathlib import Path
import json, re, sqlite3, sys
from collections import defaultdict

src=Path(__file__).resolve().parent
sys.path[:0]=[str(src/'Readers'),str(src)]
import map_export, catalog_export, map_profile
import environment
import construction as c, missions as m, laws, frost
out=Path(sys.argv[1])
def save(file, value):
    (out/file).write_text(json.dumps(value,ensure_ascii=False,allow_nan=False,separators=(',',':')))

lang=laws.translations(laws.resources())
scenarios,_,mission_index,report=m.decode(m.CURRENT,m.resources()[m.CURRENT])
with frost.db_open() as db:
    db.row_factory=sqlite3.Row
    env=environment.parse(frost.load(db.execute("select * from resource where id='71a85fa5'").fetchone()))
degrees={r['id']:int(r['name'].split('_')[0]) for r in env['weathers']}
tech={g:(m.titles(t,lang).get('spanish') or [t['name']])[0] for g,t in mission_index['tech'].items()}
save('Technologies.json',tech)
presets={}
def initial(x):
    groups=m.describe(x,mission_index,report,lang,True)['setups']
    pop,=groups['populations']
    supplies,=groups['resources']
    research,=groups['technologies']
    weather,=groups['weather']
    t=x['time']
    changes=[v for v in weather['record']['changes'] if v['day']==1 and
             (v['time']['hour'],v['time']['minute']) <= (t['hour'],t['minute'])]
    return dict(scenario=x['id'],mode='campaign',hour=t['hour'],minute=t['minute'],
        temperature=degrees[changes[-1]['weather']],
        population={v['name']:v['count'] for v in pop['distribution']},
        supplies={v['name']:v['amount'] for v in supplies['amounts']},
        available=sorted({v['id'] for v in research['tech_set']['entries']}),
        researched=sorted(v['id'] for v in research['starting']),buildings={})
cities={x['id']:x['scene'] for x in scenarios['cities']}
titles=defaultdict(dict)
for x in scenarios['scenarios']:
    if x['enabled']:
        presets[cities[x['cities'][0]]]=initial(x)
        titles[cities[x['cities'][0]]]['campaign']=m.titles(x,lang)['spanish'][0]
with frost.db_open() as db:
    db.row_factory=sqlite3.Row
    raw=frost.load(db.execute("select * from resource where pack='common' and resolved like '%endlessmodeconfig.bin'").fetchone())
# Referencia de ciudad y clave de localización contiguas en el perfil 1.6.1.
for q in re.finditer(rb'@Generated/EndlessModeConfig/Endless modes/([^/]+)/Maps/[^/]+/Display name',raw):
    key=cities[raw[q.start()-34:q.start()-18].hex()]
    titles[key][q[1].decode()]=lang['spanish'][q[0][1:]][0]
assert len(titles)==14 and sum(map(len,titles.values()))==30
def kind(template,entity):
    # Las mallas sueltas de restos de metal, carbón y madera no son yacimientos.
    if entity==1:return 'Decoración'
    assert entity==1281
    if template.startswith('RES_Pickable_'):
        for family,title in [('Wood','Madera'),('Coal','Carbón'),('Steel','Acero'),('SteamCore','Núcleos de vapor')]:
            if template.startswith('RES_Pickable_'+family):return title
        raise ValueError(template)
    if template.startswith('RES_Underground_Wood'):return 'Madera subterránea'
    if template.startswith('RES_Coal_4'):return 'Veta de carbón'
    if template.startswith('RES_Steel_') or template=='RES_Steel':return 'Mineral de hierro'
    if template.startswith(('RES_Wood_','RES_Forest_')):return 'Árboles'
    return 'Restos'
maps=[]
for key,v in map_export.run().items():
    coords={g:[x,z] for g,_,_,x,y,z,_ in v['points']}
    points=[]
    for g,n,_,x,y,z,edit in v['points']:
        if not edit:continue
        resource=v['resources'][g]
        points.append(dict(id=g,kind=kind(resource['template'],resource['entity']),pos=coords[g],
                           mask=resource['mask'],local=resource['local']))
    rings=[ [coords[g] for g in ring] for graph in v['loops'] for ring in graph ]
    landmarks=[]
    for g,n,*_ in v['points']:
        label=None
        if n in ('Generator_000','Generator_Builders_000'): label='Generador'
        if re.fullmatch(r'Stockpiles_\d+',n): label='Almacén'
        if n.startswith('PrimarySurvivorsSpawnFlag'): label='Llegada'
        if label: landmarks.append(dict(id=g,name=label,pos=coords[g]))
    maps.append(dict(id=key,variants=v["variants"],info=v['info'],preset=presets.get(v['name']),landmarks=landmarks,titles=titles[v['name']],sha=v['sha'],rings=rings,points=points))
assert sum(len(v['points']) for v in maps)==4978
assert not any(p['local'] for v in maps for p in v['points'])
save('Maps.json',maps)

recipes={
'Manufacture Scaffoldings':'Perfiles estructurales','ManufactureSteelPlate':'Placas de acero','Factory Pipe':'Intercambiadores de vapor',
'Automatons':'Autómatas','CheaperAutomatons':'Autómatas económicos','Augmentation_parts':'Prótesis',
'Canteen_FoodRations_biowaste':'Raciones con aditivos','Canteen_FoodRations_soup':'Sopa',
'Canteen_FoodRations_standard':'Raciones normales','Canteen_FoodRations_better':'Raciones abundantes',
'Canteen_FoodRations_gruel':'Gachas','Vault_Steel':'Almacén militar · acero',
'Vault_SteamCores':'Almacén militar · núcleos de vapor','Vault_SteamCoresUpgraded':'Almacén militar · núcleos mejorados',
'Vault_Multitasking':'Almacén militar · producción simultánea','FishingHarbor1':'Puerto de pescadores',
'FishingHarbor2':'Puerto de pescadores avanzado','Fishing Docks':'Muelles de pesca','Fishing Docks2':'Muelles de pesca mejorados',
'CharcoalKiln_Coal':'Carbón vegetal','CharcoalKiln_Coal2':'Carbón vegetal II','CharcoalKiln_Coal3':'Carbón vegetal III',
'SteamPlantation_Food':'Alimentos de invernadero industrial','Plantation_Food':'Alimentos de invernadero'}
_,idx,building_report=c.decode(c.CURRENT,c.resources()[c.CURRENT])
catalog=json.loads(json.dumps(catalog_export.export(),sort_keys=True))
for guid,o in catalog['objects'].items():
    n=o['name']
    o['visible']=o.get('enabled',True) and 'debug' not in n.lower()
    if not o['visible']:
        o.update(name='Elemento inactivo',category='');continue
    if n.startswith('recipe/'):
        base=re.sub(r'^recipe/(?:\[\w+\]\s*)?','',n)
        base=re.sub(r'(_upgraded2?|\s*-\s*cheaper)$','',base)
        suffix=' · coste reducido' if 'cheaper' in n else ' III' if n.endswith('_upgraded2') else ' II' if n.endswith('_upgraded') else ''
        o.update(name=recipes[base]+suffix,category='Recetas')
    else:
        def title(t):return c.citizens.texts(t,lang)['spanish'][0].strip()
        name=title(idx['templates'][guid]['components']['building'])
        group=title(idx['tabs'][idx['entries'][guid]['tab']]).replace('Publico','Público')
        if n.endswith('_Endless'):name+=' · Infinito'
        elif n.startswith('[Builders]') or n.startswith('Gen0'):name+=' · El último otoño'
        elif n.endswith('_Winterhome'):name+=' · La caída de Invernia'
        o.update(name=name,category=group)
seen=defaultdict(list)
for o in catalog['objects'].values():
    if o['visible']:seen[o['category'],o['name']].append(o)
for items in seen.values():
    if len(items)>1:
        for i,o in enumerate(items):o['name']+=' · variante '+str(i+1)
catalog['objects']={g:o for g,o in catalog['objects'].items() if o['visible']}
for o in catalog['objects'].values():
    if o['name'] in ('Agitador','Fundición'):o['name']+=' · '+o['category']
scenes=map_export.scenes
codec=scenes.entities.Codec(scenes.profile.schema())
with frost.db_open() as db:
    db.row_factory=sqlite3.Row
    import building_cards
    save('BuildingCards.json',building_cards.generate(db,out,idx,building_report,catalog,lang,tech))
    save('Catalog.json',catalog)
    catalog=scenes.templates(db)
    models={g['binaryscene']['id']:scenes.read_scene(g['binaryscene'],codec,catalog)
            for key,g in scenes.inventory(db).items() if key.startswith('citymaps/')}
    assets,_=map_profile.assets(db,models,codec)
    save('ExportableAssets.json',sorted(key for key,spec in assets.items() if spec))
    save('Construction.json',map_profile.construction(db,codec,models,assets))
