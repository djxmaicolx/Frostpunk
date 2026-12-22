"""Typed Steam scene and template readers used by Frost162."""
import hashlib
import json
from pathlib import Path
import struct

import atlas
from tables import check, ident, string, u

ZERO = '0' * 32


BODIES = {
    0:'Entity', 1:'MeshEntity', 2:'FlagEntity', 3:'GraphEntity', 5:'CompoundEntity',
    6:'ParticleEntity', 7:'SFXEntity', 8:'LightEntity', 9:'SceneParametersEntity',
    10:'UIRecipeEntity', 19:'PhysicalPointLightEntity', 22:'TerrainEntity',
    25:'WaterEntity', 1281:'FrostpunkEntity'
}


TEMPLATES = {
    1:('MeshTemplate',0xad0394b5), 3:('GraphTemplate',0x525419a1),
    6:('ParticleTemplate',0x6a344498), 7:('SFXTemplate',0x8d9f8175),
    8:('LightTemplate',0xf1deabe4), 9:('SceneParametersTemplate',0x53d79724),
    19:('PhysicalPointLightTemplate',0x23ea239f), 22:('TerrainTemplate',0x30e30216),
    23:('DayLightParametersTemplate',0x27d32e39), 25:('WaterTemplate',0x709d9841)
}

class Decoder(atlas.Decoder):
    def get(self, kind, depth=0):
        if kind == 'cstring':
            end = self.data.index(0, self.pos, self.pos+4097)
            return self.take(end+1-self.pos)[:-1].decode()
        return super().get(kind, depth)


class Codec(atlas.Codec):
    def encode(self, kind, value, depth=0):
        if kind == 'cstring':
            check('\0' not in value and len(value.encode()) <= 4096, 'cadena C')
            return value.encode()+b'\0'
        return super().encode(kind, value, depth)

    def decode_template(self, data, row):
        q = Decoder(data)
        q.codec = self
        guid = q.get('id')
        kind, magic = q.get('uint'), q.get('uint')
        check(guid == row['key'] and guid != ZERO, 'GUID de plantilla')
        check(kind == row['kind'] and kind in ROOTS, 'tipo de plantilla')
        root, expected = ROOTS[kind]
        check(magic == expected, 'firma de serialización')
        self.legacy = False
        self.trace.clear()
        self.guids.clear()
        self.links.clear()
        body = q.get(root)
        q.end()
        check(all(body['Components']), 'componente nulo fuera del perfil')
        return dict(guid=guid, kind=kind, magic=magic, body=body)

    def serialize(self, model):
        kind = model['kind']
        check(kind in ROOTS and ROOTS[kind][1] == model['magic'], 'cabecera')
        check(model['guid'] != ZERO and all(model['body']['Components']), 'identidad o componente')
        return (ident(model['guid']) + u(kind) + u(model['magic'])
                + self.encode(ROOTS[kind][0], model['body']))

ROOTS = {0: ('EntityTemplate', 0xd49c007a), 2: ('FlagTemplate', 0x8e6b7409),
         5: ('CompoundTemplate', 0x91f48ade), 1281: ('FrostpunkEntityTemplate', 0x91f48ade)}

def objects(obj, parent=None, field=None, slot=None):
    if isinstance(obj,dict) and '$type' in obj:
        yield obj,parent,field,slot
        for key,x in obj.items():
            yield from objects(x,obj,key)
    elif isinstance(obj,list):
        for i,x in enumerate(obj):
            yield from objects(x,parent,field,i)

def decode_template(raw,row,codec):
    """Lectura dirigida, también para consultas espaciales sin reserialización."""
    kind = row['kind']
    root,magic = TEMPLATES[kind]
    header = ident(row['key'])+u(kind)+u(magic)
    check(raw.startswith(header),'identidad '+row['id'])
    codec.trace.clear()
    codec.guids.clear()
    codec.links.clear()
    q = Decoder(raw)
    q.codec = codec
    q.take(len(header))
    body = q.get(root)
    if kind!=1:
        q.end()
    return body

MAGIC = 0x5ce4eb14


HEADER = struct.pack('<5I', MAGIC, 101, 0xffffffff, 1, 1)


def hierarchy(items,root):
    check(root!=ZERO and root not in items,'raíz de escena')
    depth = {root:0}
    for key in items:
        path = []
        while key not in depth:
            check(key in items and key not in path,'padre ausente o ciclo '+key)
            path.append(key)
            key = items[key]['parent']
        for child in reversed(path):
            depth[child] = depth[key]+1
            key = child
    return depth


def decode(raw,codec,catalog):
    q = Decoder(raw)
    q.codec = codec
    check(q.take(20)==HEADER,'perfil de cabecera de escena')
    name = q.string()
    check(name and q.take(1)==b'\0','nombre o datos adicionales')
    size = q.get('uint')
    start = q.pos
    scene = codec.parse(q.take(size),'SceneEntity')
    layers = [o for o,*_ in objects(scene) if o['$type']=='EntityLayer']
    layer_ids = {o['Id'] for o in layers}
    check(len(layers)==len(layer_ids),'ID de capa repetido')
    items = {}
    for _ in q.count(65535):
        at = q.pos
        label = q.get('cstring')
        guid,parent,template = (q.get('id') for _ in range(3))
        kind,layer = q.get('ushort'),q.get('byte')
        check(guid!=ZERO and guid not in items,'GUID de entidad')
        check(kind in BODIES and template in catalog and catalog[template]['kind']==kind,
              'plantilla o tipo '+template)
        check(layer in layer_ids,'capa desconocida')
        items[guid] = dict(at=at,name=label,guid=guid,parent=parent,template=template,
                           kind=kind,layer=layer)
    depth = hierarchy(items,scene['GUID'])
    for guid,item in items.items():
        check(q.get('id')==guid,'orden o GUID del cuerpo')
        size = q.get('uint')
        item.update(start=q.pos,end=q.pos+size,depth=depth[guid])
        body = codec.parse(q.take(size),BODIES[item['kind']])
        check(body['Scene']==scene['GUID'],'escena del cuerpo')
        item['body'] = body
    check(q.get('uint')==0,'EntitySets fuera del perfil')
    q.end()
    return dict(name=name,scene_start=start,scene=scene,items=items)


def encode(model,codec):
    scene = codec.encode('SceneEntity',model['scene'])
    out = bytearray(HEADER+string(model['name'])+b'\0'+u(len(scene))+scene)
    out.extend(u(len(model['items'])))
    for item in model['items'].values():
        out.extend(codec.encode('cstring',item['name']))
        for key in ('guid','parent','template'):
            out.extend(ident(item[key]))
        out.extend(struct.pack('<HB',item['kind'],item['layer']))
    for item in model['items'].values():
        body = codec.encode(BODIES[item['kind']],item['body'])
        out.extend(ident(item['guid'])+u(len(body))+body)
    return bytes(out)+u(0)


def schema():
    data = Path(__file__).with_name("Steam161Schema.json").read_bytes()
    check(hashlib.sha256(data).hexdigest() == "e60f0d171ec897e15f0c47bc9003f551bb8787f70f527d81c02e303c57b62a4c",
          "Frost162 schema fingerprint")
    return json.loads(data)
