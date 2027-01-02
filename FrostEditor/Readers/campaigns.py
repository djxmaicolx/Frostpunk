"""Visor privado F7. Generar en la carpeta de las referencias, sin modificar los originales."""
from contextlib import closing
import hashlib
import json
import re
import sqlite3
import struct
import tempfile
import argparse
from pathlib import Path
import subprocess
from unicodedata import normalize
from urllib.parse import quote, unquote
import shutil

from new_home import packed, spatial, scenes, check
from campaign_environment import Environment, network, rgb
from campaign_camera import fit, DETAIL

# Nombre, escena, hash de escena y foto, capas de rocas, fotograma y capítulos.
PROFILES = [
    ('Un Nuevo Hogar','13c36b98','dbea48586734','71299aca9c25',{10,63},
     [(5,'Cráter'),(26,'Carbón'),(52,'Nieve y árboles'),(80,'Generador')]),
    ('Las Arcas','06a7bdeb','5d093224bab1','2b886b031b62',{34,35,36,39,46},
     [(142,'Las arcas'),(18,'Desfiladero'),(82,'Bosque'),(102,'Generador')]),
    ('Los Refugiados','814a3248','6656553680dc','5b83461a5183',{7,48},
     [(4,'Panorámica'),(21,'Accesos'),(68,'Almacén'),(98,'Depósitos')]),
    ('La Caída de Invernia','f3b88360','6a180957d3c4','5ae3a70a7523',{6,22,30,32,33,35},
     [(12,'Ciudad'),(53,'Estructuras'),(68,'Construcción'),(82,'Calles')]),
    ('El Último Otoño','0d8ed6c5','2bf86f7c1896','ea53bc33032b',{8,46},
     [(14,'Pozo'),(57,'Bosque'),(76,'Costa'),(108,'Bahía')]),
    ('Al Límite','5c086a66','dd877b3e09c2','4f64cbc2df11',{35},
     [(4,'Panorámica'),(28,'Torre'),(75,'Construcción'),(91,'Desnivel')])]


