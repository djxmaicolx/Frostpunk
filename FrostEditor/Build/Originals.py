"""Inventario y relaciones de consulta. No escribe en el juego ni en los proyectos."""
import json, os, re, sqlite3, sys
from pathlib import Path
from collections import Counter,defaultdict
src=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(src/'Readers'),str(src)]
import config_index, supplement
import scenarios,selection,frost,entities,ui,scene_profile,resource_names,building_cards
out=Path(sys.argv[1]).resolve(strict=True)
res=out if (out/'Index.sqlite').is_file() else Path(os.environ['FROSTEDITOR_RESOURCES'])
os.environ['FROST_INDEX']=str(res/'Index.sqlite')
db=frost.db_open()
db.row_factory=sqlite3.Row
cards=json.loads((res/'BuildingCards.json').read_bytes())
catalog=json.loads((res/'Catalog.json').read_bytes())['objects']
rules=json.loads((out/'BuildingLogic.json').read_bytes())
schema=dict(scene_profile.schema())
schema.update(json.loads((src/'Readers/BuildingLayout.json').read_bytes()))
codec=entities.Codec(schema)
rows={}
refs=defaultdict(list)
routes={}
icons={}
def record(key,label,kind,member,variant='',base=''):
    assert key not in rows,key
    rows[key]=dict(name=label or key,kind=str(kind),member=member or '',variant=variant,base=base,edges=[])
    return rows[key]
def edge(r,group,name,value):
    r['edges'].append([group,str(name),str(value)])
def summarize(obj):
    if isinstance(obj,dict):
        return ' · '.join(str(k)+' '+summarize(v) for k,v in obj.items() if not k.startswith('$') and k not in ('at','end','codec','comments','icon','error_text') and v not in ([],{},None,'','0'*32))
    if isinstance(obj,list):return ' / '.join(map(summarize,obj))
    return str(obj).removeprefix('Frostpunk')
def fields(r,data):
    for k,v in data.items():
        if k.startswith('$') or k in ('id','name','at','end','codec','comments','icon','entries','GUID','Elements','Element groups') or v in (None,'',[],{},'0'*32):continue
        group={'conditions':'Condición','requirements':'Condición','triggers':'Evento','effects':'Acción','products':'Producción','cost':'Consumo','show':'Visibilidad','success':'Éxito','failure':'Fallo','objectives':'Objetivo','enabled':'Estado','timeout':'Plazo','initial':'Inicio'}.get(k,'Datos')
        for item in v if isinstance(v,list) else [v]:
            value=summarize(item)
            if value:edge(r,group,k,value)
def read(pack,key):return frost.ARCHIVE.unpack(pack,key)
patch=supplement.read()
patched=bool(patch['templates'])
templates=resource_names.template_index(patch['templates'][0xfdf27723] if patched else read('templates','fdf27723'))
base={r['key']:r for r in db.execute('select * from template')}
assert len(base)==6292 and len(templates)==(6304 if patched else 6292) and base.keys() <= {t['key'] for t in templates.values()}
for t in templates.values():
    key=t['key']
    item=base.get(key)
    if item: member=item['id']
    else:
        member,=[f'{i:08x}' for i,b in patch['templates'].items() if b[:16].hex()==key]
    r=record(key,t['name'],'Plantilla '+str(t['kind']),member)
    if key in cards:r['name']=catalog[key]['name']
