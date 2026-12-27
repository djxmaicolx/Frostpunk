"""Recomponer ZIP y cotejar el banco de autoría. El cruce por operación se hace en CheckCoverage."""
import os,sys,hashlib,subprocess,csv,json,sqlite3,tempfile,zipfile,collections
from pathlib import Path
src=Path(__file__).resolve().parents[1]
corpus=Path(os.environ['FROST_MATRIX_OUTPUT'])
code=Path(os.environ['FROSTEDITOR_CODE'])
data=Path(os.environ['FROSTEDITOR_RESOURCES'])
app=Path(os.environ['FROSTPUNK_APP'])
framework=app.parent/'FrostFramework'
root=Path(sys.argv[1]).resolve(strict=True)
def digest(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def load(path):return json.loads(path.read_bytes())
def table(path):
    with path.open() as f:return list(csv.reader(f,delimiter='\t'))
def save(suffix,rows):
    with (root/('FrostEditor-dev1'+suffix+'.tsv')).open('w') as f:
        csv.writer(f,delimiter='\t',lineterminator='\n').writerows(rows)
sys.path.insert(0,str(src/'Build'))
from CheckTypeBank import activate,check_package,check_kitchen_project
tool=activate(data)
import integration,mods,gameplay_resources as gp,frostupdates,ui
layer=frostupdates.load(framework)
panels=load(data/'PanelArt/BuildingRoutes.json')
cases={}
def run_pair(plan):
    ordered=sorted(plan,key=lambda x:x['behavior']['sheet'],reverse=True)
    assert [v['behavior']['sheet'] for v in ordered]==['Operación','Cirugía']
    ents=[dict(id=str(i+1),template=v['behavior']['template']) for i,v in enumerate(ordered)]
    frames=[dict(city='test',entities=ents,temperature=-20,minutes=m,paused=i!=1,coal=100,steel=50,wood=50,rawFood=50,foodRations=50,steamCores=1,canSpend=False) for i,m in enumerate([0,5,5])]
    frames[-1]['action']=dict(mod=ordered[0]['id'],id='1',event='reset')
    lab=subprocess.run([code/'BehaviorLab'],input=json.dumps(dict(mods=ordered,frames=frames)).encode(),capture_output=True,check=True)
    out=json.loads(lab.stdout)
    assert not out['errors'],out['errors']
    pairs=[{x['id']:int(x['lines'][0].split()[-1]) for x in frame['panels']} for frame in out['results']]
    print('Dos tipos, un plan, tres muestras',pairs,flush=True)
    assert pairs==[{'1':0,'2':0},{'1':1,'2':7},{'1':0,'2':7}]
def run_kitchens(plan,types,spec,payload,project,mod):
    """Reproducir la prueba A/B/A de ChecksTrialTypes usando el plan extraído del ZIP."""
    import frostmesh,frostbuilding
    owners={m['behavior']['sheet']:m for m in plan}
    assert set(owners)=={'Cobre','Doble'} and len({t['base'] for t in types})==1
    by_id={t['id']:t for t in types}
    models=frostmesh.models(spec['content'])
    assert len(models)==2 and set(models)=={t['asset'] for t in types}
    assert len({spec['content'][pair[0]] for pair in models.values()})==2
    assert not any(n.startswith('Maps/') for n in spec['content'])
    check_kitchen_project(project,mod,spec,models,types,payload)
    entities=[]
    for i,(sheet,title,button,description) in enumerate((
        ('Cobre','Cocina de cobre','Aportar tabla','Cocina comunitaria con una caldera de cobre.'),
        ('Doble','Comedor doble','Aportar par','Convierte alimentos crudos en raciones.'))):
        doc=owners[sheet]['behavior']
        row=by_id[doc['template']]
        assert row['title']==title==doc['panel']['title'] and row['description']==description
        assert doc['panel']['buttons']==[dict(label=button,event='make')]
        token=integration.sha(('FrostMesh/1/'+spec['id']+'/'+row['asset']).encode())
        name='graphics/ff_'+token[:24]+'_1.binarytemplate'
        assert frostbuilding.murmur2(name.encode()) in payload['templates']
        for j in range(2):entities.append(dict(id=str(2*i+j+1),template=row['id']))
    frames=[]
    for minute,wood,sheet,target in [(0,50,None,None),(0,50,'Cobre','1'),(0,51,'Doble','4'),
                                      (0,53,'Cobre','1'),(0,54,'Doble','1'),(60,54,None,None)]:
        frame=dict(city='test',entities=entities,temperature=-20,minutes=minute,paused=minute==0,
                   coal=100,steel=50,wood=wood,woodCapacity=100,rawFood=50,foodRations=50,steamCores=1,canSpend=True)
        if sheet:frame['action']=dict(mod=owners[sheet]['id'],id=target,event='make')
        frames.append(frame)
    lab=subprocess.run([code/'BehaviorLab'],input=json.dumps(dict(mods=plan,frames=frames)).encode(),capture_output=True,check=True)
    out=json.loads(lab.stdout)
    assert not out['errors'],out['errors']
    counters=[[0,0,0,0],[100,0,0,0],[100,0,0,100],[200,0,0,100],[200,0,0,100],[212,12,24,124]]
    for frame,expected,delta in zip(out['results'],counters,[0,1,2,1,0,0],strict=True):
        assert not frame['errors'] and frame['spend']==0
        assert frame.get('change')==(dict(name='wood',delta=delta) if delta else None)
        assert {p['id']:p['lines'] for p in frame['panels']}=={
            str(i+1):['Pedidos '+str(n)] for i,n in enumerate(expected)}
    print('OK · dos modelos, cuatro instancias, A/B/A, acción cruzada ignorada, +4 madera y 60 minutos',flush=True)
def check(path):
    with tempfile.TemporaryDirectory() as work,zipfile.ZipFile(path) as z:
        assert not z.testzip() and len(set(z.namelist()))==len(z.namelist())
        assert all(integration.canonical(n) for n in z.namelist())
        assert sum(i.file_size for i in z.infolist())<8*1024**2
        z.extractall(work)
        mod,=Path(work).resolve().iterdir()
        spec=check_package(mod,z,tool.TYPES_PROFILE)
        contents=list(mods.resolve([(mod,spec)],[]))
        without={key:value for key,value in spec.items() if key!='typesProfile'}
        try:mods.behavior_plan(list(mods.resolve([(mod,without)],[])))
        except Exception as error:assert 'BEHAVIOR_TYPES_PROFILE' in str(error),str(error)
        else:raise AssertionError('Se admitió la lógica sin declarar el perfil')
        plan=json.loads(mods.behavior_plan(contents))['mods']
        docs={v['behavior']['template']:v['behavior'] for v in plan}
        types=load(mod/mods.TYPES)
        assert len(docs)==len(types)==len(set(v['id'] for v in plan))
        payload,report=frostupdates.compose(layer,gp.compile_content(framework,contents,legacy=False))
        assert report['buildingApplied'] and not report['updatePriority']
        tabs=report.get('typeSheets',{})
        assert set(tabs)=={key for key,doc in docs.items() if 'sheet' in doc}
        tool.verify_sheet_routes(report,panels)
        if tabs:
            raw=payload['templates'][0xb30fcbf7]
            doc=ui.parse(raw)
            assert ui.serialize(doc)==raw
            for key,link in tabs.items():
                target,=[n for n in ui.walk(doc['screen']) if n['name']==link['route']]
                tab,=[n for n in ui.walk(target) if n['name']=='FF_'+key]
                title,body=tab['children']
                assert title['properties']['Text']['value']==docs[key]['sheet']
                panel=docs[key]['panel']
                assert len(body['children'])==len(panel['lines'])+len(panel['buttons'])
        if path.name.startswith('logica-'):
            for t in types:
                pair=t['base'],t.get('scenario','Plantilla base')
                assert pair not in cases and t['id'] in tabs
                cases[pair]=[path.name,t['id'],tabs[t['id']]['route']]
        if spec['id']=='cocinas_del_hielo':run_kitchens(plan,types,spec,payload,path.with_suffix('.frostmod'),mod)
        if path.name=='doble.zip' or spec['id']=='cocinas_del_hielo':
            assert not any('Maps/' in n for n in z.namelist())
            if path.name=='doble.zip':run_pair(plan)
            # Modificar solo la extracción efímera. Recalcular el sello de la copia
            # fuerza al lector a comprobar la identidad semántica del destino.
            path_doc=mod/mods.BEHAVIOR
            original=load(path_doc)
            first,second=original['documents']
            original['documents'][first]['template']=second
            path_doc.write_text(json.dumps(original))
            contents[0][2][mods.BEHAVIOR]=digest(path_doc)
            try:mods.behavior_plan(contents)
            except Exception as error:
                assert 'BEHAVIOR_OWNER' in str(error),str(error)
                print('OK · documento dirigido al otro tipo rechazado')
            else:raise AssertionError('Se aceptó el cruce de destinos')
        print(path.name,len(types),'tipos',len(tabs),'pestañas',digest(path),flush=True)
catalog_only=sys.argv[2:]==['--catalog']
if len(sys.argv)>2 and not catalog_only:
    for arg in sys.argv[2:]:check(Path(arg))
    sys.exit(0)
for path in sorted(root.glob('logica-*.zip')):check(path)
assert len(cases)==125
index=load(data/'OriginalIndex.json')
cards=load(data/'BuildingCards.json')
cards.update(load(data/'PanelArt/RevisedCards.json'))
extras=load(data/'PanelArt/Entities.json')
routes=load(data/'NativeRoutes.json')
auth=table(root/'Cobertura.tsv')
catalog={(row[2],row[5]):row for row in auth[1:]}
assert len(catalog)==125 and set(cases)==set(catalog)
assert set(catalog)=={(key,v['scenario'] or 'Plantilla base') for key,r in cards.items() for v in r['variants']}
assert all(cards[key]['panel']==row[7]==panels[key] for (key,_),row in catalog.items())
assert len({r[1] for r in cases.values()})==125
output=[['GUID','variante','perfil','ZIP','tipo','ruta','autoría','persistencia','exportación','partida']]
for (guid,variant),result in sorted(cases.items()):
    assert (guid if variant=='Plantilla base' else guid+'@'+variant) in index
    output.append([guid,variant,'dev1',*result,'VALIDATED','VALIDATED','VALIDATED','PENDING'])
save('-catalogo',output)
print('OK · 125 variantes del banco dev1 · sin prueba en partida')
if catalog_only:sys.exit(0)
check(root/'app/doble.zip')
check(root/'app/panel.zip')
views=collections.defaultdict(list)
for row in table(root/'vistas/Vistas.tsv')[1:]:
    if row[5]=='memoria':
        assert len(row[6])==64 and len(bytes.fromhex(row[6]))==32
    else:
        assert Path(row[5]).name==row[5] and digest(root/'vistas'/row[5])==row[6]
    views[(row[0],row[1])].append(row)
assert sum(map(len,views.values()))==895
assert set(views)==set(catalog)|{(k,v['scenario'] or 'Plantilla base') for k,r in extras.items() for v in r['variants']}
mapped=collections.defaultdict(list)
for asset,guid,source,group,status in table(root/'vistas/Mapa.tsv')[1:]:
    mapped[guid].append(asset+' '+status)
clicks=collections.defaultdict(list)
for key,variant,route,action,state in table(root/'Pulsaciones.tsv')[1:]:
    assert route==views[key,variant][0][2] and state=='OK'
    clicks[key,variant].append(action+' · '+state)
assert set(clicks)==set(views) and sum(map(len,clicks.values()))==1902
assert len(mapped)==31
records=[['id','clase','nombre','miembro','variante','relaciones','eventos observados b7','grafo · siguiente paso','panel estimado','pestañas capturadas','panel · siguiente paso','mapa · sesión local','autoría','ZIP dev1','tipo nuevo','ruta en ZIP','partida','pulsaciones AppKit']]
owners=collections.defaultdict(set)
controls=[['panel','subreceta','clase','control','texto localizado','atlas','caja lógica','estado inicial','paso']]
for name,route in routes.items():
    for tab,nodes in route['widgets'].items():
        for w in nodes:
            if w['kind'] not in ('Button','Table','ScrollPane','Layout','Text','Extern','Picture'):continue
            controls.append([name,tab,w['kind'],w['name'],w['text'].replace('\n',' '),w['art'],','.join(map(str,w['box'])),'oculto' if w['hidden'] else 'declarado','contrastar enlace y estado' if w['kind']=='Button' else 'comprobar visibilidad y disposición'])
by_file=collections.defaultdict(set)
counter=collections.Counter()
for key,r in sorted(index.items()):
    base=r['base'] or key
    variant=r['variant'] or 'Plantilla base'
    pair=(base,variant)
    edges=r['edges']
    data_row=catalog.get(pair)
    card=cards.get(base) or extras.get(base)
    name=card['panel'] if card else ''
    titles=[]
    nextstep=''
    if name:
        owners[name].add(key)
        captures=views.get(pair,[])
        if captures:
            assert all(v[2]==name for v in captures)
            assert set(x[3] for x in captures)==set(routes[name]['pages'])
            titles=[x[3] for x in captures]
            pending=[x[3]+' → '+x[4] for x in captures if x[4]]
            nextstep='Contrastar cabecera, disposición, visibilidad y estados. '+ ' | '.join(pending)
            if base in extras and name!='EXPEDITION_SITE' and not card['variants'][0]['image']:nextstep='Resolver cabecera e interior. '+nextstep
        else:nextstep='Resolver presentación de la sustitución '+variant
    elif r['kind']=='Tierrahelada · Sorteo':nextstep='Resolver sorteo antes de asignar ExpeditionSite'
    elif any(a=='Selection' for a,b,c in edges):
        nextstep='Resolver WorldMap → ExpeditionSite' if any(a=='Componente' and b=='ExpeditionSite' for a,b,c in edges) else 'Resolver Selection → controlador'
    elif key.startswith('UI-'):nextstep='Ver hoja de controles por subreceta'
    else:nextstep='Determinar aplicabilidad según propietario'
    seen=sum(a.startswith('Evento observado') for a,b,c in edges)
    step='Identificar propietario y decodificar relaciones' if not edges else 'Resolver transiciones y orden de ejecución'
    if edges and all(a.startswith(('Uso','Referencia','Elemento de')) for a,b,c in edges):step='Seguir propietario y comprobar lógica propia'
    if r['kind'].startswith('Plantilla '):by_file['templates',r['member']].add(key)
    elif r['kind']=='Tierrahelada · Sorteo':by_file['scenes',r['member']].add(key)
    elif not key.startswith('UI-'):by_file['common',r['member']].add(key)
    if data_row:
        author='Reabierto · '+data_row[8]
        assert pair in cases
    else:author='Pendiente de determinar contrato de edición'
    test='Sesión A/B/A' if data_row else ' | '.join(mapped.get(base,[])) if not r['variant'] else ''
    records.append([key,r['kind'],r['name'],r['member'],variant,len(edges),seen,step,name,' | '.join(titles),nextstep,test,author,*cases.get(pair,['','','']),'Observación b7 parcial' if seen else 'Pendiente',' | '.join(clicks.get(pair,[]))])
    counter.update({'sin relaciones':int(not edges),'con selección':int(any(a=='Selection' for a,b,c in edges)),'rutas estimadas':int(bool(name)),'selección sin ruta':int(not name and any(a=='Selection' for a,b,c in edges))})
assert len([r for r in index.values() if r['kind'].startswith('Plantilla ') and not r['base']])==6304
assert len([r for r in index.values() if r['base']])==13
assert len(routes)==67
native=[['receta','selecciones candidatas','pestañas','botones declarados','siguiente paso']]
for name,route in sorted(routes.items()):
    tabs=route['widgets']
    native.append([name,len(owners[name]),' | '.join(k for k in tabs if k!='header'),sum(w['kind']=='Button' for nodes in tabs.values() for w in nodes),'Resolver selector y comprobar disposición y acciones' if not owners[name] else 'Contrastar controlador y acciones por variante'])
db=sqlite3.connect((Path(os.environ['FROST_REFERENCE_DB']).resolve()).as_uri()+'?mode=ro&immutable=1',uri=True)
assets=[['paquete','id','ruta','sha256 F1','propietarios directos en índice','paso']]
for pack,idx,dat in db.execute('select * from core_package'):
    path=app/'Contents/Resources'/(pack+'.idx')
    assert digest(path)==idx,pack
for pack,id,name,sha in db.execute('select pack,id,name,sha from core_resource order by pack,id'):
    owners=by_file[pack,id]
    assets.append([pack,id,name,sha,len(owners),'Ver miembro en matriz' if owners else 'Resolver uso indirecto o aplicabilidad'])
assert len(assets)==30845
for path,sha in db.execute('select path,sha from core_loose order by path'):
    assets.append(['loose','',path,sha,'','Archivo suelto F1 · comprobar uso'])
# Evitar sobrescribir las tres matrices por operación con el desglose de F1 y widgets.
save('-desglose',records)
save('-desglose-paneles',native)
save('-desglose-controles',controls)
save('-recursos',assets)
print('OK',len(index),'entradas',len(views),'selecciones',sum(map(len,views.values())),'vistas',len(mapped),'destinos de mapa adicionales',len(assets)-1,'recursos y sueltos',counter)