class Palette:
    """Resuelve los mapas de color de la primera variante y conserva sus mipmaps."""
    def __init__(self,db):
        self.rows=spatial.frost.Textures(db.execute("select * from resource where pack='textures-s3'"))
        self.images={}
        self.normals={}

    def color(self,block):
        for match in re.finditer(rb'[ -~]{3,170}\.dds',block,re.I):
            path=match[0].decode().lower().replace('\\','/')[:-4]+'.texture'
            if not re.search(r'(?:_(alb|col|dif|diff|color|c|d)(_|\.| )|[0-9]col\.|/re_wood_002\.)',path):
                continue
            row=self.rows.get(path)
            if row is not None:
                color=self.texture(row)
                if color and color not in self.normals:
                    for m in re.finditer(rb'[ -~]{3,170}\.dds',block[match.end():],re.I):
                        name=m[0].decode().lower().replace('\\','/')[:-4]+'.texture'
                        if re.search(r'(_nor|[0-9]nor\.|_n\.)',name) and name in self.rows:
                            normal=self.texture(self.rows[name],channels='normal')
                            if normal:self.normals[color]=normal
                            break
                return color
        return None

    def mask(self,row,side):
        raw=spatial.frost.ARCHIVE.read(row)
        w,h,fmt,n=struct.unpack_from('<4I',raw)
        check(w==h and w>=side,'Dimensiones de máscara')
        if fmt==111:
            check(n==1 and len(raw)==144+2*w*h,'Máscara del generador')
            stride=w//side
            pixels=bytes(min(255,max(0,round(440*struct.unpack_from('<e',raw,144+2*(j*w+i))[0])))
                         for j in range(stride//2,w,stride) for i in range(stride//2,w,stride))
        else:
            check(raw[8:12]==b'DXT5' and struct.unpack_from('<HHI',raw,16+8*(n-1))==(w,h,w*h),'Máscara DDS')
            dds=b'DDS '+struct.pack('<31I',124,0x81007,h,w,w*h,0,1,*[0]*11,32,4,fmt,*[0]*5,4096,0,0,0,0)
            with tempfile.NamedTemporaryFile(suffix='.dds') as file:
                file.write(dds+raw[-w*h:])
                file.flush()
                pixels=subprocess.check_output(['ffmpeg','-loglevel','error','-i',file.name,'-frames:v','1',
                         '-vf',f'scale={side}:{side}:flags=area','-pix_fmt','gray','-f','rawvideo','-'])
        check(len(pixels)==side*side and max(pixels)>min(pixels),'Máscara sin datos')
        return dict(side=side,v=packed(pixels),source=row['id'])

    def texture(self,row,channels=None,raw=None):
        key=row['id']
        if key in self.images:
            return key
        if raw is None: raw=spatial.frost.ARCHIVE.read(row)
        w,h,fmt,n=struct.unpack_from('<4I',raw)
        if raw[8:12] not in (b'DXT1',b'DXT3',b'DXT5') or h==0xffffffff:
            return None
        check(1<=n<=16,'Niveles DDS')
        levels=[struct.unpack_from('<HHI',raw,16+8*i) for i in range(n)]
        check(sum(m[2] for m in levels)+144==len(raw),'Tamaño DDS')
        alpha='environment/tree/' in row['resolved']
        limit=1024 if alpha or any(x in row['resolved'] for x in ('generator','silo','reloading','holepart','street','cliff','rock','tent_003')) else 512
        if channels:limit=1024 if 'cliff' in row['resolved'] or 'wall' in row['resolved'] else 512
        if channels=='sprite' or 'buildings/' in row['resolved']:limit=1024
        index=max([i for i,(a,b,_) in enumerate(levels) if max(a,b)<=limit] or [0])
        x,y,length=levels[index]
        pos=144+sum(m[2] for m in levels[:index])
        check(length==((x+3)//4)*((y+3)//4)*(8 if raw[8:12]==b'DXT1' else 16),'Bloques DDS')
        dds=b'DDS '+struct.pack('<31I',124,0x81007,y,x,length,0,1,*[0]*11,32,4,fmt,*[0]*5,4096,0,0,0,0)
        with tempfile.NamedTemporaryFile(suffix='.dds') as file:
            file.write(dds+raw[pos:pos+length])
            file.flush()
            scale=f'scale=min(iw\\,{limit}):min(ih\\,{limit}):force_original_aspect_ratio=decrease'
            pipeline=['ffmpeg','-loglevel','error','-i',file.name,'-frames:v','1','-vf',scale]
            if channels:
                # Las texturas de relieve de este perfil suelen guardar XY en alfa y verde.
                rgba=subprocess.check_output(pipeline+['-pix_fmt','rgba','-f','rawvideo','-'])
                a,g=rgba[3::4],rgba[1::4]
                if channels=='normal' and not all(79<sum(c)/len(c)<177 for c in (a,g)):
                    return None
                pixels=bytearray(len(a)*3)
                pixels[::3],pixels[1::3],pixels[2::3]=a,g,rgba[::4]
                if channels=='sprite':
                    # El canal alfa de las hojas XYBA contiene la silueta de cada fotograma.
                    check(max(a)>min(a),'Atlas sin opacidad')
                    pixels[1::3]=pixels[2::3]=a
                check(len(a)==min(limit,x)*min(limit,y),'Tamaño de relieve')
                pipeline=['ffmpeg','-loglevel','error','-f','rawvideo','-pix_fmt','rgb24',
                          '-s',f'{min(limit,x)}x{min(limit,y)}','-i','-','-frames:v','1','-pix_fmt','yuvj444p']
                alpha=False
            jpg=subprocess.check_output(pipeline+['-q:v','3','-f','image2pipe','-c:v','png' if alpha else 'mjpeg','-'],
                                        input=pixels if channels else None)
        check(jpg[:2] in (b'\xff\xd8',b'\x89P'),'Textura vacía')
        self.images[key]=packed(jpg)
        return key


def index_groups(raw,offset,size,count,palette,partial=False):
    # Cada grupo empieza en un índice par. No interpretar el relleno como vértice.
    cursor=total=prev=0
    data=[]
    tail=raw[offset+size:]
    for match in re.finditer(rb'(?=(.{12})\1\1)',tail,re.S):
        start,n,base=struct.unpack('<3I',match[1])
        if start!=cursor or base or not 0<n<=count-total:
            continue
        texture=palette.color(tail[prev:match.start()])
        data.append((texture,raw[offset+2*start:offset+2*start+6*n]))
        prev=match.end()+36
        total+=n
        cursor=start+3*n+(n%2)
        if total==count and cursor*2==size:
            return data
    if size==6*count:
        # Un único intervalo sin cabecera de grupo también puede declarar un albedo.
        # No extender un material sobre grupos parcialmente identificados.
        return [(palette.color(tail) if partial and not data and len(set(re.findall(rb'[ -~]{3,170}_(?:alb|col|dif|diff|color|c|d)(?:_[^\x00]*)?\.dds',tail,re.I)))==1 else None,raw[offset:offset+size])]
    if partial:
        # Hay plantillas que solo declaran una selección del búfer compartido.
        # Dibujar únicamente rangos explícitos, sin confundir relleno con triángulos.
        spans={}
        prev=0
        for match in re.finditer(rb'(?=(.{12})\1\1)',tail,re.S):
            start,n,base=struct.unpack('<3I',match[1])
            if base or start%2 or not 0<n<=count or 2*(start+3*n)>size:
                continue
            if start not in spans:
                spans[start]=(palette.color(tail[prev:match.start()]),raw[offset+2*start:offset+2*start+6*n])
            prev=match.start()+36
        if spans and all(i+len(spans[i][1])//2<=j for i,j in zip(sorted(spans),sorted(spans)[1:])):
            return [spans[i] for i in sorted(spans)]
    raise ValueError(f'Grupos incompletos {total}/{count} {cursor*2}/{size}')


def mesh_buffers(row,codec,preview=False,raw=None):
    """Primera malla de representación. Validar límites, tamaños e índices antes de soldar."""
    if raw is None: raw=spatial.frost.load(row)
    body=spatial.graphics.decode_template(raw,row,codec)
    start=body['$end']
    box=[v[:3] for v in body['Static bounding box']]
    for k in range(start,min(start+(100000 if preview else 50000),len(raw)-28)):
        n,stride=struct.unpack_from('<II',raw,k)
        if stride not in (36,44,52) or not 3<=n<=65535 or struct.unpack_from('<Q',raw,k+20)[0]!=n*stride:
            continue
        end=k+28+n*stride
        if end+20>len(raw):
            continue
        count,_,_,_,size=struct.unpack_from('<5I',raw,end)
        if not count or not 6*count<=size<=6*count+256 or end+20+size>len(raw):
            continue
        vs=list(struct.iter_unpack(f'<3f{stride-12}x',raw[k+28:end]))
        actual=spatial.bounds(vs)
        if actual!=box:
            # Cuatro modelos animados tienen una envolvente distinta a su pose estática.
            if not preview or row['id'] not in ('a6f2469a','d2997be2','d3ee969c','fd32e7e2'):
                continue
            box=actual
        return raw,box,k,stride,vs,end,size,count
    raise ValueError('Perfil de geometría '+row['label'])


def geometry(row,codec,palette,preview=False,raw=None):
    raw,box,k,stride,vs,end,size,count=mesh_buffers(row,codec,preview,raw)
    # Cuantización en el marco local, resolución proporcional al tamaño de la pieza.
    mid=[(x+y)*.5 for x,y in zip(*box)]
    unit=max(y-x for x,y in zip(*box))/32000
    # UV0 en dos binary16. Las costuras conservan sus coordenadas distintas.
    vertices={}
    lookup=[]
    for i,v in enumerate(vs):
        uv=struct.unpack_from('<2e',raw,k+28+i*stride+32)
        normal=struct.unpack_from('<3h',raw,k+28+i*stride+12)
        if not .96<sum((x/32768)**2 for x in normal)<1.04:
            normal=(0,0,0)
        key=tuple(round((x-o)/unit) for x,o in zip(v,mid))+uv+tuple(round(x*127/32768) for x in normal)
        lookup.append(vertices.setdefault(key,len(vertices)))
    faces=bytearray()
    parts=[]
    try:
        groups=index_groups(raw,end+20,size,count,palette,preview)
    except ValueError as exc:
        raise ValueError(row['label']) from exc
    for tex,indices in groups:
        start=len(faces)//2
        for a,b,c in struct.iter_unpack('<3H',indices):
            a,b,c=lookup[a],lookup[b],lookup[c]
            if a!=b and a!=c and b!=c:
                faces.extend(struct.pack('<3H',a,b,c))
        if len(faces)//2>start:
            parts.append([start,len(faces)//2-start,tex])
    check(faces,'Malla vacía')
    return dict(v=packed(b''.join(struct.pack('<3h',*p[:3]) for p in vertices)),
                uv=packed(b''.join(struct.pack('<2e',*p[3:5]) for p in vertices)),parts=parts,
                normals=packed(b''.join(struct.pack('<3b',*p[5:]) for p in vertices)),
                f=packed(faces),o=mid,u=unit,name=row['label'])



def terrain(db,row,codec,matrix,origin):
    body=spatial.graphics.decode_template(spatial.frost.load(row),row,codec)
    lo,hi=spatial.box_transform(body['Static bounding box'],matrix)
    check(all(matrix[i][j]==0 for i in range(3) for j in range(3) if i!=j),'Rotación del suelo')
    path,=db.execute('select path from template where key=?',(row['key'],)).fetchone()
    tex,=db.execute("select * from resource where pack='textures-s3' and resolved=?",
                    (path.removesuffix('.binarytemplate')+'.hm.texture',))
    raw=spatial.frost.ARCHIVE.read(tex)
    check(spatial.height(raw,0,0)['size']==[4096,4096],'Alturas')
    factor=matrix[1][1]*body['Height displacement']
    grid=bytearray()
    for j in range(4,4096,8):
        for i in range(4,4096,8):
            val,=struct.unpack_from('<e',raw,144+2*(4096*j+i))
            grid.extend(struct.pack('<h',round(256*(val*factor+matrix[3][1]-origin[1]))))
    # Detalle de pendientes de la altura original a dos veces la resolución de la malla.
    step=lo[0]-hi[0]
    slopes=bytearray()
    for j in range(2,4096,4):
        for i in range(2,4096,4):
            k=144+2*(4096*min(j,4093)+min(i,4093))
            for d in (4,16384):
                a,=struct.unpack_from('<e',raw,k-d)
                b,=struct.unpack_from('<e',raw,k+d)
                slopes.append(max(0,min(255,round(128+180*1024*(b-a)*factor/step))))
            slopes.append(128)
    normal=subprocess.check_output(['ffmpeg','-loglevel','error','-f','rawvideo','-s','1024x1024',
                    '-pix_fmt','rgb24','-i','-','-frames:v','1','-pix_fmt','yuvj444p','-q:v','3',
                    '-f','image2pipe','-c:v','mjpeg','-'],input=slopes)
    return dict(side=512,slopes=packed(normal),v=packed(grid),source=spatial.frost.ARCHIVE.texture_hashes[tex['id']],x=lo[0]-origin[0],z=lo[2]-origin[2],
                width=hi[0]-lo[0],depth=hi[2]-lo[2])


def group(scene,item,label,rocks):
    layer=item['layer']
    if label.startswith(('hanging_Light_01','CMP_Light_Hanging_0')):
        return 'city'
    if label.startswith(('RES_Metal_Half','RES_Wood_Half','RES_Wood_End','RES_Coal_0')) or label=='RES_Steel':
        return 'deposit'
    if layer in rocks and item['kind']==1 and label!='ENV_FakeGround':
        return 'rock'
    if label in ('Generator','Generator_Winterhome','CentralReloading','SeedlingsArk','Stockpiles','Vault',
                 'WallSpot_SettlementDepot_Reconquest','plot','Elevator') or (scene=='0d8ed6c5' and layer==77):
        return 'city'
    if (scene=='f3b88360' and layer==1 and item['kind']==1281 or
        scene=='5c086a66' and (label.startswith(('RES_Bunkhouse','RES_Guardpost')) or label=='Beacon')):
        return 'ruin' if label.startswith('RES_') else 'city'
    if re.match(r'RES_Wood_\d+|RES_Forest_|tree_\d+',label):
        return 'forest'
    if label.startswith('RES_Pickable_'):
        return 'wood' if 'Wood' in label else 'coal' if 'Coal' in label else 'steel' if 'Steel' in label else 'core'
    if label.startswith(('RES_Coal_4','RES_Steel_','RES_Underground','Dock1','Dock2','Dock3','Dock4')):
        return 'deposit'


def parts(row,refs,codec,parents=()):
    if row['kind']==1:
        yield row,spatial.IDENTITY
        return
    if row['kind'] not in (5,1281):
        return
    check(row['key'] not in parents,'Referencia circular')
    b=codec.decode_template(spatial.frost.load(row),row)['body']
    for el in spatial.entities.atlas.walk(b):
        if el['$type']!='CompoundTemplateElement' or el['HiddenInGame'] or el['Parent bone name']:
            continue
        path=el['Template name'].replace('\\','/').lower()+'.binarytemplate'
        child=refs.get(path)
        if not child:
            continue
        name=el['Name'].lower().lstrip('~')
        if not (child['label'].lower().startswith(('pine_alive','pickablecoalendless','pickablesteellendless',
                'bld_lamp_','prety2','bld_door_','coal_oldone_','res_ironore_02','bld_chimney_','bld_expeditioncenter_gate','res_coal_scattered_coalthumper',
                'coal_001_lp','res_coal_005','light_rig_generator','light_rig_centralreloading','hanging_light_','standing_light_','steel_01_lp','steel_03_lp','res_iron_ore','walldrillslotrefugees')) or name in ('mesh','main','main2','main_01','main_02','mech_01','pile','scianka',
                         'part1','part2','shack','slot1','unbound','mesh_one') or
                child['label'].lower().startswith(('tree_','res_tree','env_tree','res_woodpicable')) or
                child['label']=='res_wood'):
            continue
        local=spatial.rows(el['Location matrix'])
        for mesh,mat in parts(child,refs,codec,parents+(row['key'],)):
            yield mesh,[spatial.transform(v,local) for v in mat]


def camera_profile(db):
    atlas=scenes.entities.atlas
    row=db.execute("select *,resolved as src,NULL as version from resource where pack='common' and resolved='configs/frostpunkgameconfig.bin'").fetchone()
    _,game,_=atlas.verify(atlas.read_schema(),row,'game','1.6.1')
    levels={a['GUID']:a for a in atlas.walk(game) if a['$type']=='FrostpunkCameraZoomLevelEntry'}
    city=game['Default camera']
    stops=[levels[g] for g in city['Zoom levels'] if levels[g]['DistanceFromTarget']<1000]
    check(len(stops)==4 and all(l['FOV']==55 for l in stops),'Perfil de cámara')
    return dict(stops=[[l['DistanceFromTarget'],l['PitchDegrees'],l['Target vertical offset']] for l in stops],
                keyboard=[[l['Camera keyboard move speed'],l['XZ camera movement cap']] for l in stops],
                orbit=city['Orbit keyboard sensitivity'],
                duration=round(1000*city['Zoom level transition time']),fov=stops[0]['FOV'],source=row['sha'])


def collect():
    meshes={}
    cache={}
    maps=[]
    with closing(spatial.frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        palette=Palette(db)
        codec=scenes.entities.Codec(scenes.profile.schema())
        catalog=scenes.templates(db)
        rows={g['binaryscene']['id']:g['binaryscene'] for g in scenes.inventory(db).values()}
        refs={r['key']:r for r in spatial.graphics.inventory(db)}
        paths={p:refs[k] for k,p in db.execute('select key,path from template') if p and k in refs}
        env=Environment(db,refs,paths,codec,palette)
        for title,scene,sha,pic,rocks,chapters in PROFILES:
            row=rows[scene]
            check(row['sha'].startswith(sha),'Cambio de escena')
            model=scenes.read_scene(row,codec,catalog)
            world=spatial.hierarchy(model,catalog)
            items=model['items']
            origin=next((world[g][3][:3] for g,i in items.items() if i['name']=='Generator_000'),[0,0,0])

            def local(v):
                return [round(x-y,5) for x,y in zip(v,origin)]

            lights=[]
            for g,item in items.items():
                if item['kind'] not in (8,19):
                    continue
                params=item['body']
                physical=item['kind']==19
                if physical:
                    params=params['Common']
                color,power=params['Color']
                radius=params['Max radius' if physical else 'End falloff']
                if radius>0:
                    lights.append(dict(name=item['name'],p=local(world[g][3]),radius=radius,
                                       rgb=rgb([color]),
                                       physical=physical,power=params['Intensity'] if physical else power))
            check(0<len(lights)<=64,'Fuentes puntuales')
            positions={i['name']:local(world[g][3]) for g,i in items.items()}
            rings=[[local(world[g][3]) for g in p['order']] for p in spatial.contours(model,world,catalog)]
            views=[fit(scene,positions,movie) for movie in (0,1,2)]
            terrain_row,=[g for g,i in items.items() if i['name']=='SNOW_TERRAIN']
            grid=terrain(db,refs[items[terrain_row]['template']],codec,world[terrain_row],origin)
            objects=[]
            for g,item in items.items():
                ref=refs.get(item['template'])
                if not ref or item['name']=='Vault_001':
                    continue
                kind=group(scene,item,ref['label'],rocks)
                if not kind:
                    continue
                instances=[]
                if not ref['label'].startswith('Dock'):
                    if ref['key'] not in cache:
                        cache[ref['key']]=list(parts(ref,paths,codec))
                    for mesh,m in cache[ref['key']]:
                        key=mesh['id']
                        if key not in meshes:
                            meshes[key]=geometry(mesh,codec,palette)
                        matrix=[spatial.transform(v,world[g]) for v in m]
                        flat=[round(x,6) for v in matrix[:3] for x in v[:3]]+local(matrix[3])
                        instances.append([key,flat])
                objects.append([kind,item['name'],local(world[g][3]),instances,g,env.effects(ref,world[g],local)])
            check(all(v['median']<50 for v in views) and rings and len(objects)>50,'Revisar '+title)
            print(title,len(objects),sum(len(o[3]) for o in objects),'mallas',len(rings[0]),'puntos',
                  [o[1] for o in objects if not o[3] and o[0] not in ('deposit','forest')][:10],flush=True)
            maps.append(dict(title=title,id=scene,sha=row['sha'],origin=origin,views=views,land=grid,
                             streets=network(items,local),lighting=env.lighting(items,scene),weather=env.weather(scene),water=env.water(items,world,local),
                             rings=rings,objects=objects,lights=lights,chapters=chapters,seconds=DETAIL[scene][0]))
        street={}
        source=env.street['Street mesh sets'][0]
        for kind,name in [('straight','straight'),('end','end'),('turn','L-turn'),('tee','T-cross'),('cross','X-cross')]:
            street[kind]=[]
            for entry in source['Node '+name+' meshes']:
                (r,_),=parts(refs[entry['Template']],paths,codec)
                meshes[r['id']]=geometry(r,codec,palette)
                street[kind].append(r['id'])
        check(len(street['straight'])==7,'Módulos de calle')
        for m in maps:
            name='moss/moss_full2_col' if m['id']=='0d8ed6c5' else 'snow_col_dark'
            m['land']['color']=palette.texture(palette.rows['environment/terrain/substances/'+name+'.texture'])
        camera=camera_profile(db)
    return dict(meshes=meshes,maps=maps,textures=palette.images,normals=palette.normals,street=street,environment=env.shared,camera=camera)


def editor(atlas,out):
    out.mkdir(parents=True,exist_ok=True)
    cities={c['id']:c for c in json.loads((out.parent/'Maps.json').read_text()) if 'campaign' in c['titles']}
    check(len(cities)==len(atlas['maps'])==6,'Campañas del editor')
    for m in atlas['maps']:
        from references import attach
        attach(m)
        city=cities[m['id']]
        check(city['sha']==m['sha'],'Escena de otra versión')
        points={o[4]:o[2] for o in m['objects']}
        for p in city['points']:
            x,_,z=points[p['id']]
            check(abs(x+m['origin'][0]-p['pos'][0])<.0001 and abs(z+m['origin'][2]-p['pos'][1])<.0001,
                  'Coordenadas distintas entre plano y modelo')
    from terrain_export import export
    export(atlas,out.parent/'Terrain')
    (out/'atlas.js').write_text('const atlas='+json.dumps(atlas,allow_nan=False,separators=(',',':'))+';')
    for js in ['campaign_model.js','campaign_render.js']:
        shutil.copyfile(Path(__file__).parent/js,out/js)