sets=codec.parse(read('common',frost.key('componentsets.bin')),'ComponentSetContainer')['Component sets']
groups={v['GUID']:v for v in sets}
by_file={r['member']:k for k,r in rows.items()}
added=[dict(id='faefc19a',key=k,label='Statue',kind=1281) for k,v in cards.items() if v['template']=='Statue']
assert len(added)==int(patched)
selectors={}
appearances=defaultdict(list)
for v in [*entities.inventory(db),*added]:
    raw=patch['templates'].get(int(v['id'],16)) or frost.load(v)
    model=codec.decode_template(raw,v)
    assert codec.serialize(model)==raw
    obj=model['body']
    r=rows[v['key']]
    if v['kind']==2:
        edge(r,'Geometría','Límites de la bandera',obj['Static bounding box'])
        edge(r,'Geometría','Escala',obj['Size'])
    components=list(obj.get('Components',[]))
    todo=list(obj.get('Component sets',[]))
    seen=set()
    while todo:
        key=todo.pop(0)
        if key in seen:continue
        seen.add(key)
        group=groups[key]
        edge(r,'Conjunto',group['Name'],key)
        components+=group['Components']
        todo+=group['Component sets']
    typed={}
    for c in components:
        typed.setdefault(building_cards.short(c['$type']),c)
    types=set(typed)
    custom=typed.get('Selection',{}).get('Custom selection subpanel',-1)
    if 'Citizen' in typed:
        for node in typed.get('CompoundElementReplacer',{}).get('Variants',[]):
            for sub in node['Subvariants']:
                appearances[sub['Source compound']].append((v['key'],summarize(sub['Conditions'])))
    if 'Selection' in types or v['key'] in cards or types & {'ExpeditionSite','ExpeditionUnloadPoint','OutpostTransport','SurvivorGroup','City','WorldMapEntity','DestructableDoodad'}:
        route=selection.world(types)
        if route is None and ('Selection' in types or v['key'] in cards or 'DestructableDoodad' in types):
            route=selection.city(types,custom,home=selection.has_home(typed),
                remove_costs=bool(typed.get('BurialPlace',{}).get('Remove single body costs')))
        if route:
            selectors[v['key']]=route
            if 'Building' in types:
                edge(r,'Selección condicional','BuildingWork','UI-BUILDING_WORK_SITE')
            if types & {'Agent','Citizen'}:
                edge(r,'Selección condicional','Dos o más agentes','UI-MULTIPLE_CITIZENS')
            if 'SettlementSlot' in types:
                edge(r,'Selección condicional','Tras explorar','UI-'+selection.world(types,explored=True))
            if 'OutpostTransport' in types:
                edge(r,'Selección condicional','Transporte de asentamiento habilitado','UI-'+selection.world(types,transport_enabled=True))
    for c in components:
        kind=building_cards.short(c['$type'])
        if 'Icon tile' in c and kind in ('Building','ResourceSource'):icons[v['key']]=c['Icon tile']
        edge(r,'Componente',kind,c.get('GUID',''))
        if kind in ('Animation','SoundSource','TimedAppearance','AppearanceOverlay'):continue
        for field,value in c.items():
            if field.startswith('$') or field=='GUID' or value in (None,[],{},'','0'*32):continue
            summary=summarize(value)
            if summary:edge(r,kind,field,summary)
    for part in [e for group in [obj,*obj.get('Element groups',[])] for e in group.get('Elements',[])]:
        ref=part['Template name']
        target=frost.key(ref.lower().replace(chr(92),'/')+'.binarytemplate') if ref else ''
        guid=by_file.get(target,'')
        edge(r,'Elemento',part['Name'],ref+(' · '+guid if guid else ''))
        if guid:edge(rows[guid],'Elemento de',r['name'],v['key'])
for key,parents in appearances.items():
    if key not in rows:continue
    for parent,condition in parents:
        edge(rows[key],'Apariencia de ciudadano',condition,parent)
        edge(rows[parent],'Apariencia condicional',condition,key)
    if key in selectors and selectors[key]=='GENERIC_ENTITY':
        selectors[key]='CITIZEN'
from Build import PanelResources
PanelResources.index(db,codec,rows,edge,patch,base)
# Resolver cada referencia por miembro y nombre de subreceta, no por el texto del alias EXT_.
screens={}
for v in db.execute('select * from template where kind=10'):
    raw=patch['templates'].get(int(v['id'],16)) or read('templates',v['id'])
    model=ui.parse(raw)
    assert ui.serialize(model)==raw
    screens[v['id']]=model['screen']
    r=rows[v['key']]
    edge(r,'Receta raíz',model['screen']['name'] or model['screen']['class_name'],model['screen']['offset'])
    for n in ui.walk(model['screen']):
        owner=n['properties']['Class name']['value']
        if owner:edge(r,'Clase nativa',n['name'] or n['class_name'],owner+' · '+str(n['offset']))
        if n['events']:edge(r,'Evento',n['name'],', '.join(map(str,n['events'])))
        if n['class_name']=='UIExternRecipe':edge(r,'Receta',n['name'],n['properties']['Sub recipe name']['value'])
        texture=n['properties'].get('Texture',{}).get('value')
        if texture and not n['properties']['Disabled']['value']:
            target=frost.key(texture.lower().replace(chr(92),'/').removesuffix('.dds')+'.texture')
            if target in frost.ARCHIVE.entries('textures-s3'):
                edge(r,'Textura',n['name'] or str(n['offset']),texture+' · '+target)
for member,screen in screens.items():
    for n in ui.walk(screen):
        if n['class_name']!='UIExternRecipe' or n['properties']['Disabled']['value']:continue
        from Build.PanelTree import external
        target,recipe=external(screens,n)
        if recipe:
            edge(rows[by_file[target]],'Subreceta usada por',recipe['name'],by_file[member])
from Build import PanelTree
def expand(node):
    return PanelTree.expand(screens,node)
