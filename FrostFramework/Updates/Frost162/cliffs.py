"""Geometría de Al límite para las cuatro identidades de roca de macOS."""
import math
import struct
from verify_162 import arc, check, member
import scene_codec as graphics
import scene_codec as scenes
from archive_tables import parse_catalog

SCENE = 'citymaps/reconquest/reconquest.binaryscene'
ROOT = 'graphics/environment/reconquest/cliffs/'
PAIRS = {'easy_06_rock 1':(1,918,1536), 'easy_08_rock 1':(16,2205,4160),
         'easy_08_rock 2':(10,2205,4160), 'easy_09_rock 2':(1,1827,3404)}
# Cabecera de un grupo de dibujo de Mac y sus tres rangos de índices.
RANGES = (1261,1393,1405,1417)


def buffers(raw):
    count,stride,_,_,_,size=struct.unpack_from('<5IQ',raw,445)
    check(3<=count<65536 and stride==36 and size==count*stride, 'Vértices de acantilado')
    end=473+size
    faces,first,start,base,length=struct.unpack_from('<5I',raw,end)
    check(not (first or start or base) and 0<faces<65536 and length==6*faces, 'Triángulos de acantilado')
    indices=struct.unpack_from('<%dH'%(3*faces),raw,end+20)
    check(min(indices)==0 and max(indices)==count-1, 'Índices fuera del rango')
    vertices=list(struct.iter_unpack('<3f20x2e',raw[473:end]))
    check(all(math.isfinite(x) for v in vertices for x in v),'Coordenada no finita')
    box=[list(map(fn,zip(*vertices)))[:3] for fn in (min,max)]
    return count,faces,end+20+length,box


def adapt(original,ref,row,other,codec):
    label=row['name'].lower()
    _,vertices,triangles=PAIRS[label]
    v0,t0,end0,box0=buffers(original)
    v1,t1,end1,box1=buffers(ref)
    check((v1,t1)==(vertices,triangles) and t1<t0,'Perfil de geometría')
    old,new=[graphics.decode_template(data,dict(e,id=label),codec)
             for data,e in [(original,row),(ref,other)]]
    check(old['$end']==new['$end']==191 and not old['NavMesh geometry'] and not old['LOS mask']
          and not old['Expands walkable area'] and
          {key for key in old if old[key]!=new[key]}==
          {'Static bounding box','Collision bounding box','Collision bounding box non source'},
          'Propiedades físicas distintas')
    for box,header in ((box0,old),(box1,new)):
        check(box==[p[:3] for p in header['Static bounding box']],'Límites de geometría')
    check(original[191:293]==ref[191:293] and original[317:445]==ref[317:445], 'Formato de vértice')
    # Conservar material, shader de Metal, GUID y colisión originales. Ajustar solo
    # la caja de dibujo, la codificación de UV y los rangos del nuevo búfer.
    old['Static bounding box']=new['Static bounding box']
    tail=bytearray(original[end0:])
    check(len(tail)==1730 and tail[12:18].decode().lower()==label[-6:] and
          struct.unpack_from('<IHH',tail,RANGES[0])==(t0,0,v0-1), 'Grupo de material')
    for offset in RANGES:
        check(struct.unpack_from('<I',tail,offset)==(t0,), 'Rango de triángulos')
        struct.pack_into('<I',tail,offset,t1)
    struct.pack_into('<H',tail,1267,v1-1)
    result=original[:24]+codec.encode(old['$type'],old)+ref[191:end1]+tail
    check(buffers(result)==buffers(ref) and result[:16]==original[:16], 'Identidad de roca')
    return result


