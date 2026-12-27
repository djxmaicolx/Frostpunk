"""Malla estática de FrostEditor. Liquid 1.6.1 para Mac, perfil MeshSolid de un grupo."""
import math
import struct
import re
import integration as api
import frostsnow

require = api.require
MESH = 'Assets/Static.mesh'
ALBEDO = 'Assets/Albedo.dds'
LIMITS = {MESH: 9600000, ALBEDO: 12*1024*1024}
SOURCE = struct.Struct('<8f')
VERTEX = struct.Struct('<3f4h4hI2e')
ASSET = re.compile(r'Assets/(Static|Albedo|Material|Snow)(_[0-9a-f]{32})?\.(mesh|dds|json)')
DIRECTORY = 'graphics/'
CATALOG = 0xfdf27723
DONOR = b'Resources/Picable/RES_Metal_002_'


def models(content):
    assets = {k for k in content if k.startswith('Assets/')}
    pairs = {}
    for key in sorted(assets):
        match = ASSET.fullmatch(key)
        require(match, 'MOD_STATIC_PATH')
        suffix = match[2] or ''
        pairs['ff_static'+suffix] = ('Assets/Static'+suffix+'.mesh','Assets/Albedo'+suffix+'.dds')
        material = 'Assets/Material'+suffix+'.dds'
        if suffix and material in assets:
            pairs['ff_static'+suffix] += (material,)
        snow = 'Assets/Snow'+suffix+'.json'
        if suffix and snow in assets:
            pairs['ff_static'+suffix] += (snow,)
    require(assets=={file for pair in pairs.values() for file in pair},
            'MOD_STATIC_PAIR')
    return pairs


def read(folder, content, key):
    limit = LIMITS[MESH if key.endswith('.mesh') else ALBEDO]
    if key.endswith('.json'):
        limit = 256
    raw, record = api.read_verified(api.safe_path(folder,key), max_bytes=limit)
    require(record['sha256']==content[key], 'MESH_CHANGED '+key)
    return raw


