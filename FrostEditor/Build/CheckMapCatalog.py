"""Check placement routes with the installed reader without activating a mod.
Keep test archives in memory and use the coordinates only for grouped codec checks.
"""
from collections import Counter
import io
import json
import math
import os
from pathlib import Path
import struct
import sys
import uuid
import zipfile

code=Path(os.environ['FROSTEDITOR_CODE']).resolve()
cache=Path(os.environ['FROSTEDITOR_RESOURCES']).resolve()
os.environ['FROST_INDEX']=str(cache/'Index.sqlite')
sys.path[:0]=[str(code),str(code/'Readers')]
import editor_tool as tool
tool.verify('Developer/')
sys.path.insert(0,str(tool.CODE))
import frostmaps as maps
import frostmesh
import frostroles
import frostupdates
import gameplay_resources as gp
import mods
import frost
import graphics
import scenes
from resource_names import template_index

profile=gp.api.read_json(tool.CODE/'MapProfile.json')
roles=profile['roles']
updates=frostupdates.load(tool.ROOT)
codec=scenes.entities.Codec(scenes.profile.schema())
with frost.db_open() as db:
    catalog=scenes.templates(db)
    paths={k:p for k,p in db.execute('select key,path from template where kind=1 and id is not null')}

def read(name):
    return json.loads((cache/(name+'.json')).read_bytes())

def reject(fn,message):
    try:
        fn()
    except (RuntimeError,ValueError) as error:
        assert str(error).startswith(message),str(error)
        return
    raise AssertionError('Faltó el rechazo '+message)

entries=read('Assets')
assets={e['id']:e for e in entries}
direct=set(read('ExportableAssets'))
limits={k for k,e in assets.items() if 'mapLimit' in e}
automatic={k:e['mapRole'] for k,e in assets.items() if 'mapRole' in e}
markers={k for k,e in assets.items() if not e['parts']}
bounds=read('Footprints')
assert direct=={k for k,v in profile['assets'].items() if v}
assert set(assets)==direct|automatic.keys()|limits|markers
assert len(entries)==len(assets)==len(direct)+len(automatic)+len(limits)+len(markers)
assert markers==maps.MARKERS
assert bounds.keys()==roles['meshes'].keys()==direct|automatic.keys()|limits
for key,guid in roles['meshes'].items():
    path,kind,_,_=profile['dependencies'][guid]
    assert kind==1 and paths[guid]=='%s.binarytemplate'%path[len('templates/'):]
    assert catalog[guid]['id']==key
    if key in automatic and key in roles['visuals']:
        pieces=assets[key]['parts']
        assert len(pieces)==len(roles['visuals'][key])
        for (mesh,view),(part,transform) in zip(pieces,roles['visuals'][key]):
            assert roles['meshes'][mesh]==part
            pose=[x for i,x in enumerate(transform) if i%4!=3]
            assert max(abs(x-y) for x,y in zip(view,pose))<.00002
assert automatic['86688d49']==dict(kind='Vivienda',template=roles['house'])
assert sum(role['template']==roles['house'] for role in automatic.values())==4
assert Counter(v['kind'] for v in automatic.values() if v['template'])=={'Construcción':9,'Vivienda':8}
assert {v['template'] for v in automatic.values() if v['template']}<=set(roles['buildings'])
assert len(limits)==20 and len(direct)==149 and len(automatic)==1733
assert len([1 for e in entries if e.get('mapWarning')])==6
assert len([c for c in read('BuildingCards').values() if c['member']=='faefc19a'])<=1
for key in limits:
    row=dict(id=key,key=roles['meshes'][key],kind=1)
    raw=frost.ARCHIVE.unpack('templates',key)
    model=graphics.decode_template(raw,row,codec)
    components={c['$type'] for c in model['Components']}
    if any(abs(x)>10000 for x in bounds[key]):
        continue
    if 'GraphMeshComponentTemplate' in components:
        assert any(c.get('Graph template') for c in model['Components'])
    else:
        assert 'LightProbeComponentTemplate' in components and b'MeshSolidDebugView' in raw[model['$end']:]

ship='wh_dreadnought'
assets[ship]=dict(name='Acorazado')
bounds[ship]=[-42.44,-15.40,43.11,14.45]
def instance(key):
    item=dict(id=str(uuid.uuid5(uuid.NAMESPACE_URL,'FrostEditor/'+key)),asset=key,
              name=assets[key]['name'],amount=1,enabled=True,solid=False,scale=1,
              elevation=0,pos=[34,24],rotation=0,footprint=bounds[key])
    if key in automatic:
        item['role']=automatic[key]
    return item

def design_for(objects,builders):
    design=dict(anchors={},objects=objects)
    if builders:
        design['rules']=dict(scenario='custom',mode='Builders',hour=8,minute=0,temperature=-20,
                             population={},supplies={},available=[],researched=[],buildings={})
    return design

