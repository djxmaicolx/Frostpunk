"""Miniaturas de mallas para ConstructionPanel. Solo se generan al preparar la sesión local.

Se conservan las ilustraciones de BuildingsConfig para edificios. La decoración,
vegetación, recursos y ruinas no ofrecen ficha propia en el panel del juego.
El lector de FrostEditor reconstruye sus piezas, el rasterizador obtiene la
vista del modelo y FrostUI la presenta como una celda de UIPictureRecipe.
"""
from functools import lru_cache
import math
from pathlib import Path
import struct
import subprocess
import tempfile

HERE=Path(__file__).resolve().parent
NAME=r'UI\Tiles\FFME_Meshes.dds'
TILE=128
COLUMNS=16
SIDE=TILE*COLUMNS
IDENTITY=(1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)


def check(ok,reason):
    if not ok:
        raise ValueError('EDITOR_THUMBNAIL_'+reason)


def mip(raw,alpha=False):
    """Nivel BC3 de trabajo. Los niveles Liquid están ordenados de menor a mayor."""
    w,h,fmt,count=struct.unpack_from('<II4sI',raw)
    check(fmt==b'DXT5' and 1<=count<=16,'FORMAT')
    pos=144
    found=None
    for i in range(count):
        x,y,n=struct.unpack_from('<HHI',raw,16+8*i)
        check(x*y>0 and n==((x+3)//4)*((y+3)//4)*16,'MIP')
        if 4<=min(x,y) and max(x,y)<=(2048 if found is None else 256) and not(x%4 or y%4):
            found=(x,y,int(alpha),raw[pos:pos+n])
        pos+=n
    check((x,y)==(w,h) and pos==len(raw) and found,'MIP_RANGE')
    return found


def packet(parts):
    """Ajustar la cámara sobre el conjunto, conservando las matrices de instancia."""
    angle,pitch=math.radians(33),math.radians(29)
    cv,sv=math.cos(angle),math.sin(angle)
    cp,sp=math.cos(pitch),math.sin(pitch)
    x0=y0=math.inf
    x1=y1=-math.inf
    for matrix,vs,stride,groups in parts:
        check(3<=len(vs)//stride<=65535 and 0<len(groups)<=512,'MESH')
        for x,y,z in struct.iter_unpack(f'<3f{stride-12}x',vs):
            u,v,d=(x*matrix[k]+y*matrix[k+4]+z*matrix[k+8]+matrix[k+12] for k in range(3))
            a,b=u*cv-d*sv,(u*sv+d*cv)*sp-v*cp
            x0,x1=min(x0,a),max(x1,a)
            y0,y1=min(y0,b),max(y1,b)
    span=max(x1-x0,y1-y0)
    check(math.isfinite(span) and span>0,'BOUNDS')
    fit=struct.pack('<3f',(x0+x1)/2,(y0+y1)/2,232/span)
    out=bytearray(struct.pack('<I4f',len(parts),cv,sv,sp,cp))
    for matrix,vs,stride,groups in parts:
        out.extend(struct.pack('<16fIII',*matrix,len(vs)//stride,stride,len(groups)))
        out.extend(vs)
        out.extend(fit)
        for texture,faces in groups:
            w,h,alpha,data=texture or (0,0,0,b'')
            check(len(faces)%6==0 and len(data)==w*h,'GROUP')
            out.extend(struct.pack('<4I',w,h,alpha,len(faces)//6))
            out.extend(data)
            out.extend(faces)
    return out


def render(packets):
    with tempfile.TemporaryDirectory(prefix='FFME-Icons-') as name:
        program=Path(name)/'MeshIcons'
        source=HERE/'native_icons.c'
        check(source.is_file() and source.resolve(strict=True)==source, 'SOURCE')
        subprocess.run(['/usr/bin/clang','-O3','-Wall','-Wextra','-Werror',
                        source,'-o',program],check=True,timeout=30)
        chunks=bytearray()
        for data in packets:
            chunks.extend(data)
        chunks.extend(bytes(4))
        return subprocess.check_output([program],input=chunks,timeout=40)


def render_models(framework, profile, recipe, models):
    import story
    indices = story._members(framework,profile)

    @lru_cache(maxsize=128)
    def material(key):
        if key is None:
            return None
        digest, alpha = recipe['textures'][key]
        raw = story._read(framework,indices,'textures-s3',(key,digest))
        return mip(raw,alpha)

    @lru_cache(maxsize=48)
    def mesh(guid):
        source, offset, groups = recipe['meshes'][guid]
        raw = story._read(framework,indices,'templates',source)
        n,stride = struct.unpack_from('<II',raw,offset)
        check(3 <= n <= 65535 and stride in (36,44,52) and
              struct.unpack_from('<Q',raw,offset+20)[0] == n*stride,'VERTICES')
        start = offset+28
        end = start+n*stride
        size = struct.unpack_from('<I',raw,end+16)[0]
        start_face = end+20
        check(start_face+size <= len(raw),'FACES')
        items=[]
        for key,at,length in groups:
            check(at >= 0 and length > 0 and at+length <= size and length%6 == 0,'FACE_RANGE')
            items.append((material(key),raw[start_face+at:start_face+at+length]))
        return raw[start:end],stride,items

    return render(packet([(m,*mesh(guid)) for guid,m in model]) for model in models)


def prepare(framework, profile, bundle, rows, index):
    from frost_ids import murmur2
    import native_build
    key=murmur2((NAME[:-4].lower().replace('\\','/')+'.texture').encode())
    icons={}
    originals=[]
    models=[]
    for row in rows:
        asset=row['key']
        if row['category']=='Edificios' or asset in ('9f371d81','2e1c4cca'):
            icon=native_build.icon(profile,row)
            if icon:
                icons[asset]=icon
                continue
        check(not asset.startswith('ff_static_'),'EXTERNAL_CATALOG')
        originals.append(row)
        models.append(row.get('parts') or profile['roles']['visuals'].get(asset) or [[row['template'],IDENTITY]])
    if models:
        tiles=originals
        check(len(tiles)<=COLUMNS*COLUMNS,'LIMIT')
        pixels = render_models(framework,profile,index,models)
        check(len(pixels)==4*len(tiles)*TILE*TILE,'SIZE')
        side=4*SIDE*SIDE
        data=bytearray(struct.pack('<4I2HI',SIDE,SIDE,21,1,SIDE,SIDE,side)+bytes(120)+bytes(side))
        for index,row in enumerate(tiles):
            y,x=divmod(index,COLUMNS)
            icons[row['key']]=(NAME,COLUMNS,COLUMNS,x,y)
            pos=index*4*TILE*TILE
            check(any(pixels[pos+3:pos+4*TILE*TILE:4]),'EMPTY_'+row['key'])
            for line in range(TILE):
                at=144+4*((y*TILE+line)*SIDE+x*TILE)
                data[at:at+4*TILE]=pixels[pos:pos+4*TILE]
                pos+=4*TILE
        images=bundle.setdefault('textures-s3',{})
        check(key not in images,'CONFLICT')
        images[key]=bytes(data)
    check(len(icons)==len(rows),'CATALOG')
    return icons
