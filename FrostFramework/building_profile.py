"""Generar el perfil de tipos con los lectores de FrostEditor. No ejecuta módulos instalados."""
import sys,json,hashlib,struct,re,os
from pathlib import Path
src=Path(__file__).resolve().parents[1]
readers=(src/'Readers') if (src/'Readers').is_dir() else src/'FrostEditor/Readers'
sys.path[:0]=[str(readers),str(Path(__file__).resolve().parent)]
import buildings as b,scenarios,scenes,entities,selection,frost,economy,supplement
if len(sys.argv) not in (3,4):raise SystemExit('building_profile.py framework recursos [destino]')
ff=Path(sys.argv[1]).resolve()
res=Path(sys.argv[2]).resolve(strict=True)
dest=Path(sys.argv[3]).resolve(strict=True) if len(sys.argv)==4 else None
if readers==src/'Readers' and dest is None:raise ValueError('Falta el destino externo')
os.environ.setdefault('FROSTPUNK_APP',str(ff.parent/'Frostpunk.app'))
def read(file):
    return json.loads(file.read_bytes())
cards=read(res/'BuildingCards.json')
catalog=read(res/'Catalog.json')['objects']
layer=supplement.read()
raw={int(r['member'],16):frost.ARCHIVE.unpack('templates',r['member']) for r in cards.values()
     if int(r['member'],16) not in layer['templates']}
raw.update(layer['templates'])
def config(key):
    return layer['common'].get(int(key,16)) or frost.ARCHIVE.unpack('common',key)
cfg=b.parse(config('7ba8d72d'))
schema=dict(scenes.profile.schema())
schema.update(read(readers/'BuildingLayout.json'))
codec=entities.Codec(schema)
tabs={catalog[e['template']]['category']:e['tab'] for e in cfg['entries'] if e['enabled'] and e['template'] in cards}
assert len(tabs)==10 and len(cards)==(113 if layer['templates'] else 112)
resources={item['id']:item['name'].lower().replace(' ','_') for item in
           economy.parse(frost.load(frost.configs('economy')['economy']))['goods']}
goods={cost['resource']:resources[cost['resource']] for r in cards.values()
       for cost in b.component(raw[int(r['member'],16)],b.ECONOMICS)['construction']}
sc=scenarios.parse(config('e4b887d4'))
overrides={(e['template'],g['name']):e for g in sc['overrides'] for e in g['entries']}
logic={}
def conditions(items):
    def describe(node):
        kind=node.get('$type',node.get('kind','')).removeprefix('Frostpunk').removesuffix('Requirement')
        children=node.get('Requirements',node.get('children',[]))
        if children:
            return 'Grupo '+str(node.get('Operator',node.get('operator')))+' ('+conditions(children)+')'
        values=[str(v) for key,v in node.items() if not key.startswith('$') and key.lower() not in ('kind','error','error text','error_text','at','end') and isinstance(v,(str,int,float))]
        return kind+' '+' '.join(values)
    return ' · '.join(map(describe,items))
