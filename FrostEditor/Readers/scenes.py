from collections import Counter, defaultdict

import sqlite3

import struct

import corpus

import entities

import frost

import scene_profile as profile

from tables import check, ident, string, u

MAGIC = 0x5ce4eb14

HEADER = struct.pack('<5I', MAGIC, 101, 0xffffffff, 1, 1)

SCENES = ('binaryscene','gi','reslist','opt')

def inventory(f1):
    f1.row_factory = sqlite3.Row
    groups = defaultdict(dict)
    for row in f1.execute("SELECT * FROM resource WHERE pack='scenes' ORDER BY resolved"):
        check(row['resolved'],row['id'])
        key,ext = row['resolved'].rsplit('.',1)
        check(ext in SCENES and ext not in groups[key],row['id'])
        groups[key][ext] = dict(row)
    check(all(set(g)==set(SCENES) for g in groups.values()),'grupo incompleto')
    return groups

def templates(f1):
    return {g:dict(label=n,kind=k,id=i) for g,n,k,i in
            f1.execute('select key,name,kind,id from template')}

def hierarchy(items,root):
    check(root!=corpus.ZERO and root not in items,'raíz de escena')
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
    q = entities.Decoder(raw)
    q.codec = codec
    check(q.take(20)==HEADER,'perfil de cabecera de escena')
    name = q.string()
    check(name and q.take(1)==b'\0','nombre o datos adicionales')
    size = q.get('uint')
    start = q.pos
    scene = codec.parse(q.take(size),'SceneEntity')
    layers = [o for o,*_ in corpus.objects(scene) if o['$type']=='EntityLayer']
    layer_ids = {o['Id'] for o in layers}
    check(len(layers)==len(layer_ids),'ID de capa repetido')
    items = {}
    for _ in q.count(65535):
        at = q.pos
        label = q.get('cstring')
        guid,parent,template = (q.get('id') for _ in range(3))
        kind,layer = q.get('ushort'),q.get('byte')
        check(guid!=corpus.ZERO and guid not in items,'GUID de entidad')
        check(kind in profile.BODIES and template in catalog and catalog[template]['kind']==kind,
              'plantilla o tipo '+template)
        check(layer in layer_ids,'capa desconocida')
        items[guid] = dict(at=at,name=label,guid=guid,parent=parent,template=template,
                           kind=kind,layer=layer)
    depth = hierarchy(items,scene['GUID'])
    for guid,item in items.items():
        check(q.get('id')==guid,'orden o GUID del cuerpo')
        size = q.get('uint')
        item.update(start=q.pos,end=q.pos+size,depth=depth[guid])
        body = codec.parse(q.take(size),profile.BODIES[item['kind']])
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
        body = codec.encode(profile.BODIES[item['kind']],item['body'])
        out.extend(ident(item['guid'])+u(len(body))+body)
    return bytes(out)+u(0)

def read_scene(row,codec,catalog):
    raw = frost.load(row)
    model = decode(raw,codec,catalog)
    check(model['name'].casefold()+'.binaryscene'==row['resolved'],'nombre interno')
    check(encode(model,codec)==raw,'reconstrucción '+row['id'])
    return model

def cycles(links):
    """Ciclos topológicos. No establece orientación de caras ni validez geométrica."""
    for key,neighbors in links.items():
        check(len(neighbors) in (0,2) and len(set(neighbors))==len(neighbors),'grado de bandera')
        check(all(n!=key and key in links.get(n,()) for n in neighbors),'enlace no recíproco')
    seen = set()
    for key in sorted(links):
        if not links[key] or key in seen:
            continue
        order = []
        prev,current = None,key
        while current not in seen:
            seen.add(current)
            order.append(current)
            a,b = links[current]
            prev,current = current,b if a==prev else a
        check(current==key and len(order)>=3,'ciclo roto')
        yield order

def placement(model,points=False):
    items = model['items']
    children = defaultdict(list)
    for item in items.values():
        children[item['parent']].append(item)
    graphs = []
    masks = []
    for item in items.values():
        name = item['name']
        if name=='PLACEMENT_MASK':
            masks.append(item['guid'])
        if name!='PLACEMENT_BOUNDS' and not name.startswith('PLACEMENT_BLOCK_BOUNDS'):
            continue
        component, = [c for c in item['body']['Components'] if c['$type']=='GraphMeshComponent']
        graph = component['Graph entity']
        check(graph in items and items[graph]['kind']==3,'destino GraphMesh')
        flags = children[graph]
        check(flags and all(f['kind']==2 for f in flags),'hijos del grafo')
        links = {f['guid']:[n['Destination'] for n in f['body']['Connections']] for f in flags}
        loops = list(cycles(links))
        record = dict(name=name,guid=item['guid'],layer=item['layer'],template=item['template'],
                      graph=graph,component_guid=component['TemplateGUID'],
                      isolated=[g for g,v in links.items() if not v],cycles=list(map(len,loops)))
        if points:
            record['local'] = [[dict(guid=g,xyz=items[g]['body']['Local location matrix'][1][1][:3])
                                for g in loop] for loop in loops]
        graphs.append(record)
    return dict(masks=masks,graphs=graphs)
