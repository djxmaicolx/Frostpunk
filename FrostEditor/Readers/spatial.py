from sequences import strict_zip
from itertools import combinations, product

import math

import struct

import corpus

import entities

import frost

import graphics

import scenes

from tables import check

IDENTITY = [[int(i == j) for j in range(4)] for i in range(4)]

EPS = 1e-6

def rows(matrix):
    return [v for pair in matrix for v in pair]

def transform(v, matrix):
    return [math.fsum(a*b for a,b in strict_zip(v,col)) for col in strict_zip(*matrix)]

def point(xyz, matrix):
    return transform([*xyz,1],matrix)[:3]

def hierarchy(model, catalog):
    """Marco de la escena. Rechazar ramas no observadas antes de aplicar L × G."""
    root = model['scene']['GUID']
    world = {root:IDENTITY}
    prefixes = {}
    for item in sorted(model['items'].values(),key=lambda i:i['depth']):
        b = item['body']
        check(not (b['Flags'][0] & 0x1c000) and not b['Mount to bone'],'herencia especial')
        parent = world[item['parent']]
        if item['parent'] != root:
            target = catalog[item['template']]
            kind = item['kind']
            check(kind in (1,2,3,22) and target['id'],'plantilla hija sin perfil')
            magic = (entities.ROOTS if kind==2 else scenes.profile.TEMPLATES)[kind][1]
            if target['id'] not in prefixes:
                prefixes[target['id']] = frost.ARCHIVE.unpack('templates',target['id'])[:26]
            prefix = prefixes[target['id']]
            check(prefix[:26]==bytes.fromhex(item['template'])+struct.pack('<II??',kind,magic,False,False),
                  'herencia de plantilla hija')
        local = rows(b['Local location matrix'])
        check(all(math.isfinite(x) for v in local for x in v),'matriz no finita')
        world[item['guid']] = [transform(v,parent) for v in local]
    return world

def bounds(points):
    axes = list(strict_zip(*points))
    return [list(map(fn,axes)) for fn in (min,max)]

def box_transform(box,matrix):
    return bounds([point(v,matrix) for v in product(*list(zip(*box))[:3])])

def edges(poly):
    return list(zip(poly,poly[1:]+poly[:1]))

def orient(a,b,c):
    return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])

def on_edge(a,b,p):
    return (abs(orient(a,b,p)) <= EPS*math.dist(a,b)
            and all(min(x,y)-EPS<=v<=max(x,y)+EPS for x,y,v in zip(a,b,p)))

def intersects(a,b,c,d):
    return (orient(a,b,c)*orient(a,b,d)<0 and orient(c,d,a)*orient(c,d,b)<0
            or on_edge(a,b,c) or on_edge(a,b,d) or on_edge(c,d,a) or on_edge(c,d,b))

def classify(poly,p):
    inside = False
    for a,b in edges(poly):
        if on_edge(a,b,p):
            return 'edge'
        if (a[1]>p[1]) != (b[1]>p[1]) and (orient(a,b,p)>0)==(b[1]>a[1]):
            inside = not inside
    return 'inside' if inside else 'outside'

def inspect_polygon(poly):
    seg = edges(poly)
    area = sum(orient((0,0),a,b) for a,b in seg)/2
    crossings = []
    for (i,(a,b)),(j,(c,d)) in combinations(enumerate(seg),2):
        if j==i+1:
            hit = on_edge(a,b,d) or on_edge(c,d,a)
        elif i==0 and j==len(seg)-1:
            hit = on_edge(a,b,c) or on_edge(c,d,b)
        else:
            hit = intersects(a,b,c,d)
        if hit:
            crossings.append((i,j))
    length = min(math.dist(*edge) for edge in seg)
    return dict(xz=bounds(poly),area_signed=area,min_edge=length,contacts=crossings,
                zero_edges=[i for i,(a,b) in enumerate(seg) if a==b],
                simple=abs(area)>EPS**2 and length>EPS and not crossings)

def contours(model,world,catalog):
    items = model['items']
    layers = {o['Id']:o for o,*_ in corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
    for g in scenes.placement(model,True)['graphs']:
        graph = items[g['graph']]
        mesh = items[g['guid']]
        children = [v for v in items.values() if v['parent']==g['graph']]
        check(graph['parent']==g['guid'] and mesh['kind']==1 and mesh['depth']==1
              and rows(graph['body']['Local location matrix'])==IDENTITY,'marco del grafo')
        check(all(v['layer']==g['layer'] for v in [graph,*children]),'capas distintas')
        check(len(g['local'])==1,'número de ciclos')
        loop, = g.pop('local')
        matrix = world[g['guid']]
        def vertex(v):
            return point(v['body']['Local location matrix'][1][1][:3],matrix)
        xyz = [vertex(items[v['guid']]) for v in loop]
        poly = [(x,z) for x,y,z in xyz]
        delta = max(math.dist(p,world[v['guid']][3][:3]) for p,v in zip(xyz,loop))
        layer = layers[g['layer']]
        isolated = [dict(index=i,guid=v['guid'],xyz=vertex(v),parity=classify(poly,vertex(v)[::2]))
                    for i,v in enumerate(children) if v['guid'] in g['isolated']]
        box = bounds(xyz)
        yield dict(g,mesh_id=catalog[mesh['template']]['id'],first=children[0]['guid'],
                   enabled=layer['Enabled in game'],variation=layer['Scene variation mask'],
                   detached=isolated,vertices=poly,order=[v['guid'] for v in loop],
                   max_origin_delta=delta,y=[v[1] for v in box],
                   **inspect_polygon(poly))

def collision(db,codec,key):
    """Un CollisionBox tras AfterDeserializationCallback, sin búsqueda recursiva."""
    r, = [r for r in entities.inventory(db) if r['id']==key and r['kind'] in (5,1281)]
    body = codec.decode_template(frost.load(r),r)['body']
    # 0x1010a1fe0 añade al vector de +0x130 cada grupo de +0x118 en orden.
    elements = [(None,e) for e in body['Elements']]
    for group in body['Element groups']:
        elements.extend((group['Name'],e) for e in group['Elements'])
    matches = [(index,name,e) for index,(name,e) in enumerate(elements) if e['Name']=='CollisionBox']
    check(len(matches)==1,'se requiere un único CollisionBox tras incorporar los grupos')
    index,name,e = matches[0]
    path = e['Template name'].lower().replace('\\','/')+'.binarytemplate'
    (guid,), = db.execute('select key from template where path=? and kind=1',(path,)).fetchall()
    mesh, = [v for v in graphics.inventory(db) if v['key']==guid]
    source = graphics.decode_template(frost.load(mesh),mesh,codec)['Collision bounding box non source']
    return dict(id=key,element=e['$at'],group=name,index=index,mesh=mesh['id'],source=source,
                matrix=rows(e['Location matrix']),box=box_transform(source,rows(e['Location matrix'])))

def height(raw,i,j):
    w,h,fmt,n,u,v,size = struct.unpack_from('<4I2HI',raw)
    check((w,h,fmt,n,size)==(u,v,111,1,w*h*2) and len(raw)==144+size,'perfil de altura')
    check(0<=i<w and 0<=j<h,'texel fuera de rango')
    at = 144+2*(j*w+i)
    value, = struct.unpack_from('<e',raw,at)
    check(math.isfinite(value),'altura no finita')
    return dict(size=[w,h],ij=[i,j],offset=at,hex=raw[at:at+2].hex(),binary16=value)
