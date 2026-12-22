"""Escena nueva de Infinito a partir del muestreo de Blender y el catálogo común de F4."""
import hashlib
import json
import math
import re
import struct
import sys
import zipfile
import zlib
from pathlib import Path
from functools import lru_cache

src=Path(__file__).resolve().parents[2]
if __name__=='__main__':sys.path.insert(0,str(src/'SDK'))
from map_profile import scenes as s, spatial
from tables import check
from math import cos,sin,radians

ZERO='0'*32
WHITE=[0xffffffff,1.]
def sha(raw):return hashlib.sha256(raw).hexdigest()
def typed(cls,**fields):return {'$type':cls,**fields}
def comp(cls,ref=ZERO,**kw):return typed(cls,TemplateGUID=ref,InitMode=1,**kw)
def matrix(x=0,z=0,y=0,deg=0,scale=(1,1,1)):
    a,b,c=scale
    u,v=cos(radians(deg)),sin(radians(deg))
    return [[[a*u,0,a*v,0],[0,b,0,0]],[[-c*v,0,c*u,0],[x,y,z,1]]]
def heat(ref):
    return comp('HeatMapComponent',ref,Shape=0,**{'Normalized heat value':0,'Target normalized heat value':0,
        'Height based effects enabled':True,'Circle range':0,'Sphere mode':False,'Sphere vertical offset':0,
        'Sphere vertical scale':0,'Rectangle width':0,'Rectangle length':0})

def roads():
    center=[0,0,0,1]
    rings=[]
    for i in range(46):
        radius=14+5*i
        nodes=[]
        for angle in ([180,135] if i==2 else [180] if i<2 else []):
            pos=[radius*cos(radians(angle)),0,radius*sin(radians(angle)),2]
            nodes.append(typed('FrostpunkRadialStreetNetNode',ConnectionToCenter=0,PlannedConnectionToCenter=0,
                        NetPosition=typed('NetPosition',Angle=angle,Ring=i),Radius=radius,GlobalPosition=pos))
        rings.append(typed('FrostpunkRadialStreetNetRing',Nodes=nodes))
    segments=[]
    for i,j,k,l in [(0,0,0,0),(0,0,0,1),(0,1,0,2),(1,2,0,2)]:
        kind='FrostpunkRadialStreetNet'
        seg=typed(kind+('ArcSegment' if j==l else 'Segment'),Type=0,LastConstructedType=0)
        if j==l:seg.update(Center=center,Radius=14+j*5)
        segments.append(typed('FrostpunkSerializedSegment',Segment=seg,FirstNodeIndex=i,FirstNodeRing=j,
                              SecondNodeIndex=k,SecondNodeRing=l))
    return comp('FrostpunkRadialStreetNetComponent',SerializationHelper=segments,BaseRadius=14,
                Center=center,Rings=rings,RingStep=5)