def models(mac,windows,codec):
    packs=[arc.read_index(root/'templates.idx') for root in (mac,windows)]
    catalogs=[{e['key']:e for e in parse_catalog(member(pack,'templateinfo.bin'))['entries']} for pack in packs]
    maps=[]
    for root,cat in zip((mac,windows),catalogs):
        raw=member(arc.read_index(root/'scenes.idx'),SCENE)
        model=scenes.decode(raw,codec,cat)
        check(scenes.encode(model,codec)==raw,'Formato de Al límite')
        maps.append(model)
    before,after=[m['items'] for m in maps]
    check(len(before)==1519 and before.keys()==after.keys(),'Identidades de escena')
    changes={k for k in before if before[k]['template']!=after[k]['template']}
    check(len(changes)==28,'Referencias a acantilados')
    for name,(expected,_,_) in PAIRS.items():
        path=ROOT+name+'.binarytemplate'
        original,ref=[member(pack,n) for pack,n in zip(packs,(path,ROOT+name[:7]+'.binarytemplate'))]
        row,other=[cat[data[:16].hex()] for cat,data in zip(catalogs,(original,ref))]
        group=[k for k in changes if before[k]['template']==row['key']]
        check(len(group)==expected and all(after[k]['template']==other['key'] for k in group),
              'Selección de malla')
        yield path,adapt(original,ref,row,other,codec)


SNOW = ROOT+'reconquest_snowcap_02.binarytemplate'
MAPS = ('environment/reconquest/snowcap01_col.texture','environment/reconquest/snowcap01_nor.texture')


def snow(mac,windows,codec,add_file):
    from content import texture
    from hashlib import sha256
    left,right=[arc.read_index(root/'templates.idx') for root in (mac,windows)]
    original,raw=member(left,SNOW),member(right,SNOW)
    check(sha256(raw).hexdigest()=='1ee31e5121dcdf7f3b4618bbfcc501b953e2b938868ff16ce0188cf18b6055e4'
          and original[:24]==raw[:24] and original.count(b'.dds')==0,'Cubierta de Al límite')
    row=dict(id=SNOW,key=raw[:16].hex(),kind=1)
    old,new=[graphics.decode_template(data,row,codec) for data in (original,raw)]
    check(not new['NavMesh geometry'] and not new['LOS mask'] and
          all(old[k]==new[k] for k in old if 'bounding box' not in k),'Propiedades de la cubierta')
    check(member(arc.read_index(mac/'scenes.idx'),SCENE).count(raw[:16])==1,'Referencia de cubierta')
    # Los dos grupos de dibujo usan un índice de relleno cada uno.
    count,stride=struct.unpack_from('<II',raw,445)
    end=473+count*stride
    check((count,stride)==(10832,36) and struct.unpack_from('<5I',raw,end)==(19650,0,0,0,117904),
          'Geometría de la cubierta')
    for start,faces,lo,hi in [(0,13959,0,7714),(41878,5691,7715,10831)]:
        indices=struct.unpack_from('<%dH'%(3*faces),raw,end+20+2*start)
        check(min(indices)==lo and max(indices)==hi,'Rango de la cubierta')
    variants=[b'ALBEDO_TEXTURE '+extra+b'INTERIOR_AFFECT_EMISSIVE MATERIAL_DETAIL_MAPPING MATERIAL_TEXTURE NORMAL_MAPPING SOFTNESS\0'
              for extra in (b'DESATURATION ',b'')]
    sibling=member(left,ROOT+'small_snowcap_01.binarytemplate')
    check(variants[0] in sibling and all(v in raw for v in variants),'Materiales de nieve')
    local,ref=[arc.read_index(root/'textures-s3.idx') for root in (mac,windows)]
    for name in MAPS:
        key=arc.murmur2(name.encode())
        data=texture(ref,key)
        check(raw.lower().count(name.replace('.texture','.dds').encode())==2 and
              key not in local[1] and struct.unpack_from('<II4sI',data)==(4096,4096,b'DXT5',13)
              and 144+sum(struct.unpack_from('<I',data,20+8*i)[0] for i in range(13))==len(data),
              'Mapa de cubierta')
        add_file('textures-s3',key,data,False)
    add_file('templates',arc.murmur2(SNOW.encode()),raw,True)
