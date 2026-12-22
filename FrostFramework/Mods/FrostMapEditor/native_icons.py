"""Miniaturas de mallas para ConstructionPanel. Solo se generan al preparar la sesión local.

Se conservan las ilustraciones de BuildingsConfig para edificios. La decoración,
vegetación, recursos y ruinas no ofrecen ficha propia en el panel del juego.
El lector de FrostEditor reconstruye sus piezas, el rasterizador obtiene la
vista del modelo y FrostUI la presenta como una celda de UIPictureRecipe.
"""
from contextlib import closing
from functools import lru_cache
import json
import math
from pathlib import Path
import re
import sqlite3
import struct
import subprocess
import sys
import tempfile

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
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
        subprocess.run(['/usr/bin/clang','-O3','-Wall','-Wextra','-Werror',
                        HERE/'native_icons.c','-o',program],check=True,timeout=30)
        chunks=bytearray()
        for data in packets:
            chunks.extend(data)
        chunks.extend(bytes(4))
        return subprocess.check_output([program],input=chunks,timeout=40)


def originals(request):
    # Aislar el lector F4 de los módulos del mismo nombre en AppEntry.
    sys.path[:0]=[str(ROOT/'Development/Source/Archive'),str(ROOT/'FrostLibrary/Tools/FrostDecompiler/F4'),
                  str(HERE.parent/'FrostEditor/Readers')]
    import spatial
    import campaigns
    frost=spatial.frost
    with closing(frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        rows={r['key']:r for r in spatial.graphics.inventory(db) if r['kind']==1}
        codec=campaigns.scenes.entities.Codec(campaigns.scenes.profile.schema())
        textures={r['resolved']:r for r in db.execute("SELECT * FROM resource WHERE pack='textures-s3'")}
        check(not db.execute("SELECT 1 FROM resource WHERE pack='textures-s3' AND id=?",
                             (request['id'],)).fetchone(),'COLLISION')

        class Palette:
            @lru_cache(maxsize=128)
            def material(self,path):
                return mip(frost.ARCHIVE.read(textures[path]),'environment/tree/' in path)

            def color(self,block):
                for match in re.finditer(rb'[ -~]{3,170}\.dds',block,re.I):
                    path=match[0].decode().lower().replace('\\','/')[:-4]+'.texture'
                    if path in textures and re.search(r'(?:_(alb|col|dif|diff|color|c)(_|\.| )|[0-9]col\.|/re_wood_002\.)',path):
                        return self.material(path)
                return None

        palette=Palette()
        @lru_cache(maxsize=48)
        def mesh(guid):
            raw,box,k,stride,vs,end,size,count=campaigns.mesh_buffers(rows[guid],codec,preview=True)
            groups=campaigns.index_groups(raw,end+20,size,count,palette,True)
            default=palette.color(raw[end+20+size:]) if any(not tex for tex,_ in groups) else None
            return raw[k+28:end],stride,[(tex or default,indices) for tex,indices in groups]

        return render(packet([(m,*mesh(guid)) for guid,m in model]) for model in request['models'])


@lru_cache(maxsize=2)
def compiled(request):
    return subprocess.check_output([sys.executable,'-IB',__file__,'--render'],input=request,timeout=90)


def custom(row,bundle):
    """FrostMesh de una sola pieza ya comprobada y cocinada en el banco privado."""
    from frost_ids import murmur2
    label=row['label']
    check(re.fullmatch('ff_[0-9a-f]{24}_1',label),'MODEL_NAME')
    raw=bundle['templates'][murmur2(('graphics/'+label+'.binarytemplate').encode())]
    albedo=bundle['textures-s3'][murmur2(('resources/picable/ff_'+label[3:13]+'_alb_00.texture').encode())]
    n,stride=struct.unpack_from('<II',raw,445)
    check(raw[:16].hex()==row['template'] and stride==36 and 3<=n<=65535,'MODEL')
    end=473+n*stride
    count,zero,aux,reserved,size=struct.unpack_from('<5I',raw,end)
    check(count>0 and count*6<=size<=count*6+2 and end+20+size<len(raw),'INDICES')
    return packet([(IDENTITY,raw[473:end],stride,[(mip(albedo),raw[end+20:end+20+6*count])])])


def prepare(profile,bundle,rows):
    from frost_ids import murmur2
    import native_build
    key=murmur2((NAME[:-4].lower().replace('\\','/')+'.texture').encode())
    icons={}
    originals=[]
    models=[]
    external=[]
    for row in rows:
        asset=row['key']
        if row['category']=='Edificios' or asset in ('9f371d81','2e1c4cca'):
            icon=native_build.icon(profile,row)
            if icon:
                icons[asset]=icon
                continue
        if asset.startswith('ff_static_'):
            external.append(row)
        else:
            originals.append(row)
            models.append(row.get('parts') or profile['roles']['visuals'].get(asset) or [[row['template'],IDENTITY]])
    if models or external:
        tiles=originals+external
        check(len(tiles)<=COLUMNS*COLUMNS,'LIMIT')
        pixels=compiled(json.dumps({'id':f'{key:08x}','models':models},separators=(',',':')).encode()) if models else b''
        if external:
            pixels+=render(custom(r,bundle) for r in external)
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


if __name__=='__main__' and sys.argv[1:]==['--render']:
    sys.stdout.buffer.write(originals(json.load(sys.stdin.buffer)))