def terrain(codec,guid):
    # Declaración completa de tipo 22. Los campos de depuración permanecen apagados.
    defaults={'bool':False,'float':0.,'uint':0,'cstring':'','int':0,'byte':0}
    t=typed('TerrainTemplate')
    for key,kind in codec.fields('TerrainTemplate'):
        t[key]=[] if kind.startswith('*') else defaults.get(s.entities.atlas.primitive(kind))
    for k in ('Color write enabled','Depth write enabled','Enable terrain subdivision structure',
              'Enable height displacement clamping to (0, 1)','Tessellation enabled','Terrain cracks fixing enabled',
              'Use tessellation density data from texture','Enable CPU distance-based tessellation control',
              'Normal mapping enabled','Force higher resolution mipmaps','Enable splatting basedshading',
              'Use additional texture for details','Flip detail normal map green channel','Flip detail normal map alpha channel',
              'Use dynamic heightmap controlled by the game','Use custom heightmap resolution, different from game options',
              'Softness enabled','Use softness data from texture'):
        check(k in t,k)
        t[k]=True
    for channel in ('red','green','blue','alpha'):t['Enable '+channel+' channel splatting']=True
    t.update({'Wireframe color':[4278190080,1.],'Static bounding box':[[-32,-5,-32,1],[32,5,32,1]],
        'Base terrain tile ring size':2,'Base terrain tile ring tile size':1.,'Number of terrain tile rings':1,
        'Number of vertices per tile edge':3,'Height displacement':5.,'Texel size for normal calculation':4096.,
        'Strength of normals calculated from heightmap':.075,'Tessellation partitioning type':1,
        'Static tesselation factor':17.,'Tessellated triangle width':64.,'Slope calculation multiplicator for tessellation ':10000.,
        'Slope based tessellation threshold':.65,'Distance from terrain to camera where tessellation disappears':360.,
        'Base shading method':2,'Procedural shading params x':.9,'Procedural shading params y':.1,
        'Procedural shading params z':.59,'Height-based smooth blend end height':.05,
        'Height-based detail map blend start height':.05,'Height-based detail map blend end height':.15,
        'Ground layer blend end height':.05,'Vegetation layer blend end height':.7,'Snow layer start blend height':.8,
        'Detail normal map intensity':1.,'Detail normal map blending type':2,'Detail roughness map intensity':1.,
        'Detail roughness map blend opacity':1.,'Detail roughness map blending type':1,'Detail metalness map intensity':1.,
        'Detail metalness map blend opacity':1.,'Detail metalness map blending type':3,'Detail map tiling x':10.,
        'Detail map tiling z':10.,'Detail map smooth fade out start height':.4,'Detail map smooth fade out end height':1.2,
        'Custom heightmap resolution':4096.,'Softness distance factor':1.5,'Custom near':1.,'Custom far':1200.})
    check(all(v is not None for v in t.values()),[k for k,v in t.items() if v is None])
    raw=codec.encode('TerrainTemplate',t)
    reader=s.entities.Decoder(raw)
    reader.codec=codec
    check(codec.encode('TerrainTemplate',reader.get('TerrainTemplate'))==raw,'plantilla')
    return bytes.fromhex(guid)+struct.pack('<II',22,s.profile.TEMPLATES[22][1])+raw

def illumination(raw,expected,catalog):
    """Longitudes y coincidencias de GUID. Sin atribuir canales a los 28 valores."""
    q = s.entities.Decoder(raw)
    keys = []
    from collections import Counter
    flags = Counter()
    for _ in q.count(65535):
        keys.append(q.take(16).hex())
        rows = q.count(65535)
        for _ in rows:
            check(q.get('uint')==28,'ancho GI')
            q.take(28*4)
        check(q.get('uint')==len(rows),'longitud GI')
        flags.update(q.take(len(rows)))
    q.end()
    check(set(flags)<={0,1} and len(keys)==len(set(keys)),'marcas o claves GI')
    return dict(keys=len(keys),rows=sum(flags.values()),ones=flags[1],
                missing=sorted(set(expected)-set(keys)),extra=sorted(set(keys)-set(expected)),
                without_template=[k for k in keys if k not in catalog])


def lighting(lights,probes):
    data=bytearray(struct.pack('<I',len(lights)))
    for guid,hour in lights.items():
        hour=int(hour[:2])
        lux={0:19,4:90,7:420,12:760,18:310}[hour]
        data.extend(bytes.fromhex(guid)+struct.pack('<I',len(probes)))
        for x,z in probes:
            # Aproximación ambiental fría. El canal constante de cada banda recibe la luz del cielo.
            v=lux*(.75+.25*cos(x/100))*(.96+.04*cos(z/50))
            values=[0.]*28
            for i,factor in enumerate((.76,.91,1.0)):values[4*i+3]=v*factor
            data.extend(struct.pack('<I28f',28,*values))
        data.extend(struct.pack('<I',len(probes))+bytes([1])*len(probes))
    return bytes(data)