def inspect(body,scenario,guid):
    facts=[]
    def add(source,target,detail):
        facts.append([source,target,detail])
    diff=overrides.get((guid,{'El último otoño':'Builders','Las Arcas':'TechHaven'}.get(scenario)),{})
    changes={c['kind']:c for c in diff.get('components',[])}
    for comp in body['Components']:
        cls=comp['$type']
        name=cls.removeprefix('Frostpunk').removesuffix('ComponentTemplate')
        c=changes.get(cls,comp)
        def field(native,alternate):
            return c[native] if native in c else c[alternate]
        def yes(value):return 'sí' if value else 'no'
        def describe_id(key):
            return catalog[key]['name']+' · '+key if key in catalog else key
        def time(value):return f"{value['Hour']:02}:{value['Minute']:02}"
        def interval(value):
            amount=value['Time']
            return f"{amount:g} h" if value['Unit']==2 else f"{amount:g} (unidad {value['Unit']})"
        if name=='Building':
            add(name,'Desmontaje','Permitido · '+yes(field('Deconstructible','deconstructible'))+
                ' · último de su tipo · '+yes(field('Last building of type deconstructible','last'))+
                ' · '+(conditions(field('Deconstruction requirements','deconstruction')) or 'sin condiciones directas'))
            for upgrade in c.get('Conversions',[]):
                add(name,'Conversión',describe_id(upgrade['Destination building template']))
        elif name=='BuildingEconomics':
            add(name,'Falta de recursos','Apagado automático · '+yes(field('Turn off on missing resources','turn_off')))
        elif name=='GeneratorConstruction':
            add(name,'Paso '+c['Construction step'],'Tiempo del componente · '+interval(c['Base construction time']))
            for key,caption in [('Finished construction template','Al completar'),('Finished construction template if last in step','Última pieza del paso')]:
                if c[key]!='0'*32:add(name,caption,c[key])
        elif name=='Workplace':
            add(name,'Asignación','Required workers · '+str(field('Required workers','workers'))+
                ' · régimen predeterminado · '+yes(field('Use default rigors for work shifts','default_rigors')))
            for shift in field('Work shifts','shifts'):
                add(name,'Turno '+time(shift['Start time'])+'–'+time(shift['End time']),conditions(shift['Requirements']) or 'Sin condiciones de turno directas')
        elif name=='PlacementAreaBinding':
            add(name,'Vinculación a parcela','Reasignación · '+yes(c['Allow owner rebinding'])+' · etiquetas requeridas · '+', '.join(c['Required placement tags']))
        elif name=='Damageable':
            add(name,'Reparación',interval(c['Base repair time'])+' · daño máximo '+str(c['Max damage'])+' · escombros al destruir · '+yes(c['Leave debris after destruction']))
        elif name=='Production' or name=='ResourceExtraction':
            for key in c['Blueprints']:
                add(name,'Receta',describe_id(key))
                for f in catalog.get(key,{}).get('fields',[]):
                    if f['group'] in ('consumption','production'):
                        add(catalog[key]['name'],'Consumo' if f['group']=='consumption' else 'Producción',str(f['base'])+' · '+f['resource'])
            if name=='Production':
                add(name,'Cambio de receta','Cola · '+yes(c['Production queue'])+' · confirmar cambio · '+yes(c['Confirm blueprint change'])+' · espera · '+interval(c['Blueprint change delay time']))
        elif name=='ResourceGathering':
            add(name,'Recolección','Alcance '+str(field('Base range','base_range'))+' · repartir recolectores · '+yes(field('Split gatherers','split'))+' · fuentes · '+', '.join(field('Gatherable resource sources','sources')))
        elif name=='Heater':
            for level in c['Heat generation levels']:
                upkeep=', '.join(str(x['Amount'])+' × '+goods.get(x['Resource'],x['Resource']) for x in level['Upkeep'])
                add(name,level['Name'],'Radio '+str(level['Heat zone radius'])+' · mantenimiento '+(upkeep or 'sin coste directo')+' · '+(conditions(level['Requirements']) or 'sin requisitos directos'))
        elif name=='ExpeditionSending':
            add(name,'Envío','Límite '+str(field('Base expedition limit','limit'))+' · contacto · '+yes(field('Provides contact with sent expeditions','contact'))+' · varios transportes · '+yes(field('Allow for multiple transports','multiple')))
        elif name=='HuntSending':
            add(name,'Caza',interval(c['Hunt duration'])+' · comida base '+str(c['Base hunted food amount'])+' · '+c['Hunt template'])
        elif name=='TemperatureModification':
            for change in c['Temperature modifications']:
                add(name,'Temperatura','Modificación '+str(change['Temperature modification'])+' · franja '+str(change['Time of day'])+' · zona de calor '+str(change['Heat zone']))
        elif name=='BurialPlace':
            add(name,'Registro de difuntos','Capacidad '+(str(c['Capacity']) if c['Capacity'] is not None else 'sin valor explícito')+' · mostrar tabla · '+yes(c['Show buried citizens table'])+' · ceremonia · '+(c['Burial ceremony sociotech'] if c['Burial ceremony sociotech']!='0'*32 else 'sin referencia'))
        if name=='PlaceForAgent':
            for point in c.get('POIs',c.get('points',[])):
                flags=[label for k,alias,label in [('Requires heat zone','heat','zona de calor'),('Requires clear weather','clear','cielo despejado'),('Requires active place','active','lugar activo'),('Show in selection panel','show','visible en selección')] if point.get(k,point.get(alias))]
                slots=point.get('Label spaces',point.get('spaces',[]))
                bounds=[str(x.get('Min citizens',x.get('minimum')))+'–'+str(x.get('Max citizens',x.get('maximum'))) for x in slots]
                rules=[title+' · '+conditions(value) for key,alias,title in [('Existence requirements','existence','Existencia'),('Activiation requirements','activation','Activación')] if (value:=point.get(key,point.get(alias)))]
                add(name,'Actividad '+point.get('Activity',point.get('activity')), ' · '.join(['Plazas '+', '.join(bounds)]*bool(bounds)+flags+rules) or 'Sin condiciones resueltas')
        if name=='BurialPlace':
            add(name,'Entierro '+c['Burial template'],'Marcador '+c['Grave Marker']+' · contador '+str(c['Citizens count text']))
        if name=='PlaceActivity':
            add(name,'Activación','Apagado manual '+('sí' if c['Can be turned off'] else 'no')+' · '+(conditions(c['Activate requirements']) or 'sin requisitos directos'))
        if name=='MedicalTreatment':
            add(name,'Tratamiento '+c['Type of healing place'],'Umbral para mostrar duración · '+c['Min health level to display healing time'])
        if name=='Assembly':
            add(name,'Formación',str(c['PeopleInRowCount'])+' personas por fila · separación '+str(c['DistanceBetweenPeople']))
        if name=='CompoundElementReplacer':
            for v in c['Variants']:
                for choice in [v]+v['Subvariants']:
                    add(name,'Modelo '+choice['Source compound'],' · '.join(('Excluir ' if s['Negate'] else '')+s['Status'] for s in choice['Conditions']) or 'Sin condición directa')
    for key in diff.get('sets',[]):add('Escenario','Conjunto añadido',key)
    return facts