def texture(width, height, pixels):

    rows, levels = [], []
    cursor = 0
    for _ in range(max(width,height).bit_length()):
        w, h = max(1,width >> len(rows)), max(1,height >> len(rows))
        size = ((w+3)//4)*((h+3)//4)*16
        rows.append(struct.pack('<HHI',w,h,size))
        levels.append(pixels[cursor:cursor+size])
        cursor += size
    require(cursor==len(pixels), 'MESH_MIP_SIZE')
    head = struct.pack('<II4sI',width,height,b'DXT5',len(rows))
    return head+b''.join(reversed(rows)).ljust(128,b'\0')+b''.join(reversed(levels))


def decode_dds(dds, material=False):
    require(len(dds)>=128 and dds[:8]==b'DDS |\0\0\0' and dds[84:88]==b'DXT5'
            and dds[112:116]==bytes(4), 'MESH_DDS')
    h,w,_,depth,count = struct.unpack_from('<5I',dds,12)
    require(w in (256,512,1024,2048,4096) and h in (256,512,1024,2048,4096)
            and not depth and count==max(w,h).bit_length(), 'MESH_DDS_DIMENSIONS')
    require(len(dds)<=LIMITS[ALBEDO] and struct.unpack_from('<I',dds,76)[0]==32
            and struct.unpack_from('<I',dds,80)[0]&4, 'MESH_DDS_FORMAT')
    if material:
        require(struct.unpack_from('<I',dds,20)[0]==w*h and
                struct.unpack_from('<I',dds,108)[0]&0x401008==0x401008 and
                struct.unpack_from('<I',dds,8)[0]&0xa1007==0xa1007, 'MESH_MATERIAL_HEADER')
    return texture(w,h,dds[128:])


def textures(framework, dds, prefix, material=None, *, snow=False):
    from frost_ids import murmur2
    from frost_ui import TEXTURE_INDEX
    from gameplay_resources import ENTRY

    block = struct.pack('<BB6xHHI',128,127,0xbc03,0xbc02,0)
    normal = decode_dds(material,True) if material is not None else texture(16,16,block*23)
    if snow:
        def solid(rgb,alpha):
            block = struct.pack('<BB6xHHI',alpha,alpha-1,rgb,rgb-1,0)
            return texture(16,16,block*23)
        albedo = solid(frostsnow.COLOR,255)
        normal = solid(frostsnow.NORMAL,128)
    else:
        albedo = decode_dds(dds)
    repo = api.repository(framework)
    for ext in ('.idx','.dat'):
        path = repo/('textures-s3'+ext)
        require((api.platform_io or path.is_symlink()) and path.resolve(strict=True)==
                api.resources(framework)/path.name, 'MESH_TEXTURE_BASE')
    index = (repo/'textures-s3.idx').read_bytes()
    require(api.sha(index)==TEXTURE_INDEX, 'MESH_TEXTURE_INDEX')
    occupied = {r[0] for r in ENTRY.iter_unpack(index[11:])}
    result = {}
    for suffix,data in ((b'ALB',albedo),(b'NOR',normal)):
        key = murmur2((prefix+suffix+b'_00.texture').lower())
        require(key not in occupied and key not in result, 'MESH_TEXTURE_CONFLICT')
        result[key] = data
    return result


def frame(triangle, sums):


    a,b,c = (SOURCE.unpack(v) for v in triangle)
    du,dv = b[6]-a[6], b[7]-a[7]
    su,sv = c[6]-a[6], c[7]-a[7]
    det = du*sv-dv*su
    x,y,z = (b[i]-a[i] for i in range(3))
    l,m,n = (c[i]-a[i] for i in range(3))
    face = (y*n-z*m, z*l-x*n, x*m-y*l)
    t = (x*sv-l*dv, y*sv-m*dv, z*sv-n*dv)
    length = math.hypot(*t)
    if abs(det)<=1e-12 or not length or not math.hypot(*face):
        return tuple((v,0) for v in triangle)
    scale = math.copysign(1/length,det)
    keys = []
    for src,v in zip(triangle,(a,b,c)):
        sign = 1 if det*sum(face[i]*v[3+i] for i in range(3))>=0 else -1
        key = src,sign
        total = sums.setdefault(key,[0.,0.,0.])
        for i in range(3):

            total[i] += t[i]*scale*sign
        keys.append(key)
    return tuple(keys)


def parts(raw, tangents=None, diagnostics=None):
    """Mantener orden, costuras y normales. Nunca partir un triángulo entre búferes u16."""
    require(0<len(raw)<=LIMITS[MESH] and len(raw)%96==0, 'MESH_TRIANGLES')
    triangles = struct.iter_unpack('<32s32s32s',raw)
    if tangents is not None:
        triangles = [frame(tri,tangents) for tri in triangles]
        if diagnostics is not None:
            diagnostics['degenerateUV'] = sum(tri[0][1]==0 for tri in triangles)
    vertices, indices = {}, bytearray()
    for a,b,c in triangles:
        require(len({(v if tangents is None else v[0])[:12] for v in (a,b,c)})==3, 'MESH_COLLAPSED_EDGE')
        if len(vertices)>65532 and len(vertices)+sum(v not in vertices for v in (a,b,c))>65535:
            yield vertices, indices
            vertices, indices = {}, bytearray()
        indices.extend(struct.pack('<HHH',vertices.setdefault(a,len(vertices)),
                                   vertices.setdefault(b,len(vertices)),vertices.setdefault(c,len(vertices))))
    yield vertices, indices


def geometry(vertices,tangents=None):
    data = bytearray(len(vertices)*36)
    low, high = [math.inf]*5, [-math.inf]*5
    for key,i in vertices.items():
        src,sign = (key,1) if tangents is None else key
        x,y,z,a,b,c,u,v = SOURCE.unpack(src)
        require(abs(x)<=10000 and abs(y)<=10000 and abs(z)<=10000
                and abs(u)<=10000 and abs(v)<=10000 and .999<=a*a+b*b+c*c<=1.001,
                'MESH_INVALID_VERTEX')
        for j,f in enumerate((x,y,z,u,v)):
            if f<low[j]: low[j]=f
            if f>high[j]: high[j]=f
        t,r,s = (0,0,0) if not sign or tangents is None else tangents[key]
        projection = (t*a+r*b+s*c)/(a*a+b*b+c*c)
        t,r,s = t-a*projection,r-b*projection,s-c*projection
        if math.hypot(t,r,s)<1e-10:
            t,r,s = (-b,a,0) if abs(c)<.9 else (0,-c,b)
        k = 32767/math.hypot(t,r,s)
        VERTEX.pack_into(data,i*36,x,y,z,round(a*32767),round(b*32767),round(c*32767),32767,
                         round(t*k),round(r*k),round(s*k),32767,0xffffffff,u,v)
    box = struct.pack('<8f',*low[:3],1,*high[:3],1)
    uv = struct.pack('<8f',(high[3]+low[3])/2,(high[4]+low[4])/2,0,0,
                     (high[3]-low[3])/2,(high[4]-low[4])/2,0,0)
    return data,box,uv


def template(base,guid,vertices,indices,prefix,tangents=None):


    count = len(vertices)
    triangles = len(indices)//6
    data,box,uv = geometry(vertices,tangents)
    head = bytearray(base[:473])
    require(head[56:88]==head[114:146]==head[146:178] and
            struct.unpack_from('<II',head,445)==(34609,36), 'MESH_VERTEX_PROFILE')
    head[:16] = bytes.fromhex(guid)
    head[56:88] = head[114:146] = head[146:178] = box
    head[293:325] = uv
    struct.pack_into('<I',head,445,count)
    struct.pack_into('<Q',head,465,len(data))
    end = 473+36*34609
    require(struct.unpack_from('<5I',base,end)==(32277,0,0,0,193664), 'MESH_INDEX_PROFILE')
    tail = bytearray(base[end+20+193664:])
    require(tail.count(DONOR)==2 and len(prefix)==len(DONOR), 'MESH_MATERIAL')
    tail = tail.replace(DONOR,prefix)
    at = tail.index(b'NORMAL_MAPPING\0')+len(b'NORMAL_MAPPING\0')
    require(struct.unpack_from('<IIHH',tail,at+17)==(0,32277,0,34608)
            and tail[at+149:at+185]==struct.pack('<III',0,32277,0)*3, 'MESH_GROUP')
    struct.pack_into('<IIHH',tail,at+17,0,triangles,0,count-1)
    tail[at+149:at+185] = struct.pack('<III',0,triangles,0)*3
    indices.extend(bytes(-len(indices)%4))
    return b''.join((head,data,struct.pack('<5I',triangles,0,0,0,len(indices)),indices,tail))


def _detect_extended_catalog(table):
    """Detectar automáticamente si templates/0xfdf27723 tiene cabecera ampliada 6304/6305 + 21873 (Frost162/1.6.2)."""
    if len(table) < 8:
        return False
    magic, count = struct.unpack_from('<II', table)
    if magic != 0xc0deeeef or count < 6304:
        return False
    pos = 8
    for _ in range(count):
        pos = table.index(0, pos) + 21
    ext_at = pos + 21873
    if ext_at + 4 <= len(table) and table[ext_at - 9:ext_at] == b'Graphics\0':
        g_count = struct.unpack_from('<I', table, ext_at)[0]
        return (count - g_count) in (6304, 6305)
    return False


def catalog(table, additions, kinds=None, *, windows=None):
    if windows is None:
        windows = bool(api.platform_io) or _detect_extended_catalog(table)
    """Catálogo verificado por el adaptador de plataforma. SimpleGUID::Cmp compara del byte 15 al 0."""

    magic,count=struct.unpack_from('<II',table)
    offset=21873 if windows else 21857
    min_base=6304 if windows else 6292
    require(magic==0xc0deeeef and min_base<=count<=65535,'MESH_CATALOG_PROFILE')
    records={}
    pos=8
    for _ in range(count):
        end=table.index(0,pos)+1
        guid=table[end:end+16]
        records[guid]=table[pos:end+20]
        pos=end+20
    tree,graphics=pos,pos+offset
    previous,=struct.unpack_from('<I',table,graphics)
    base=count-previous
    valid_bases=(6304,6305) if windows else (6292,)
    require(base in valid_bases,'MESH_CATALOG_DIRECTORY')
    valid_trees=(268129,268153) if windows else (267675,)
    require((count>base or tree in valid_trees) and table[graphics-9:graphics]==b'Graphics\0' and
            len(records)==count and list(records)==sorted(records,key=lambda g:g[::-1]),'MESH_CATALOG_ORDER')
    start=graphics+4
    stop=start+16*previous
    existing=[table[i:i+16] for i in range(start,stop,16)]
    require(len(set(existing))==previous and set(existing)<=records.keys(),'MESH_CATALOG_BINDING')
    names={records[g][:-21].decode('ascii') for g in existing}
    for guid,name in additions:
        key = bytes.fromhex(guid)
        require(key not in records and name not in names and len(key)==16,'MESH_CATALOG_CONFLICT')
        names.add(name)
        records[key] = name.encode('ascii')+b'\0'+key+struct.pack('<I',(kinds or {}).get(guid,1))
    directory = b''.join(sorted(existing+[bytes.fromhex(g) for g,_ in additions],key=lambda g:records[g][:-21]))
    return b''.join((table[:4],struct.pack('<I',len(records)),
                     b''.join(records[k] for k in sorted(records,key=lambda g:g[::-1])),
                     table[tree:graphics],struct.pack('<I',previous+len(additions)),directory,table[stop:]))


def _check_supplement_budget(family, items, composer=None):
    """Validar que la suma comprimida en *_001.dat cabe en el presupuesto global de la familia."""
    import zlib
    from gameplay_resources import slot_limit
    limit = slot_limit(family + '_001.dat')
    level = 6 if limit > 8 * 1024 * 1024 else 9
    combined = {}
    if composer is not None:
        combined.update(composer.payload.get(family, {}))
    combined.update(items)
    total = 0
    for body in combined.values():
        codec = zlib.compressobj(level, zlib.DEFLATED, 31)
        total += len(codec.compress(body) + codec.flush())
        require(total <= limit, 'MESH_SLOT_LIMIT ' + family)
    return total


def compile_static(framework,packages,load,profile,result,*,composer=None,owners=None):
    """Registrar una vez por modelo y reutilizar las piezas de todas sus instancias."""
    from frostmaps import steel_templates
    from frost_ids import murmur2
    from gameplay_resources import ENTRY
    base = steel_templates(load)[0x5dd5174d]
    index = (api.repository(framework)/'templates.idx').read_bytes()
    require(api.sha(index)==profile['indices']['templates'],'MESH_TEMPLATE_INDEX')
    occupied = {r[0] for r in ENTRY.iter_unpack(index[11:])}
    meshes,images = {},{}
    additions,registered = [],{}
    for digest,(folder,content,pairs) in packages.items():
        mod_owner = (owners or {}).get(digest) or folder.name
        assets,report = {},{}
        owner_additions = []
        for asset,files in pairs.items():
            if composer is not None:
                composer.claim('world:mesh',f'{folder.name.lower()}/{asset}',mod_owner)
            mesh,albedo = files[:2]
            material = next((read(folder,content,k) for k in files[2:] if k.endswith('.dds')),None)
            recipe = next((read(folder,content,k) for k in files[2:] if k.endswith('.json')),None)
            raw = read(folder,content,mesh)
            identity = ('FrostMesh/1/'+folder.name.lower()+'/'+asset).encode()

            def register(data, token, snow=False):
                prefix = b'Resources/Picable/FF_'+token[:10].encode()+b'_'
                maps = textures(framework,None if snow else read(folder,content,albedo),prefix,
                                None if snow else material,snow=snow)
                require(images.keys().isdisjoint(maps),'MESH_TEXTURE_CONFLICT')
                if composer is not None:
                    for tex_key,tex_data in maps.items():
                        composer.claim('vfs:new_member',f'textures-s3/{tex_key:08x}',mod_owner)
                        composer.put_member('textures-s3',tex_key,tex_data,allow_replace=False,
                                            owner=mod_owner,mode='FULL_REPLACE',is_new=True)
                images.update(maps)
                tangents = {} if material is not None and not snow else None
                diagnostics = {}
                refs,counts,hashes = [],[],{}
                for i,(vertices,indices) in enumerate(parts(data,tangents,diagnostics),1):
                    name = 'ff_'+token[:24]+'_'+str(i)
                    guid = api.sha(name.encode())[:32]
                    key = murmur2((DIRECTORY+name+'.binarytemplate').encode())
                    require(key not in occupied and key not in meshes and guid not in profile['dependencies'],
                            'MESH_TEMPLATE_CONFLICT')
                    body = template(base,guid,vertices,indices,prefix,tangents)
                    if composer is not None:
                        composer.claim('vfs:new_member',f'templates/{key:08x}',mod_owner)
                        composer.put_member('templates',key,body,allow_replace=False,
                                            owner=mod_owner,mode='FULL_REPLACE',is_new=True)
                    meshes[key] = body
                    hashes[f'{key:08x}'] = api.sha(body)
                    refs.append((guid,name))
                    counts.append([len(vertices),len(indices)//6])
                additions.extend(refs)
                owner_additions.extend(refs)
                return dict(diagnostics,source=api.sha(data),parts=counts,triangles=len(data)//96,
                            references=refs,templates=hashes,
                            textures={f'{k:08x}':api.sha(v) for k,v in maps.items()})

            model = register(raw,api.sha(identity))
            assets[asset] = list(model['references'])
            if recipe is not None:
                snow_raw, snow_opts = frostsnow.compose(
                    raw, recipe, composer=composer, owner=mod_owner, asset=asset
                )
                cap = register(snow_raw,api.sha(identity+b'/Snow/1'),True)
                cap['settings'] = snow_opts
                model['snow'] = cap
                assets[asset].extend(cap['references'])
            report[asset] = model
        if composer is not None and owner_additions:
            composer.merge_template_catalog(owner_additions,None,mod_owner,lambda *_: load('fdf27723'),
                                            windows=bool(api.platform_io))
        registered[digest] = assets,report
    _check_supplement_budget('templates',meshes,composer=composer)
    _check_supplement_budget('textures-s3',images,composer=composer)
    if composer is not None:
        meshes[CATALOG] = composer.get_member('templates',CATALOG,lambda *_: load('fdf27723'))
    else:
        meshes[CATALOG] = catalog(load('fdf27723'),additions)
    result.update({'templates':meshes,'textures-s3':images})
    return registered
