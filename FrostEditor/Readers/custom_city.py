"""Lectura local de FrostCity. No se extraen rutas del ZIP ni se ejecutan sus archivos."""
import hashlib
import json
import math
from pathlib import Path
import re
import stat
import struct
import zipfile
import zlib

import scenes


def require(ok, message='El mapa FrostCity está incompleto o no es compatible.'):
    if not ok:
        raise ValueError(message)


def payload(path):
    limit = 48*1024**2
    require(path.is_file() and path.stat().st_size <= 64*1024**2, 'El mapa supera 64 MiB.')
    if path.suffix.lower() == '.frostscene':
        require(path.stat().st_size <= limit)
        return path.read_bytes(), {}, None
    with zipfile.ZipFile(path) as archive:
        members=[i for i in archive.infolist() if not i.is_dir()]
        names={i.filename for i in members}
        scenes=[name for name in names if name.lower().endswith('.frostscene')]
        require(len(scenes)==1 and len(members)==len(names) and len(names) in (2,4),
                'El ZIP debe contener una ciudad y, opcionalmente, su comportamiento.')
        def read(key, maximum):
            require(key in names,'Falta '+key)
            member=archive.getinfo(key)
            require(member.orig_filename==key and 0<member.file_size<=maximum and not member.flag_bits&1
                    and member.compress_type in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED)
                    and stat.S_IFMT(member.external_attr>>16) in (0,stat.S_IFREG))
            return archive.read(member)
        key=scenes[0]
        match=re.fullmatch(r'(?:(?P<root>[a-z][a-z0-9_]{0,62})/)?Maps/(?P<id>[a-z][a-z0-9_]{0,62})[.]frostscene',key)
        require(match and match['root'] in (None,match['id']))
        name=match['id']
        packed=read(key,limit)
        spec=json.loads(read((name+'/' if match['root'] else '')+'mod.json',65536))
        rel='Maps/'+name+'.frostscene'
        require(isinstance(spec,dict) and spec.get('id')==name and
                spec.get('content')=={rel:hashlib.sha256(packed).hexdigest()},
                'El mapa no coincide con su manifiesto.')
        logic=None
        if len(names)==4:
            owner=name+'_logic'
            doc=json.loads(read(owner+'/mod.json',65536))
            behavior='Behaviors/main.json'
            logic=read(owner+'/'+behavior,1048576)
            require(match['root']==name and isinstance(doc,dict) and doc.get('id')==owner and
                    doc.get('type')==spec.get('type')=='bundle' and doc.get('framework')=='>=0.6' and
                    doc.get('gameVersion')==spec.get('gameVersion')=='1.6.1' and
                    doc.get('version')==spec['version'] and doc.get('author','')==spec.get('author','') and
                    spec.get('dependencies')==[] and doc.get('dependencies')==[dict(id=name,version='>='+spec['version'])] and
                    doc.get('content')=={behavior:hashlib.sha256(logic).hexdigest()} and
                    isinstance(json.loads(logic.decode('utf-8')),dict),
                    'El comportamiento no coincide con la ciudad, versión o contenido declarados.')
        return packed,spec,logic