def point_offsets(data,node):
    if isinstance(node,list):
        for entry in node: yield from point_offsets(data,entry)
    elif isinstance(node,dict):
        if node.get('$type') in ('FrostpunkPointOfInterestTemplate','FrostpunkPointOfInterestLabelSpaceTemplate'):
            at=node['$at']
            guid=bytes.fromhex(node['GUID'])
            assert any(guid) and data[at:at+16]==guid and data.count(guid)==1
            yield at
        for child in node.values(): yield from point_offsets(data,child)
types={}
for k,r in sorted(cards.items(),key=lambda x:x[1]['member']!='73887b93'):
    data=raw[int(r['member'],16)]
    obj=codec.decode_template(data,dict(key=k,kind=1281))
    assert codec.serialize(obj)==data
    body=obj['body']
    logic[k]={v['scenario']:inspect(body,v['scenario'],k) for v in r['variants']}
    comp=b.component(data,b.BUILDING)
    econ=b.component(data,b.ECONOMICS)
    def positions(c,cls):
        at=c['at']+len(b.encode('name',cls))
        result={}
        for name,kind in b.SCHEMAS[cls].items():
            end=at+len(b.encode(kind,c[name]))
            result[name]=[at,end]
            at=end
        assert at==c['end']
        return result
    offsets=positions(comp,b.BUILDING)
    start=positions(econ,b.ECONOMICS)['construction'][0]+4
    costs={goods[x['resource']]:start+20*i+16 for i,x in enumerate(econ['construction'])}
    costs['hours']=offsets['build_time'][0]
    assert set(costs)==set(r['variants'][0]['costs'])
    for field,pos in costs.items():
        assert struct.unpack_from('<f' if field=='hours' else '<i',data,pos)[0]==r['variants'][0]['costs'][field]
    local=[]
    street=None
    variants=[]
    for c in body['Components']:
        guid=bytes.fromhex(c['GUID'])
        assert data.count(guid)==1
        local.append(data.index(guid))
        if c['$type']=='FrostpunkBuildingStreetConnectionComponentTemplate':
            street=[c['$at'],c['$end']]
            assert data[street[0]]==1
        for v in c.get('Variants',[]):
            for a in [v]+v['Subvariants']:
                if 'Source compound' in a:
                    variants.append(data.index(bytes.fromhex(a['Source compound']),a['$at'],a['$end']))
    meshes=[]
    for group in body['Element groups']+[body]:
        for e in group['Elements']:
            if e['Name'].lower().lstrip('~') not in ('mesh','def_mesh','main','mesh_one'):continue
            at=e['$at']+len(b.encode('name',e['Name']))
            end=at+len(b.encode('name',e['Template name']))+64
            assert data[at:end-64]==b.encode('name',e['Template name'])
            meshes.append([at,end])
    assert meshes
    extra=len(data)-len(codec.encode('*CompoundTemplateElement',body['Elements'])) if body['Elements'] else len(data)-4
    assert data[extra:extra+4]==len(body['Elements']).to_bytes(4,'little')
    tab=tabs[catalog[k]['category']]
    assert any(e['template']==k and e['tab']==tab and e['enabled'] for e in cfg['entries'])
    # La caché puede ser anterior a la decodificación de GetSubPanel.
    direct={c['$type'].removeprefix('Frostpunk').removesuffix('ComponentTemplate'):c for c in body['Components']}
    custom=direct.get('Selection',{}).get('Custom selection subpanel',r['selector'])
    if custom==-2 and 'Selection' not in r['components']:custom=-1
    route=selection.city(set(r['components']),custom,home=selection.has_home(direct),
                         remove_costs=bool(direct.get('BurialPlace',{}).get('Remove single body costs')))
    types[k]=dict(panel=route,member=r['member'],sha=hashlib.sha256(data).hexdigest(),tab=tab,
        components=local,points=list(point_offsets(data,body)),references=[m.start() for m in re.finditer(re.escape(bytes.fromhex(k)),data)],variants=variants,meshes=meshes,extra=extra,costs=costs,
        fields={name:offsets[name] for name in ('display','names','description','selection','title','show')},
        street=street,access=r['variants'][0]['access'],phase='GeneratorConstruction' in r['components'],
        scenarios=[v['scenario'] for v in r['variants'][1:]])