from Build.PanelRecipes import generate,selections,land
scenario_source=scenarios.parse(patch['common'].get(0xe4b887d4,read('common','e4b887d4')))
overrides=scenario_source['overrides']
variant_names={v['id']:building_cards.SCENARIOS[v['name']] for v in overrides}
scenario_map={v['id']:variant_names[v['overrides']] for v in scenario_source['scenarios'] if v['overrides'] in variant_names}
routes=generate(screens,expand,cards,icons,db,out,selectors)
selections(routes,rows,db,out,cards,selectors,overrides)
(out/'PanelArt/Scenarios.json').write_text(json.dumps(scenario_map,ensure_ascii=False))
for name,route in routes.items():
    r=record('UI-'+name,name,'Panel de selección','b30fcbf7' if list(routes).index(name)<58 else '6df966a9')
    info=route['registration']
    if info:
        edge(r,'Registro nativo',info['owner'],info['site']+' · '+str(info['slot']))
    else:
        edge(r,'Registro nativo','Solo receta','Ausente en ambos selectores de 381A9DB7')
    for button in route['buttons']:
        path=button['name']+' · '+button['node']+' · '+'.'.join(map(str,button['path']))
        if init:=button['initializer']:
            edge(r,'Inicialización sin acción',button['name'],init['owner']+' · '+init['site']+' · '+path)
        pointer=button.get('pointer')
        if not button['receivers'] and not pointer:
            edge(r,'Sin receptor demostrado',button['name'],path)
        if pointer:
            for tip in pointer['tips']:
                edge(r,'Ayuda del puntero',button['name'],tip['text']+' · '+tip['key']+' · '+tip['site']+' · '+path)
            for link in pointer['receivers']:
                event='Entrada del puntero' if link['event']==7 else 'Salida del puntero'
                edge(r,'Receptor nativo',button['name'],event+' · '+link['owner']+'::'+link['method']+
                     ' · '+link['address']+' · '+link['calls'][0]+' · '+path)
            if not button['receivers']:
                edge(r,'Clic sin resolver',button['name'],'Solo hay evidencia de ayuda al pasar el puntero. '+path)
        for link in button['receivers']:
            method=link['owner']+'::'+link['method']
            edge(r,'Receptor nativo',button['name'],method+' · '+link['address']+' · '+path)
            for call in link['calls']:edge(r,'Llamada directa de '+link['method'],call,link['address'])
    for tab,nodes in route['widgets'].items():
        for node in nodes:
            if node['kind'] in ('Button','Table','Extern','Layout','Text','ScrollPane') and node['name']:
                edge(r,tab,node['name'],node['text'] or node['kind'])
for key,v in cards.items():
    edge(rows[key],'Panel de selección',v['panel'],'UI-'+v['panel'])
    for tab in v['tabs']:
        for control in routes[v['panel']]['widgets'][tab]:
            if control['kind']=='Button' and control['name']:edge(rows[key],'Control · '+tab,control['name'],control['text'] or 'Transición por contrastar')
configs={}
for k in 'abilities blueprints gameevents modifiers effects dilemmas society population environment unlocks quests messages agentstatistics economy difficulty tutorial buildings scenarios technologies'.split():
    m=__import__({'agentstatistics':'agent_statistics','technologies':'community_tech'}.get(k,k))
    data=frost.configs(k)[k]
    raw=patch['common'].get(int(data['id'],16),frost.load(data))
    d=m.parse(raw) if k!='technologies' else {'entries':m.parse(raw,'mac')[0]}
    configs[k]=d
    if k=='scenarios':assert d==scenario_source
    def collect(obj,path):
        if isinstance(obj,list):
            for i,v in enumerate(obj):collect(v,path+'['+str(i)+']')
        elif isinstance(obj,dict):
            gid=obj.get('id') if k!='technologies' or '.' not in path else None
            if isinstance(gid,str) and re.fullmatch('[a-f0-9]{32}',gid) and gid!='0'*32:
                identity=gid if gid not in rows else k+'/'+path+'/'+gid
                r=record(identity,obj.get('name') or obj.get('kind') or path,k+' · '+path.split('[')[0],data['id'])
                fields(r,obj)
                for entry in obj.get('entries',[]):
                    if isinstance(entry,dict) and 'id' in entry:edge(r,'Entrada',entry.get('name',path),entry['id'])
                if gid in catalog:r['name']=catalog[gid]['name']
                for target in sorted(set(re.findall('[0-9a-f]{32}',str(obj)))-{gid,'0'*32}):
                    if target in base or target in catalog:refs[target].append((k,r['name'],identity))
            for field,value in obj.items():
                if isinstance(value,(list,dict)):collect(value,path+'.'+field if path else field)
    collect(d,'')