def march(parts, out):
    # Pose inicial de los búferes MeshSolid. Las curvas de Liquid quedan en el mod.
    hull = bytearray()
    total = 0
    names = {k for k in parts if k.startswith('iv04_parte_')}
    require(names == {'iv04_parte_00_1'} | {'iv04_parte_%02d_0'%i for i in range(32)})
    for name in sorted(names):
        raw = parts[name]
        count, stride = struct.unpack_from('<II',raw,445)
        require(0 < count <= 65535 and stride == 36)
        end = 473+36*count
        n = struct.unpack_from('<I',raw,end)[0]
        total += n
        require(0 < n <= 100000 and total <= 250000 and end+20+n*6 <= len(raw))
        vertices = [struct.pack('<8f',x,y,z,a/32767,b/32767,c/32767,u,v)
                    for x,y,z,a,b,c,u,v in struct.iter_unpack('<3f3h14x2e',raw[473:end])]
        mesh = b''.join(vertices[i] for i, in struct.iter_unpack('<H',raw[end+20:end+20+n*6]))
        hull.extend(mesh)
    (out/'acorazado.mesh').write_bytes(hull)
    # Atlas BC3 de color plano por bloque en este perfil.
    pixels = parts['FF_Invernia04_ALB_00.texture']
    require(pixels[:12]==struct.pack('<II4s',256,256,b'DXT5') and len(pixels)>=65536)
    colors = bytearray()
    for c, in struct.iter_unpack('<8xH6x',pixels[-65536:]):
        colors.extend([(c>>11)*255//31, ((c>>5)&63)*255//63, (c&31)*255//31])
    def chunk(tag, data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    rows = b''.join(b'\0'+colors[k:k+192] for k in range(0,len(colors),192))
    (out/'atlas.png').write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',64,64,8,2,0,0,0))
                                  +chunk(b'IDAT',zlib.compress(rows))+chunk(b'IEND',b''))
    return total


def unpack(source):
    packed,spec,logic=payload(Path(source))
    codec = zlib.decompressobj()
    raw = codec.decompress(packed,112*1024**2)
    require(codec.eof and not codec.unused_data and not codec.unconsumed_tail)
    pos = raw.find(b'\n',0,4096)
    require(pos>0)
    meta = json.loads(raw[:pos])
    name = meta['id']
    require(meta['schema'] in ('FrostCity/1','FrostCity/2','FrostCity/3') and
            re.fullmatch('[a-z][a-z0-9_]{0,62}',name) and spec.get('id',name)==name)
    if meta['schema']=='FrostCity/3':
        require(name=='paso_del_acorazado' and set(meta)=={'schema','id','labels','files'} and
                (not spec or (spec.get('cityProfile')=='Frost162/1.0.0+MacCity/dev1' and
                 spec.get('framework')=='>=0.6' and spec.get('type')=='bundle' and
                 spec.get('gameVersion')=='1.6.1' and spec.get('dependencies')==[])),
                'FrostCity/3 requiere el perfil local de desarrollo de Paso del Acorazado.')
    else:require('cityProfile' not in spec)
    title = meta['labels'][0]
    require(isinstance(title,str) and title.isprintable() and 0<len(title)<=96)
    pos += 1
    parts = {}
    for key,n in meta['files']:
        require(isinstance(key,str) and key not in parts and type(n) is int and 0<=n<=len(raw)-pos)
        parts[key] = raw[pos:pos+n]
        pos += n
    require(pos==len(raw))
    if meta['schema']=='FrostCity/3':
        require(set(parts)=={'binaryscene','gi','reslist','opt','binarytemplate','hm.texture','hm_low.texture',
                'albedo.texarray','pbr.texarray','density.texture','softness.texture','materiallayer.texture',
                'materiallayer_low.texture','materialblend.texture','materialblend_low.texture','complementarypbr.texture',
                'complementarypbr_low.texture','cover.texture'} and all(bool(v)==(k!='opt') for k,v in parts.items()))
    meta['logic']=logic
    meta['author']=spec.get('author','')
    meta['version']=spec.get('version','1.0.0')
    return meta,parts


def altitude(data,p):
    # Muestreo bilineal al centro del texel, igual que MetalGround.height.
    x,z=[min(4094.999,max(0,q*4096/768+2047.5)) for q in p]
    i,j=int(x),int(z)
    def row(j):
        a,b=struct.unpack_from('<ee',data,2*(4096*j+i))
        return a+(b-a)*(x-i)
    return 100*(row(j)*(1-(z-j))+row(j+1)*(z-j))


def local_motion(path=None):
    import os
    from motion import PROFILE,fingerprint
    profile=path or Path(os.environ['FROSTEDITOR_RESOURCES'])/'Invernia.zip'
    with zipfile.ZipFile(profile) as archive:
        require(len(archive.infolist())==36 and sum(i.file_size for i in archive.infolist())==10476861)
        parts={k:archive.read(k) for k in archive.namelist()}
    require(fingerprint(parts)==PROFILE,'Invernia no coincide con la caché. Vuelve a preparar los recursos.')
    return parts

def convert(source,dest):
    out=Path(dest)
    meta,parts=unpack(source)
    name,title=meta['id'],meta['labels'][0]
    for key, label, size, fmt, stride in [('hm','height',4096,111,2),('materiallayer','layers',2048,21,4),
                                         ('materialblend','blend',2048,0x35545844,1)]:
        data = parts[key+'.texture']
        require(data[:24]==struct.pack('<4I2HI',size,size,fmt,1,size,size,size*size*stride)
                and len(data)==144+size*size*stride)
        (out/(label+'.bin')).write_bytes(data[144:])
    db = scenes.frost.db_open()
    catalog = scenes.templates(db)
    db.close()
    catalog[parts['binarytemplate'][:16].hex()] = dict(kind=22,label='terrain')
    animated = meta['schema'] in ('FrostCity/2','FrostCity/3')
    if meta['schema']=='FrostCity/3':
        require(name=='paso_del_acorazado' and not any(k.startswith(('iv04_','FF_Invernia04_')) for k in parts))
        parts.update(local_motion())
    if animated:
        catalog[parts['iv04_elevacion'][:16].hex()] = dict(kind=7,label='ship')
    model = scenes.decode(parts['binaryscene'],scenes.entities.Codec(scenes.profile.schema()),catalog)
    kinds = {'RES_Pickable_Coal_004':'Carbón','RES_Pickable_Steel':'Acero','RES_Pickable_Wood':'Madera',
             'RES_Coal_4_single_refreshed_v01':'Veta de carbón','RES_Steel_single_refreshed_v01':'Mineral de hierro',
             'RES_Underground_Wood_refreshed':'Madera subterránea','RES_Wood_03':'Árboles',
             'RES_Wood_11':'Árboles','RES_Wood_12':'Árboles'}
    rings, sites, anchors = {}, {}, {}
    ship = None
    meshes=[]
    streets=[]
    heights=memoryview(parts['hm.texture'])[144:]
    terrain = False
    for item in model['items'].values():
        label = catalog[item['template']]['label']
        mat = item['body']['Local location matrix']
        x,y,z,_ = mat[1][1]
        point = [x,z]
        tag = re.fullmatch(r'Limit_(\d+)_(\d+)',item['name'])
        resource=re.fullmatch(r'FE_Resource_([a-f0-9]{8})_\d+',item['name'])
        group=re.fullmatch(r'FE_Model_(\d+)_([a-f0-9]{8})_([a-f0-9]{40})',item['name'])
        if group:
            px,pz,angle,scale,offset=struct.unpack('<5f',bytes.fromhex(group[3]))
            meshes.append(dict(asset=group[2],pos=[px,pz],rotation=angle,scale=scale,elevation=offset))
        elif resource or item['name'].startswith('FE_Mesh_'):
            meshes.append(dict(asset=resource[1] if resource else catalog[item['template']]['id'],pos=point,elevation=y-altitude(heights,point),
                               rotation=math.degrees(math.atan2(mat[0][0][2],mat[0][0][0])),scale=mat[0][1][1]))
        elif tag:
            rings.setdefault(int(tag[1]),{})[int(tag[2])] = point
        elif label in kinds:
            sites.setdefault(kinds[label],[]).append(point)
        elif label in ('Generator','Stockpiles','PrimarySurvivorsSpawnFlag'):
            anchors[{'Generator':'Generador','Stockpiles':'Almacén','PrimarySurvivorsSpawnFlag':'Llegada'}[label]]=point
        elif label=='terrain':
            terrain = point==[0,0] and [mat[0][0][0],mat[0][1][1],mat[1][0][2]]==[12,20,12]
        elif label in ('ship','EFF_dreadnought_01'):
            ship = point+[math.degrees(math.atan2(mat[0][0][2],mat[0][0][0])),y-altitude(heights,point),
                        mat[0][1][1]/(1 if animated else 6.8)]
        if label=='Generator':
            net,=[c for c in item['body']['Components'] if c['$type']=='FrostpunkRadialStreetNetComponent']
            for seg in net['SerializationHelper']:
                def vertex(side):
                    i=seg[side+'NodeRing']
                    return i,net['Rings'][i]['Nodes'][seg[side+'NodeIndex']]['NetPosition']['Angle']%360
                r,a=vertex('First')
                t,b=vertex('Second')
                if r==t==0 or (a==180 and t<=2 and r<t) or (r==t==2 and 135<=a<b<=180):continue
                streets.append(dict(inner=r,outer=t,start=a,span=(b-a)%360 if t==r else 0))
    # En la red serializada los tramos radiales se guardan por anillo.
    lines=[]
    for segment in streets:
        if (lines and not segment['span'] and not lines[-1]['span'] and
                segment['start']==lines[-1]['start'] and segment['inner']==lines[-1]['outer']):
            lines[-1]['outer']=segment['outer']
        else:lines.append(segment)
    require(terrain and anchors.get('Generador')==[0,0] and rings,
            'El perfil del terreno o sus límites no son compatibles.')
    zones = [[rings[i][j] for j in range(len(rings[i]))] for i in range(len(rings))]
    doc = dict(id=name,title=title,author=meta['author'],version=meta['version'],description=meta['labels'][1],info=meta['labels'][2],
               meshes=meshes,streets=lines,sites=sites,rings=zones,anchors=anchors,ship=ship,
               triangles=march(parts,out) if animated else 0)
    if meta['logic'] is not None:
        with (out/'behavior.json').open('xb') as f:f.write(meta['logic'])
    (out/'map.json').write_text(json.dumps(doc,ensure_ascii=False,allow_nan=False))


def build_motion(source,dest):
    """Perfil local de Invernia. Solo se empaquetan las piezas, las pistas y los dos atlas."""
    import graphics
    require(hashlib.sha256(source.read_bytes()).hexdigest()=='712b56b797b0f39a23d717f69b94b0c22d38226af99e56ee06d4dfbbebf1b5bf')
    _,parts=unpack(source)
    raw=parts['iv04_elevacion']
    codec=scenes.entities.Codec(scenes.profile.schema())
    fx=graphics.decode_template(raw,dict(key=raw[:16].hex(),id='iv04_elevacion',kind=7),codec)
    for element in fx['Element definitions']['Element definitions']:
        for channel in ('Position','Rotation'):
            curve=element[channel]
            if curve['Keys']:
                curve['KeyTimes']=[0]+[15360+round(j*1024/24) for j in range(240)]+[25558]
                curve['Loops'][0].update(Start=25557,End=25558)
                curve['Keys'].append(curve['Keys'][-1])
                curve['KeyFlags'].append(0)
    effect=raw[:24]+codec.encode(fx['$type'],fx)
    require(hashlib.sha256(effect).hexdigest()=='23f920c96e732b98aa355c1f17fce17f2fb4dc9298ef104e7678cec0459552f7',
            'La animación no coincide con Invernia 0.2.3.')
    parts['iv04_elevacion']=effect
    with zipfile.ZipFile(dest,'x') as out:
        for key,data in parts.items():
            if key.startswith(('iv04_','FF_Invernia04_')):
                out.writestr(zipfile.ZipInfo(key,(2026,12,21,0,0,0)),data,zipfile.ZIP_DEFLATED)