def make(folder, motion=None, elevation=None, assets=None):
    layout=json.loads((folder/'layout.json').read_bytes())
    name=layout['id']
    check(re.fullmatch('[a-z][a-z0-9_]{0,45}',name),'nombre')
    labels=[layout[k] for k in ('title','description','info')]
    check(all(v.isprintable() and '|' not in v and 0<len(v)<=limit
              for v,limit in zip(labels,(64,256,160))),'Revisa el nombre, la descripción y la información de la ficha.')
    token=sha(('FrostCity/1/'+name).encode())[:20]
    route='CityMaps/ENDLESS_MODE/FF_'+token
    stem='graphics/ff_terrain_'+token
    def uid(key):return sha((route+'/'+key).encode())[:32]
    root=uid('root')
    ground=uid('terrain')
    db=s.frost.db_open()
    db.row_factory=s.sqlite3.Row
    cat=s.templates(db)
    paths={k:p.removesuffix('.binarytemplate') for k,p in db.execute('select key,path from template where path is not null')}
    # El lector reducido de la aplicación omite las tres clases de precarga de F4.
    schema=dict(s.profile.schema())
    for key,fields in {
        'ResourceList':[(k,'ResourceArray') for k in 'Textures Shaders Templates Fonts Sounds StreamableSounds Animations Voices Videos Sequences'.split()],
        'ResourceArray':[('Resources','*ResourceEntry')],
        'ResourceEntry':[('Name','name'),('Parameter','uint'),('Flags','uint')]
    }.items():schema.setdefault(key,dict(base=None,fields=fields))
    codec=s.entities.Codec(schema)
    refs={}
    def ref(label,kind):
        if label=='Terrain':return ground
        if label=='iv04_elevacion':
            return motion[label][:16].hex()
        if label.startswith('mesh/'):
            asset=label[5:]
            found=[g for g,v in cat.items() if v['id']==asset and v['kind']==1 and g in paths]
            check(len(found)==1,'Malla de biblioteca incompatible · '+asset)
            refs[paths[found[0]]]=1
            return found[0]
        found=[g for g,v in cat.items() if v['label']==label and v['kind']==kind and '/builders/' not in paths.get(g,'') and
               (label!='RES_Wood_03' or 'small compounds' in paths[g]) and (label!='Cube' or paths[g]=='#liquidengine/primitives/cube')]
        check(len(found)==1,(label,kind,found))
        guid=found[0]
        refs[paths[guid]]=kind
        return guid
    @lru_cache(None)
    def template(g):
        row=dict(db.execute("select r.*,t.key,t.kind from resource r join template t on t.id=r.id where t.key=? and r.pack='templates'",(g,)).fetchone())
        raw=s.frost.load(row)
        if row['kind']==1:return spatial.graphics.decode_template(raw,row,codec)
        return codec.decode_template(raw,row)['body']
    lights={ref('GLT_'+k,23):k for k in '07 12 18 00 04 07-40_NoFog 07-60_NoFog 12-60_NoFog 07-60 07-40 12-60 00_End 04_End 07_End 12_End 18_End'.split()}
    layers=[]
    # Las cajas deben existir para la simulación sin dibujar sus caras sobre la ciudad.
    for i,label in enumerate(['System','City','Resources','Forest','Relief','Light','Route','Bounds'],1):
        visible=label!='Bounds'
        layers.append(typed('EntityLayer',Name=label,GUID=uid('layer/'+label),Visible=visible,Frozen=False,
             Persistent=False,Color=[4278190080,1.],Id=i,UserData=0,**{'Visible in snapshot':False,
             'Enabled in game':True,'Visible in game':visible,'Proprietary color set':False,
             'Selection editor selected':True,'Optimization sector size':100.,'Scene variation mask':0xffffffff,
             'Required distro tag':[],'Min GFX quality for shadow casting':1}))
    group=typed('EntityLayerGroup',Name='LAYERS',GUID=uid('layers'),Color=[4278190080,1.],Expanded=True,
                Children=[],Layers=layers,**{'Proprietary color set':False})
    bounds=typed('SceneSubdivisionConfig',**{'Scene spatial structure':1,'Use uniform range for scene bounding box XZ':False,
        'Scene bounding box range':512.,'Scene bounding box min x':-512.,'Scene bounding box max x':512.,
        'Scene bounding box min y':-200.,'Scene bounding box max y':256.,'Scene bounding box min z':-512.,
        'Scene bounding box max z':512.,'Scene struct offset':[0.,0.,0.,0.],'Grid cell size':256.,
        'Hierarchical structure maximum depth':8,'Enable visible entities size culling':False,
        'Render spatial structure':False,'Render cells bounding spheres':False,
        'Force entries in spatial structure max depth':True,'Omit in active scenes bounding box calculation for shadow mapping':False})
    scene=typed('SceneEntity',Sequences=None,Tags=['CITY'],GUID=root,Flags=4196352,Components=[],
        TerrainLightmapPosBBox=[0,0,1,1],TerrainLightmapUVBBox=[0,0,1,1],TerrainLightmapUVMulAdd=[0,0,1,1],
        **{'Default scene param box':ref('FSE_07',9),'Use to show/hide active scene':True,
        'Level of detail evaluation offset':25.,'Default scene subdivision config':bounds,'Scene variations':['Var1'],
        'Require common resources':False,'Allow mesh optimization':False,'GrvariationNameound plane enabled':True,
        'Ground plane level':0.,'Scene tag':None,'Visualization mode':2,'Special tag':None,'Additional data':None,
        'Day light bake templates':list(lights),'Layer system':typed('EntityLayerSystem',Root=group,ActiveLayerId=1),
        'Use alternative final postprocess':False})
    items={}
    def add(label,kind,layer,pos=(0,0),*,key=None,parent=root,flags=(0,0),render=0,components=(),shader=None,**transform):
        key=key or label+'_000'
        guid=uid('item/'+key)
        check(guid not in items,key)
        tpl=ref(label,kind)
        body=typed(s.profile.BODIES[kind],Flags=list(flags),Scene=root,Group=0,Components=list(components),**{
            'Rendering pass':0,'Sort offset':0.,'Sort offset from Template':True,'Camera distance sort offset multiplier':1.,
            'Visibility counter':1,'Ignore on GI bake':False,'Local location matrix':matrix(*pos,**transform),
            'Random id':int(guid[:4],16)%32768,'Enforced rendering flags':render,'Mount to bone':None,
            'Mount to bone location':matrix(),'Mount to bone face camera mode':0,'Additional components':[],
            'Additional component sets':[]})
        if kind==7:
            body.update({'Display real bounding box':False,'StartAtGameInit':True,'DeleteAtStop':False,
                         'SavedGameContextTime':0.,'SavedGameBrokenLoops':[]})
        if kind==2:body['Connections']=[]
        if kind==1:
            body.update(Optimizable=True,LmMapping=typed('LightmapMapping',UVMulAdd=[1,1,0,0],LightmapID=0xffffffff),
                **{'Shader preset':shader,'Skinning preset':None,'Animation preset':None,'Local color':WHITE,
                'Put PhysX body to sleep on init':False,'Shader preset progres value':1.,
                'Shader preset progres interpolation zone':1.,'Use stencil test for screen space decals':False})
        if kind in (5,1281):
            t=template(tpl)
            entries=t['Elements']+[e for group in t['Element groups'] for e in group['Elements']]
            body.update({'Local color':WHITE,'Local bounding box':t['Static bounding box'],
                'ElemLmMappingArr':[typed('LightmapMapping',UVMulAdd=[0,0,0,0],LightmapID=0xffffffff) for _ in entries],
                'ShaderPresetMapping':[]})
        items[guid]=dict(name=key,guid=guid,parent=parent,template=tpl,kind=kind,layer=layer,body=body)
        return guid
    pts=layout['sites']
    def floor(p):return elevation(p) if elevation else 0.
    check(abs(floor([0,0]))<.05,'Deja el centro del generador a altura cero.')

    check(pts['Generator']==[[0,0]],'El generador debe estar en el origen')
    add('Terrain',22,5,key='SNOW_TERRAIN',scale=(12,20,12),render=134217728)
    bounds_layer=next(layer['Id'] for layer in layers if layer['Name']=='Bounds')
    wide=layout.get('wide',False)
    limits=[('CAMERA_BOUNDS',(225,80,225)),('GRID_BOUNDS',(248,40,248)),('AGENT_VISIBILITY_BOUNDS',(246,70,246))] if wide else [('CAMERA_BOUNDS',(97,80,224)),('GRID_BOUNDS',(128,40,248)),('AGENT_VISIBILITY_BOUNDS',(127,70,246))]
    for k,sizes in limits:
        add('Cube',1,bounds_layer,key=k,scale=sizes,flags=(0,260),render=64)
    add('PlacementMask',1,1,key='PLACEMENT_MASK',flags=(0,4),render=32,shader='Default',scale=(455,1,455) if wide else (215,1,455))
    net=roads()
    if layout.get('streets'):
        # Reutilizar la segmentación y la comprobación de conectividad del lector activo.
        import frostmaps
        fields=('SerializationHelper','BaseRadius','Center','Rings')
        types=dict(codec.fields(net['$type']))
        body=bytearray(b''.join(codec.encode(types[k],net[k]) for k in fields))
        profile=dict(streetData=[0,len(body),sha(body)],center=[0.,0.],base=14.,step=5.)
        frostmaps.street_graph(body,profile,layout['streets'])
        q=s.entities.Decoder(bytes(body))
        q.codec=codec
        for k in fields:net[k]=q.get(types[k])
        q.end()
    center=add('Generator',1281,2,flags=(2048,0),components=[
        comp('LocationTrackingComponent',PreviousLocation=matrix()),comp('FrostpunkRadialStreetNetAppearanceComponent'),
        comp('FrostpunkStreetNetDecorComponent',Layers=[]),heat(ZERO),net])
    area=typed('CurvedArea',StartAngle=180-360/7,AngleLength=360/7,StartRing=0,RingCount=3)
    angle=-180/7
    add('Stockpiles',1281,2,(-19*cos(radians(angle)),-19*sin(radians(angle))),deg=angle,flags=(4,0),render=4096,
        components=[comp('FrostpunkCurvedAreaComponent','0ea619fc53c05182f14ea973f441a11b',Area=area,
        CityCenter=center,StreetAdjacency=[False,True,True,True]),heat('d5ef6257df2488926544111aa32afce4')])
    for key,p in [('BOX_Execution',(-8,0)),('BOX_PublicPenance',(0,8))]:add(key,5,2,p)
    for i,ring in enumerate(layout['rings']):
        key='PLACEMENT_BOUNDS' if not i else 'PLACEMENT_BLOCK_BOUNDS_'+str(i)
        check(3<=len(ring)<=512,key)
        graph_id=uid('item/'+'Graph_'+key)
        parent=add('CustomMesh',1,1,key=key,flags=(0,4),render=64,shader='DEFAULT',
                   components=[comp('GraphMeshComponent','c5081e776f8e0f85c542b25d0d87ae00',**{'Graph entity':graph_id})])
        graph=add('CustomMeshGraph',3,1,key='Graph_'+key,parent=parent,render=32,flags=(0,68))
        xs,zs=zip(*ring)
        items[graph]['body']['Local bounding box']=[[min(xs),.4,min(zs),1],[max(xs),.4,max(zs),1]]
        flags=[add('CustomMeshFlag',2,1,p,key=f'Limit_{i}_{j}',parent=graph,render=32,flags=(0,4),y=.4) for j,p in enumerate(ring)]
        for j,g in enumerate(flags):
            for ix in [j-1,(j+1)%len(ring)]:
                items[g]['body']['Connections'].append(typed('FlagEntityConnection',Destination=flags[ix],
                    Length=math.dist(ring[j],ring[ix]),**{'Control points':[]}))
    for key,base in [('Coal','RES_Pickable_Coal_004'),('Wood','RES_Pickable_Wood'),('Steel','RES_Pickable_Steel'),
                     ('CoalMine','RES_Coal_4_single_refreshed_v01'),('IronMine','RES_Steel_single_refreshed_v01'),
                     ('Core','RES_Pickable_SteamCore_RE'),('Drill','RES_Underground_Wood_refreshed'),('Trees','RES_Wood_11')]:
        placed=layout.get('resources',{}).get(key,[])
        originals=pts.get(key,[])
        for j,p in enumerate(originals+[o['pos'] for o in placed]):
            tree=key=='Trees'
            label=('RES_Wood_11','RES_Wood_12','RES_Wood_03')[j%3] if tree else base
            obj=placed[j-len(originals)] if j>=len(originals) else None
            angle=(137*j)%360 if tree else 180 if key=='CoalMine' else 0
            tag=f"FE_Resource_{obj['asset']}_{j:04}" if obj else f'{label}_{j:03}'
            add(label,1281,4 if tree else 3,p,key=tag,deg=obj['rotation'] if obj else angle,
                y=floor(p)+(obj['elevation'] if obj else 0),scale=(obj['scale'],)*3 if obj else (1,1,1),
                components=[heat('cbd1c11403b1499a6f43d6cb9bd98ee2')])
    if pts.get('Ship'):
        scale,angle,height=layout.get('shipTransform',[1,-90,0])
        height+=floor(pts['Ship'][0])
        if motion:
            check(name=='paso_del_acorazado','FrostCity/3 requiere el identificador paso_del_acorazado.')
            for label,raw in motion.items():
                if label.startswith('iv04_'):
                    kind=7 if label=='iv04_elevacion' else 1
                    refs['graphics/'+label]=kind
                    cat[raw[:16].hex()]=dict(kind=kind,label=label)
            add('iv04_elevacion',7,7,pts['Ship'][0],key='Invernia_06',deg=angle,y=height,scale=(scale,)*3)
        else:
            for label in ('EFF_dreadnought_01','EFF_dreadnought_02'):
                add(label,1,7,pts['Ship'][0],deg=angle,y=height,scale=(6.8*scale,)*3,shader='Default')
    for j,obj in enumerate(layout.get('meshes',[])):
        # La biblioteca incluye grupos de mallas con matrices propias. Una sola
        # transformación de autoría permite volver a editarlos como unidad.
        x,z=obj['pos']
        angle,size,dy=obj['rotation'],obj['scale'],obj['elevation']
        pose=struct.pack('<5f',x,z,angle,size,dy).hex()
        u,v=cos(radians(angle))*size,sin(radians(angle))*size
        origin=[x,floor(obj['pos'])+dy,z]
        for i,(ident,m) in enumerate(assets[obj['asset']]):
            key=f"FE_Model_{j}_{obj['asset']}_{pose}" if not i else f'FE_Part_{j}_{i}'
            g=add('mesh/'+ident,1,7,key=key,shader='Default')
            rows=[]
            for k in range(0,12,3):
                a,b,c=m[k:k+3]
                rows.append([u*a-v*c,b*size,v*a+u*c,0])
            rows[3]=[rows[3][k]+origin[k] for k in range(3)]+[1]
            items[g]['body']['Local location matrix']=[rows[:2],rows[2:]]
    add('WallSpot',1281,3,(-54,24))
    for k,p in [('PrimarySurvivorsSpawnFlag',pts['Spawn'][0]),('NewPplPlace',(3,-141)),('ApelFlag',(0,12)),
                ('ENDLESS_Intro',(0,0)),('GeneratorLookUp',(0,0)),('[CS]_intro1',(6,-84)),('[CS]_intro2',(3,-26)),
                ('Camera1',(0,-32)),('Camera2',(25,-16)),('Camera3',(-13,50)),('FailExplode',(0,-12)),
                ('PunishmentPlaceLocationFlag',(8,4)),('PublicConversionLocation',(7,-4))]:
        add(k,2,2,p,y=floor(p) if k=='PrimarySurvivorsSpawnFlag' else 0,render=32,deg=-90 if k=='ENDLESS_Intro' else 90)
    for label,positions in [('AutomatonWaypoint',[(0,z) for z in range(-90,100,18)]),
            ('CemeteryLocationFlag',[(-28,-83),(35,-82),(-23,93),(49,98)]),
            ('ExpeditionPlace',[(x,z) for x in (-34,-24,-14,0,33,40) for z in (-212,213)])]:
        for j,p in enumerate(positions):add(label,2,2,p,key=f'{label}_{j:03}',render=32)
    for key in ['07','12','18','04','00','07_NoFog','12_NoFog','18_NoFog','04_NoFog','00_NoFog','00_End','04_End','07_End','12_End','18_End']:
        add('FSE_'+key,9,6,render=32)
    probes=[(x,z) for z in range(-264,265,44) for x in range(-264 if wide else -132,265 if wide else 133,44)]
    probe=template(ref('LightProbe_Range66',1))['Components'][0]['GUID']
    for i,p in enumerate(probes):
        add('LightProbe_Range66',1,6,p,key=f'Sky_{i:03}',y=7,flags=(0,260),render=8388608,
            components=[comp('LightProbeComponent',probe,CollectionIndex=i)])
    data=s.encode(dict(name=route,scene=scene,items=items),codec)
    cat[ground]=dict(label=stem,kind=22)
    model=s.decode(data,codec,cat)
    check(s.encode(model,codec)==data,'escena')
    cycles=[g['cycles'] for g in s.placement(model)['graphs']]
    check(cycles==[[len(r)] for r in layout['rings']],'ciclos')
    gi=lighting(lights,probes)
    info=illumination(gi,lights,cat)
    check(info['rows']==len(probes)*len(lights) and not info['missing'],'luz')
    print(len(items),'entidades',cycles,info)
    parts={'binaryscene':data,'gi':gi,'opt':b'','binarytemplate':terrain(codec,ground)}
    refs[stem]=22
    textures={p.name:p.read_bytes() for p in sorted(folder.glob('*.texture'))}
    for channel in ('albedo','pbr'):
        xml='<TextureArrayDescriptor><Properties ClassName="TextureArrayDescriptor"><Prop Name="Texture array element">'
        for i,k in enumerate(['Snow','SnowDark','BASE_SnowMud','ENV_Mud_002','ENV_Mud_003','ENV_Mud_004','ENV_BrickGround_001','ENV_Mud_001','ENV_Mud_005']):
            filename=k+('_COL' if channel=='albedo' else '_NOR')
            if i<2:filename=(['Snow_COL','Snow_COL_dark'][i] if channel=='albedo' else 'Snow_Flat_NOR_shiny')
            if i==7 and channel=='albedo':filename=k
            path='Environment/Terrain/Substances/'+filename+'.dds'
            tid=spatial.graphics.frostarchive.murmur2(path.lower().replace('.dds','.texture').encode())
            check(db.execute("select 1 from resource where pack='textures-s3' and id=?",(f'{tid:08x}',)).fetchone(),path)
            xml+='<Entry><Properties ClassName="TextureArrayElement"><Prop Name="Texture file name" Value="'+path+'" />'
            xml+=''.join(f'<Prop Name="Texture tiling {axis}" Value="{80 if i<2 else 55}" />' for axis in 'XY')
            xml+='</Properties></Entry>'
        textures[channel+'.texarray']=(xml+'</Prop></Properties></TextureArrayDescriptor>\n').encode()
    def entry(key,param,flags):return typed('ResourceEntry',Name=key,Parameter=param,Flags=flags)
    pre=typed('ResourceList',**{k:typed('ResourceArray',Resources=[]) for k,_ in codec.fields('ResourceList')})
    pre['Templates']['Resources']=[entry('templates/'+k,v,0) for k,v in sorted(refs.items())]
    for k in sorted(textures):
        if k!='cover.texture':
            pre['Textures']['Resources'].append(entry(stem+'.'+k.replace('.texture','.dds'),0,
                {'albedo.texarray':5120,'pbr.texarray':5124}.get(k,4100)))
    if motion:
        # Las piezas y el efecto los resuelve el perfil local por sus referencias.
        for channel in ('ALB','NOR'):
            pre['Textures']['Resources'].append(entry('Resources/Picable/FF_Invernia04_'+channel+'_00.dds',0,4100))
    parts['reslist']=codec.encode('ResourceList',pre)
    check(codec.parse(parts['reslist'],'ResourceList')['Templates']['Resources'],'precarga')
    parts.update(textures)
    db.close()
    header=dict(schema='FrostCity/3' if motion else 'FrostCity/1',id=name,labels=labels,
                files=[[k,len(v)] for k,v in parts.items()])
    block=json.dumps(header,ensure_ascii=False,separators=(',',':')).encode()+b'\n'+b''.join(parts.values())
    check(block.find(b'\n',0,4096)>0 and len(block)<=112*1024**2,'Escena demasiado grande para FrostCity.')
    packed=zlib.compress(block,6)
    check(len(packed)<=48*1024**2,'La escena supera 48 MiB comprimida.')
    return header,packed