# Los enlaces se reconstruyen y cotejan con los miembros locales de Steam antes del suplemento.
original_nodes,original_links=config_index.index(base)
owners={}
for node in original_nodes:
    name=node['config']
    parent=owners.get(node['parent'])
    nid=node['nid']
    key=node['guid']
    if not parent or key or node['name']:
        key=key or 'F4-'+str(nid)
        if key not in rows:
            record(key,node['name'] or node['kind'],name+' · '+(node['field'] or 'Config'),node['resource'])
        if parent and key!=parent:
            edge(rows[parent],node['field'] or 'F4',node['name'] or node['kind'],key)
            edge(rows[key],'Declarado en '+name,node['field'] or node['kind'],parent)
    else:
        key=parent
        label=node['field'] or 'F4'
        if node['slot'] is not None:label+=' ['+str(node['slot'])+']'
        edge(rows[key],'F4 · '+label.split(' [')[0],node['kind'],'Steam '+node['resource']+' +'+str(node['start'])+' · '+label)
    owners[nid]=key
for link in original_links:
    owner=owners[link['nid']]
    target=link['guid']
    edge(rows[owner],'Enlace · '+link['status'],link['field'],target+' · '+(link['expected'] or link['status'])+' · Steam +'+str(link['offset']))
    if target in rows and target!=owner:
        edge(rows[target],'Uso · '+link['config'],link['field'],rows[owner]['name']+' · '+owner)
del original_nodes,original_links,owners
for target,links in refs.items():
    for k,label,identity in links:edge(rows[target],'Referencia · '+k,label,identity)
assert set(catalog)<=rows.keys(),set(catalog)-rows.keys()
for g in configs['scenarios']['overrides']:
    for change in g['entries']:
        key=change['template']
        scenario=building_cards.SCENARIOS[g['name']]
        orig=rows[key]
        r=record(key+'@'+scenario,orig['name'],orig['kind'],'e4b887d4',scenario,key)
        replaced={building_cards.short(c['kind']) for c in change['components']}
        r['edges']=[e for e in orig['edges'] if e[0] not in replaced and not(e[0]=='Componente' and e[1] in replaced)]
        for c in change['components']:
            kind=building_cards.short(c['kind'])
            edge(r,'Componente',kind,c['id'])
            edge(r,'Sustitución',kind,summarize(c))
        for group in change['sets']:edge(r,'Conjunto de escenario',groups.get(group,{}).get('Name',group),group)
for key,card in cards.items():
    for v in card['variants']:
        sc=v['scenario']
        r=rows[key+('@'+sc if sc else '')]
        nodes=[['Condición','Construcción',v['access']]]+[['Condición','Requisito',x] for x in v['requirements']]
        nodes+=[['Acción','Habilidad',x] for x in v['actions']]+[['Estado','Propiedad',x] for x in v['facts']]
        nodes+=[['Construcción',k,str(a)] for k,a in sorted(v['costs'].items())]
        nodes+=rules[key][sc]
        if not sc:
            for event,state in {'MedicalPost':[('+1 ingeniero','1/5 · requiere calle'),('−1 ingeniero','0/5')],'Ambulatorium':[('+1 ingeniero','1/10'),('−1 ingeniero','0/10')],'House':[('Apagar','0/10'),('Encender','Reocupación')],'Tent':[('Apagar','Desalojo')],'SteamHub':[('Cambiar horario','24 h ↔ 08–18') ]}.get(card['template'],[]):
                nodes.insert(0,['Evento observado · b7',event,state])
        r['edges']=nodes+r['edges']
        if sc:
            r['edges'].sort(key=lambda e:e[0]!='Sustitución')
# Las variantes gráficas enlazan a la plantilla que las declara. No se asigna
# a una malla el comportamiento de un propietario por similitud de nombre.
for key,r in list(rows.items()):
    if not r['kind'].startswith('Plantilla '):continue
    for group,field,value in list(r['edges']):
        if group in ('Componente','Elemento','Conjunto','Plantilla gráfica') or group.startswith(('Uso','Usado por','Referencia')):continue
        for match in sorted(set(re.findall('[0-9a-f]{32}',value+' '+field))):
            if match in rows and match!=key and match!='0'*32:
                edge(rows[match],'Uso en plantilla',r['name'],key)

PanelResources.behavior_trees(rows,edge,patch)
land(db,res,rows,record,edge)
print(len(rows),Counter(r['kind'].split(' · ')[0] for r in rows.values()),len(routes))
import TestCityRules
TestCityRules.generate(configs,cards,rows,out)
for name,obj in [('OriginalIndex',rows),('NativeRoutes',routes)]:
    (out/(name+'.json')).write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':'),allow_nan=False))