# La duración genérica de Building es cero para estas piezas. El paso
# compartido, el número de piezas y la conversión se resuelven por identidad.
import resource_names
index={v['key'] for v in resource_names.template_index(
    layer['templates'].get(0xfdf27723) or frost.ARCHIVE.unpack('templates','fdf27723')).values()}
activity=config('c988ece7')
steps={}
for key,profile in types.items():
    if not profile['phase']:continue
    data=raw[int(profile['member'],16)]
    c=b.component(data,b.GENERATOR)
    building=b.component(data,b.BUILDING)
    step=bytes.fromhex(c['step'])
    assert activity.count(step)==1
    count,canonical=struct.unpack_from('<I16s',activity,activity.index(step)+16)
    mode,=[g['name'] for g in sc['buildings'] if key not in g['locked']]
    assert mode in ('Builders','Endless') and (canonical.hex()==key)==(mode=='Builders')
    assert count>0 and building['build_time']==dict(value=0,unit=2)
    assert c['duration']['unit']==2 and c['duration']['value']>0
    assert [v for v in (c['finished'],c['last']) if v!=b.ZERO]==building['conversions']
    assert c['finished'] in index and set(building['conversions'])<=index
    assert c['step'] not in steps.setdefault(mode,{})
    steps[mode][c['step']]=key
    profile['generator']=dict(mode=mode,count=count,component=c['id'],step=c['step'],
        canonical=canonical.hex(),hours=c['duration']['value'],finished=c['finished'],last=c['last'])
assert len(steps['Builders'])==6 and steps['Builders'].keys()==steps['Endless'].keys()
assert all(t['generator']['canonical']==steps['Builders'][t['generator']['step']]
           for t in types.values() if t['phase'])
out=dict(tabs=tabs,goods=goods,tech=sorted(read(res/'Technologies.json')),types=types)
((dest or src/'Unified')/'BuildingTypes.json').write_text(json.dumps(out,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')
print(len(types),len(goods),sum(x['phase'] for x in types.values()))

((dest or src/'FrostEditor/Build')/'BuildingLogic.json').write_text(json.dumps(logic,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')