def package(folder,dest):
    h,payload=make(folder)
    name=h['id']
    key='Maps/'+name+'.frostscene'
    spec=dict(id=name,name=h['labels'][0],version='0.1.1',type='bundle',gameVersion='1.6.1',framework='>=4.48',
              dependencies=[],content={key:sha(payload)})
    with zipfile.ZipFile(dest/(name+'.zip'),'x') as out:
        for path,body in [('mod.json',json.dumps(spec,ensure_ascii=False,indent=2).encode()),(key,payload)]:
            out.writestr(zipfile.ZipInfo(name+'/'+path,(2026,12,20,0,0,0)),body)
    print(spec)
if __name__=='__main__':package(*map(Path,sys.argv[1:]))


def texture(side,fmt,body,levels=1,height=None):
    height=height or side
    stride={21:4,111:2,0x35545844:1}[fmt]
    header=struct.pack('<4I',side,height,fmt,levels)
    size=0
    for i in reversed(range(levels)):
        w,h=side>>i,height>>i
        size+=w*h*stride
        header+=struct.pack('<HHI',w,h,w*h*stride)
    check(size==len(body),'Tamaño incorrecto de textura')
    return header.ljust(144,b'\0')+body


def reduced(data,factor,stride,blocks=1024):
    # Muestra central por bloque. Los índices de material y los bloques BC3 son discretos.
    width=blocks*stride
    out=bytearray(width*blocks)
    for y in range(blocks):
        start=((y*factor+factor//2)*width+stride//2)*factor
        for c in range(stride):
            i=start+c
            out[y*width+c:(y+1)*width:stride]=data[i:i+width*factor:stride*factor]
    return bytes(out)


def surface(folder,layout):
    def save(key,*args,**kw):
        (folder/(key+'.texture')).write_bytes(texture(*args,**kw))
    heights=(folder/'height.bin').read_bytes()
    layers=(folder/'layers.bin').read_bytes()
    blend=(folder/'blend.bin').read_bytes()
    low=reduced(heights,4,2)
    save('hm',4096,111,heights)
    save('hm_low',1024,111,low)
    for tag,n,levels in [('',2048,12),('_low',1024,1)]:
        save('materiallayer'+tag,n,21,reduced(layers,2,4) if tag else layers)
        save('materialblend'+tag,n,0x35545844,reduced(blend,2,16,256) if tag else blend)
        save('complementarypbr'+tag,n,21,bytes([0,128,172,128])*sum((n>>i)**2 for i in range(levels)),levels)
    save('density',64,21,b'\xff'*16384)
    save('softness',64,21,bytes(16384))
    save('cover',1440,21,cover(low,layout),height=810)


def cover(low,layout):
    # Relieve sombreado a partir del mismo campo que se entrega al motor. Norte hacia arriba.
    z=[int(v*100) for v, in struct.iter_unpack('<e',low)]
    palette=[bytes((min(255,i+24),i,max(0,i-24),255)) for i in range(256)]
    result=bytearray()
    for y in range(810):
        row=(915-y)*1024
        line=bytearray()
        for x in range(2,1022):
            k=row+x
            light=148+z[k]//2+12*(z[k-2]+z[k+2048]-z[k+2]-z[k-2048])
            line.extend(palette[min(230,max(44,light))])
        result.extend(line[:4]*210+line+line[-4:]*210)
    def mark(p,r,color):
        x,y=round(720+p[0]/.75),round(403-p[1]/.75)
        for j in range(-r,r+1):
            w=math.isqrt(r*r-j*j)
            if 0<=y+j<810:
                start=((y+j)*1440+x-w)*4
                result[start:start+4*(2*w+1)]=color*(2*w+1)
    for key,points in layout['sites'].items():
        for p in points:
            mark(p,2 if key=='Trees' else 5,b'\x53\x46\x30\xff')
    for group in layout.get('resources',{}).values():
        for item in group:mark(item['pos'],4,b'\x53\x46\x30\xff')
    mark([0,0],12,b'\x30\x26\x19\xff')
    mark([0,0],8,b'\x34\xa3\xfb\xff')
    return result


def export(folder,profile):
    layout=json.loads((folder/'layout.json').read_bytes())
    motion=None
    if layout.get('animated'):
        from custom_city import local_motion
        motion=local_motion(profile)
    surface(folder,layout)
    import os
    from custom_city import altitude
    heights=(folder/'height.bin').read_bytes()
    assets=json.loads((Path(os.environ['FROSTEDITOR_RESOURCES'])/'Assets.json').read_bytes())
    _,packed=make(folder,motion,lambda p:altitude(heights,p),{o['id']:o['parts'] for o in assets})
    with (folder/'city.frostscene').open('xb') as f:f.write(packed)