def package(scene,objects,builders=False):
    path='Maps/audit.frostdesign.json'
    doc=dict(scene=scene,sha=profile['members'][scene][1],schema='FrostDesign/1',moves={},
             design=design_for(objects,builders))
    raw=json.dumps(doc,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode()
    assert len(raw)<=1048576
    manifest=dict(id='audit',name='Catálogo',version='1.0.0',type='bundle',gameVersion='1.6.1',
                  framework='>=0.6',dependencies=[],content={path:gp.api.sha(raw)})
    stream=io.BytesIO()
    with zipfile.ZipFile(stream,'w',compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr('audit/mod.json',json.dumps(manifest))
        archive.writestr('audit/'+path,raw)
    folder=mods.read_archive(stream.getvalue())
    packages=list(mods.resolve([(folder,folder.spec)],[]))
    compiled=gp.compile_content(tool.ROOT,packages,legacy=False,base_updates=updates)
    return frostupdates.compose(updates,compiled)

variants={}
hidden={k:entry['mapHidden'] for k,entry in assets.items() if 'mapHidden' in entry}
assert hidden.keys()<=direct
assert Counter(s for entries in hidden.values() for s in entries)=={'06a7bdeb/default':9,'814a3248/default':2}
polar=set(profile['lots'])|{k for k,v in automatic.items() if v['template']}
def check_layers(scene,builders,model,expected):
    layers={v['Id']:v for v,*_ in scenes.corpus.objects(model['scene']) if v['$type']=='EntityLayer'}
    names=model['scene']['Scene variations'] or ['default']
    for i,name in enumerate(names):
        if name.startswith('Builders')!=builders:
            continue
        visible=variants.setdefault((scene,name),set())
        for guid,(key,_) in expected.items():
            layer=layers[model['items'][guid]['layer']]
            assert layer['Enabled in game'] and layer['Visible in game']
            active=bool(layer['Scene variation mask'] & (1<<i))
            if builders:
                # Only objects with sectors select the Builders layer in 0.6.
                assert active==(key in polar),(scene,name,key)
            else:
                assert active==(scene+'/'+name not in hidden.get(key,[])),(scene,name,key)
            if active:
                visible.add(key)

def check_preload(city,model,expected,payload,cat):
    # Preloading uses a separate lookup table. A scene entity alone does
    # not establish that Liquid can resolve its models.
    key,at,end=city['reslist']
    original=frost.ARCHIVE.unpack('scenes',key)
    data=payload['scenes'].get(int(key,16),original)
    assert data[:at]==original[:at]
    paths={}
    count,=struct.unpack_from('<I',data,at)
    cursor=at+4
    for _ in range(count):
        assert data[cursor]==1
        stop=data.index(0,cursor+1)
        name=data[cursor+1:stop].decode()
        paths[name]=struct.unpack_from('<I',data,stop+1)[0]
        cursor=stop+9
    assert len(paths)==count and data[cursor:]==original[end:]
    for guid,(asset,template) in expected.items():
        item=model['items'][guid]
        assert item['body'].get('Visibility counter',1)>0
        if template is None:
            row=cat[item['template']]
            assert paths['templates/graphics/'+row['name']]==1281
            template=roles['meshes'][asset]
        name,kind,_,_=profile['dependencies'][template]
        assert paths[name]==kind

def fit(net,center,occupied,bounds,piles,lot):
    # The automatic quantity search uses whole depth steps.
    # Try intermediate rings for large objects as the editor does.
    try:
        return next(maps.polar_plots(net,center,occupied,bounds,piles,lot))
    except ValueError as exc:
        if str(exc)!='MAP_NO_FREE_PLOT':
            raise
    depth=lot['depth']
    cols=math.ceil(lot['width']/.68)
    for ring in range(math.ceil((maps.reserve(net,lot)-net['base'])/net['step']),40):
        middle=net['base']+net['step']*(ring+depth/2)
        n=math.floor(2*math.pi*middle/(net['step']*.68))
        for j in range(n):
            sector=dict(ring=ring,depth=depth,start=360*j/n,span=360*cols/n,turn=0)
            pos,angle,outline=maps.polar_pose(net,center,lot,sector)
            if maps.polar_free(net,sector,occupied,bounds,piles,outline):
                occupied.append(sector)
                return pos,angle,sector
    raise ValueError('MAP_NO_FREE_PLOT')

def check_scene(scene,keys,builders=False):
    city=profile['cities'][scene]
    raw=gp.members(tool.ROOT,profile,{scene:[]})['scenes'][int(scene,16)]
    src=maps.Scene(raw,city)
    net,center,occupied,piles=maps.polar_layout(src,profile,design_for([],builders),{},profile['grids'][scene])
    objects=[]
    expected={}
    for i,key in enumerate(keys):
        obj=instance(key)
        token=uuid.UUID(obj['id']).hex
        def add(suffix,template):
            guid=uuid.uuid5(uuid.UUID(hex=src.root),token+suffix).hex
            assert guid not in expected
            expected[guid]=(key,template)
        lot=profile['lots'].get(key)
        if key in automatic and automatic[key]['template']:
            obj['polar']={}
            _,lot=frostroles.resolve(profile,obj,scene==maps.BUILDERS)
        if lot is not None:
            obj['solid']=True
            try:
                obj['pos'],obj['rotation'],obj['polar']=fit(
                    net,center,occupied,maps.original_bounds(src),piles,lot)
            except ValueError as exc:
                # The initial buildable areas of Rifts and Winterhome cannot fit every
                # building at once. Check separate batches on the original scene.
                if str(exc)!='MAP_NO_FREE_PLOT' or not i:
                    raise
                return check_scene(scene,keys[:i],builders)+check_scene(scene,keys[i:],builders)
        if key in direct:
            template=profile['assets'][key][3]
            if scene==maps.BUILDERS and key in profile['variants']:
                template=profile['variants'][key][0]
            add('',template)
        elif key==ship:
            for g,label in maps.LANDSHIP:
                add('/'+label,g)
        elif automatic[key]['template']:
            add('',None)
        else:
            for j,(g,_) in enumerate(roles['visuals'].get(key,[(roles['meshes'][key],None)])):
                add('/'+str(j),g)
        objects.append(obj)
    payload,report=package(scene,objects,builders)
    assert not report.get('updatePriority')
    stats=report['maps'][scene]
    assert stats['objects']==len(objects) and stats['markers']=={}
    assert stats.get('roles',{})==Counter(automatic[k]['kind'] for k in keys if k in automatic)
    assert stats['polar']==sum(1 for o in objects if 'polar' in o)
    for family in ('templates','scenes'):
        gp.pack(payload[family],gp.slot_limit(family+'_001.dat'))
    data=payload['scenes'][int(scene,16)]
    table=template_index(payload['templates'][frostmesh.CATALOG])
    cat={row['key']:row for row in table.values()}
    model=scenes.decode(data,codec,cat)
    assert scenes.encode(model,codec)==data
    assert model['items'].keys()-src.items.keys()==expected.keys()
    check_layers(scene,builders,model,expected)
    check_preload(city,model,expected,payload,cat)
    generated={body[:16].hex():body for body in payload['templates'].values()}
    for guid,(key,template) in expected.items():
        item=model['items'][guid]
        assert item['parent']==src.root and item['name']=='FrostMaps_'+guid
        if template is not None:
            assert item['template']==template,(key,item['template'],template)
            continue
        binary=generated[item['template']]
        parsed=codec.decode_template(binary,cat[item['template']])
        assert codec.serialize(parsed)==binary
        body=parsed['body']
        elements=[e for group in body['Element groups'] for e in group['Elements']]+body['Elements']
        assert len(item['body']['ElemLmMappingArr'])==len(elements)
        main,=[v for v in elements if v['Name'].lower().lstrip('~') in ('mesh','mesh_one')]
        assert main['Template name'].lower()+'.binarytemplate'==paths[roles['meshes'][key]]
        area,=[c for c in body['Components'] if c['$type']=='FrostpunkCurvedAreaComponentTemplate']
        assert item['body']['Components'][0]['TemplateGUID']==area['GUID']
        if automatic[key]['kind']=='Vivienda':
            places,=[c for c in body['Components'] if c['$type']=='FrostpunkPlaceForAgentComponentTemplate']
            assert places['POIs'][0]['Label spaces'][0]['Max citizens']==10
            assert any(c['$type']=='FrostpunkBuildingStreetConnectionComponentTemplate' for c in body['Components'])
    print('MAP_CATALOG_SCENE',scene,'builders' if builders else 'normal',len(objects),len(expected),stats['polar'],flush=True)
    return len(objects)

for key in limits:
    if any(abs(x)>10000 for x in bounds[key]):
        reject(lambda:maps.validate_object(instance(key)),'MAP_INVALID_FOOTPRINT')
reject(lambda:package('13c36b98',[instance('86688d49')]),'ROLE_SECTOR_REQUIRED')
reject(lambda:package('13c36b98',[dict(instance('86688d49'),asset='e93118a2',
                                      role=dict(kind='Decoración',template=''))]),'ROLE_MODEL')
for scene in sorted(profile['cities'],key=lambda k:k!='13c36b98'):
    for network in profile['grids'][scene]['nets']:
        checked=check_scene(scene,sorted(direct|automatic.keys()|{ship}),network=='builders')
        assert checked==1883
assert len(variants)==61 and len(polar)==30
print('MAP_CATALOG_LAYERS',len(variants),Counter(map(len,variants.values())))
print('MAP_CATALOG_OK',len(profile['cities']),len(roles['meshes']),len(direct),len(automatic),
      len(limits),len(markers),len(polar))
