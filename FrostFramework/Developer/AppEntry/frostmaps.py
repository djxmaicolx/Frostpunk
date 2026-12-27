"""FrostMaps · FrostDesign/1 y FrostMap/1 sobre miembros originales verificados."""
import math
import os
from pathlib import Path
import re
import struct
import uuid

if __name__=='__main__':
    import sys
    sys.path.insert(0,str(Path(__file__).resolve().parent))
import integration as api
import frostmesh
import frostroles

require=api.require
BUILDERS='0d8ed6c5'
MARKERS={'bridge','dock','vehicle','machine','smoke','particles','light','spawn','goal'}
LIMIT=8*1024*1024


def number(v,lo,hi):
    return type(v) in (float,int) and lo<=v<=hi


def point(p):
    require(type(p) is list and len(p)==2 and all(number(x,-10000,10000) for x in p),'MAP_INVALID_COORDINATES')
    return p


def integer(v,maximum=1000000):
    require(type(v) is int and 0<=v<=maximum,'MAP_INVALID_COUNT')
    return v


def read_projects(profile,paths):
    require(len(paths)<=len(profile['cities']),'MAP_TOO_MANY_FILES')
    projects={}
    for path in paths:
        raw,record=api.read_verified(path,max_bytes=api.DOCUMENT_BYTES)
        if isinstance(paths,dict) and paths[path] is not None:
            require(paths[path]==record['sha256'],'MAP_CHANGED '+path.name)
        doc=api.parse_json(raw)
        design=path.name.lower().endswith('.frostdesign.json')
        fields={'schema','scene','sha','moves'}|({'design'} if design else set())
        require(type(doc) is dict and set(doc)==fields and
                doc['schema']==('FrostDesign/1' if design else 'FrostMap/1'),'MAP_INVALID_FORMAT')
        scene=doc['scene']
        require(type(scene) is str and scene in profile['cities'] and
                doc['sha']==profile['members'][scene][1],'MAP_PROFILE_MISMATCH')
        require(scene not in projects,'MAP_SCENE_CONFLICT '+scene)
        moves=doc['moves']
        require(type(moves) is dict and (design or moves) and moves.keys()<=profile['points'][scene].keys(),
                'MAP_INVALID_SELECTION '+scene)
        if design:
            d=doc['design']
            require(type(d) is dict and {'anchors','objects'}<=set(d)<={'anchors','objects','zones','rules','streets'}
                    and type(d['anchors']) is dict and type(d['objects']) is list,
                    'MAP_INVALID_DESIGN')
        projects[scene]=(doc,record['sha256'])
    return projects


def move_resources(raw,points,moves):
    body=bytearray(raw)
    for guid,change in moves.items():
        require(type(change) is dict and set(change)=={'before','after'},'MAP_INVALID_MOVE')
        before,after=point(change['before']),point(change['after'])
        require(before!=after and all(struct.unpack('<f',struct.pack('<f',x))[0]==x for x in before+after),
                'MAP_INVALID_COORDINATES')
        for axis,delta in enumerate((0,8)):
            at=points[guid]+delta
            require(struct.unpack_from('<f',body,at)[0]==before[axis],'MAP_BASE_POSITION')
            struct.pack_into('<f',body,at,after[axis])
    return bytes(body)


def street_mode(city,design):


    rules=design.get('rules')
    if city['campaign'] or rules is None:
        return 'normal'
    require(type(rules) is dict and rules.get('mode') in ('Builders','Endurance','Serenity'),
            'MAP_ENDLESS_MODE')
    mode=rules['mode']
    require(rules==dict(scenario='custom',mode=mode,hour=8,minute=0,temperature=-20,
                        population={},supplies={},available=[],researched=[],buildings={})
            and all(type(rules[k]) is int for k in ('hour','minute','temperature')),
            'MAP_ENDLESS_START_UNSUPPORTED')
    return 'builders' if mode=='Builders' else 'normal'


def patch_rules(profile,city,r,load,edits):
    keys={'scenario','mode','hour','minute','temperature','population','supplies','available','researched','buildings'}
    require(type(r) is dict and set(r)==keys and type(r['buildings']) is dict,'MAP_INVALID_RULES')
    spec=city['campaign']
    require(spec and r['scenario']==spec['id'] and r['mode']=='campaign','MAP_CAMPAIGN_MISMATCH')
    scenarios=profile['scenarios']
    raw=load(scenarios)

    def replace(key,start,end,data):
        if load(key)[start:end]!=data:
            edits.setdefault(key,[]).append((start,end,data))

    t=bytes([integer(r['hour'],23),integer(r['minute'],59)])
    replace(scenarios,spec['time'],spec['time']+2,t)
    events=[e for e in spec['weather'] if e[0]<=t[0]*60+t[1]]
    require(events and type(r['temperature']) is int,'MAP_WEATHER_TIME')
    _,at,options=events[-1]
    require(str(r['temperature']) in options,'MAP_TEMPERATURE_UNAVAILABLE '+','.join(options))
    replace(scenarios,at,at+16,bytes.fromhex(options[str(r['temperature'])]))

    for field,lookup,size,offset in [('population','class',24,8),('supplies','resource',20,0)]:
        at=spec[field]
        count=struct.unpack_from('<I',raw,at)[0]
        end=at+4+size*count
        rows=[bytearray(raw[p:p+size]) for p in range(at+4,end,size)]
        present={v[offset:offset+16].hex():v for v in rows}
        values=r[field]
        require(type(values) is dict and values.keys()<=profile[lookup].keys(),'MAP_UNKNOWN_'+field.upper())
        for name,value in sorted(values.items()):
            guid=profile[lookup][name]
            if not integer(value) and guid not in present:
                continue
            if guid not in present:
                entry=bytearray(size)
                entry[offset:offset+16]=bytes.fromhex(guid)
                present[guid]=entry
                rows.append(entry)
            struct.pack_into('<i',present[guid],0 if offset else 16,value)
        replace(scenarios,at,end,struct.pack('<I',len(rows))+b''.join(rows))
    for field,key in [('researched',scenarios),('available',profile['technologies'])]:
        ids=r[field]
        require(type(ids) is list and len(ids)==len(set(ids)) and set(ids)<=set(profile['tech']),
                'MAP_INVALID_TECHNOLOGY')
        data=load(key)
        at=spec[field]
        count=struct.unpack_from('<I',data,at)[0]
        end=at+4+16*count
        initial=[data[p:p+16].hex() for p in range(at+4,end,16)]
        selected=[k for k in initial if k in ids]+sorted(set(ids)-set(initial))
        replace(key,at,end,struct.pack('<I',len(selected))+bytes.fromhex(''.join(selected)))


def apply_rules(edits,load):
    result={}
    for key,changes in edits.items():
        data=bytearray(load(key))
        limit=len(data)
        for start,end,value in sorted(changes,reverse=True):
            require(0<=start<end<=limit,'MAP_RULE_CONFLICT')
            data[start:end]=value
            limit=start
        result[int(key,16)]=bytes(data)
    return result


class Entity:
    def __init__(self,name,parent,template,kind,layer,body):
        self.name,self.parent,self.template=name,parent,template
        self.kind,self.layer,self.body=kind,layer,bytearray(body)

    def xyz(self):
        return struct.unpack_from('<3f',self.body,91)

    def position(self,x,z,y=None):
        struct.pack_into('<3f',self.body,91,x,self.xyz()[1] if y is None else y,z)

    def transform(self,x,z,y,angle,scale):
        a=math.radians(angle)
        c,s=math.cos(a)*scale,math.sin(a)*scale
        mat=struct.unpack_from('<16f',self.body,43)
        for j in range(3):
            u,v,w,_=mat[j*4:j*4+4]
            struct.pack_into('<4f',self.body,43+16*j,u*c-w*s,v*scale,u*s+w*c,0)
        struct.pack_into('<4f',self.body,91,x,y,z,1)


class Scene:
    def __init__(self,raw,city):
        self.city=city
        self.root=city['root']
        self.header=raw[:city['count']]
        self.items={}
        self.templates=set()
        pos=len(self.header)
        count=struct.unpack_from('<I',raw,pos)[0]
        pos+=4
        for _ in range(count):
            end=raw.index(0,pos)
            name=raw[pos:end]
            guid,parent,template,kind,layer=struct.unpack_from('<16s16s16sHB',raw,end+1)
            self.items[guid.hex()]=Entity(name,parent.hex(),template.hex(),kind,layer,b'')
            pos=end+52
        for guid,item in self.items.items():
            ident,size=struct.unpack_from('<16sI',raw,pos)
            require(guid==ident.hex(),'MAP_ENTITY_ORDER')
            item.body=bytearray(raw[pos+20:pos+20+size])
            pos+=20+size
        require(raw[pos:]==bytes(4) and self.encode()==raw,'MAP_SCENE_ROUNDTRIP')

    def encode(self):
        out=bytearray(self.header+struct.pack('<I',len(self.items)))
        for g,i in self.items.items():
            out+=i.name+b'\0'+bytes.fromhex(g+i.parent+i.template)+struct.pack('<HB',i.kind,i.layer)
        for g,i in self.items.items():
            out+=bytes.fromhex(g)+struct.pack('<I',len(i.body))+i.body
        require(len(out)+4<=LIMIT and len(self.items)<=65535,'MAP_SCENE_LIMIT')
        return bytes(out)+bytes(4)

    def clone(self,source,key,parent,layer,prefix=b'FrostMaps_'):
        guid=uuid.uuid5(uuid.UUID(hex=self.root),key).hex
        require(guid not in self.items and (parent==self.root or parent in self.items),'MAP_GUID_CONFLICT')
        obj=Entity(prefix+guid.encode(),parent,source.template,source.kind,layer,source.body)
        obj.body[8:24]=bytes.fromhex(self.root)
        struct.pack_into('<H',obj.body,107,int(guid[:4],16)&32767)
        self.items[guid]=obj
        return guid,obj

    def anchors(self,values,source):
        values=dict(values)
        if 'new-Llegada' in values:
            require(not any(i.name.startswith(b'PrimarySurvivorsSpawnFlag') for i in self.items.values()),
                    'MAP_SPAWN_EXISTS')
            donor=next(i for i in source(BUILDERS).items.values() if i.name==b'PrimarySurvivorsSpawnFlag')
            require(donor.kind==2 and len(donor.body)==200,'MAP_SPAWN_TEMPLATE')
            _,flag=self.clone(donor,'arrival',self.root,self.city['layer'])
            flag.name=donor.name
            flag.position(*point(values.pop('new-Llegada')),y=0)
            self.templates.add(flag.template)
        require(values.keys()<=set(self.city['anchors']),'MAP_UNKNOWN_ANCHOR')
        for guid,p in values.items():
            self.items[guid].position(*point(p))

        for guid,at in self.city['areas'].items():
            item=self.items[guid]
            center=item.body[at+16:at+32].hex()
            if guid in values or center in values:
                sector(item,at,self.items[center],self.root,False)

    def zones(self,zones,source):
        require(type(zones) is list and bool(zones) and
                all(type(r) is list and 3<=len(r) for r in zones),'MAP_ZONE_LIMIT')
        original=self.city['rings']
        bounds=original_bounds(self)
        for n,ring in enumerate(zones):
            for p in ring:
                point(p)
            check_ring(ring,bounds[n] if n<len(bounds) else [])
            if n<len(original):
                mesh,graph,ids=original[n]
                proto=self.items[ids[0]]
            else:
                ref=source(BUILDERS)
                a,b,flags=ref.city['rings'][1]
                layer=self.items[original[-1][0]].layer
                mesh,m=self.clone(ref.items[a],'block/'+str(n),self.root,layer,b'PLACEMENT_BLOCK_BOUNDS_')
                graph,_=self.clone(ref.items[b],'graph/'+str(n),mesh,layer)
                self.templates.update(ref.items[k].template for k in (a,b,flags[0]))
                m.body=m.body.replace(bytes.fromhex(b),bytes.fromhex(graph))
                struct.pack_into('<16f',m.body,43,1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)
                ids=[]
                proto=ref.items[flags[0]]
            self.ring(mesh,graph,ids,ring,proto)
        for mesh,graph,ids in original[len(zones):]:
            for guid in ids+[graph,mesh]:
                del self.items[guid]
        require(all(i.parent==self.root or i.parent in self.items for i in self.items.values()),'MAP_ORPHAN')

    def ring(self,mesh,graph,ids,ring,proto):


        graph_item=self.items[graph]
        m=struct.unpack_from('<16f',self.items[mesh].body,43)
        a,b,c,d=m[0],m[2],m[8],m[10]
        det=a*d-b*c
        require(abs(det)>1e-6,'MAP_DEGENERATE_FRAME')
        order=ids[:len(ring)]
        for guid in ids[len(ring):]:
            del self.items[guid]
        changed=len(ids)!=len(ring)
        while len(order)<len(ring):
            g,i=self.clone(proto,graph+'/'+str(len(order)),graph,graph_item.layer)
            order.append(g)
            struct.pack_into('<f',i.body,103,1)
        for guid,(x,z) in zip(order,ring):
            item=self.items[guid]
            u,y,v,w=struct.unpack_from('<4f',item.body,91)
            dx=x-(u*a+y*m[4]+v*c+w*m[12])
            dz=z-(u*b+y*m[6]+v*d+w*m[14])
            if abs(dx)+abs(dz)>1e-7:
                item.position(u+(dx*d-dz*c)/det,v+(dz*a-dx*b)/det)
                changed=True
        if not changed:
            return
        coords={g:self.items[g].xyz() for g in order}
        lo=[min(col) for col in zip(*coords.values())]
        hi=[max(col) for col in zip(*coords.values())]
        struct.pack_into('<8f',graph_item.body,196,*lo,1,*hi,1)
        for j,g in enumerate(order):
            body=self.items[g].body
            neighbors=[order[(j+1)%len(order)],order[j-1]]
            if len(ids)==len(order):
                neighbors=[body[k:k+16].hex() for k in (200,224)]
            for k,other in zip((200,224),neighbors):
                struct.pack_into('<16sIf',body,k,bytes.fromhex(other),0,math.dist(coords[g],coords[other]))


def sector(item,at,center,root,added,scale=1):
    require(item.parent==center.parent==root,'MAP_NONROOT_AREA')
    x,_,z=item.xyz()
    cx,_,cz=center.xyz()
    radius=math.hypot(x-cx,z-cz)
    require(radius>0.001,'MAP_CENTER_COLLISION')

    base=20 if b'Builders' in center.name else 14
    _,width,ring,height=struct.unpack_from('<ffii',item.body,at)
    extent=width*(14+5*(ring+(height-1)/2))*scale
    height=max(2,round((height-1)*scale)+1)
    ring=max(0,round((radius-base)/5-(height-1)/2))
    width=min(359,extent/radius)
    start=math.degrees(math.atan2(z-cz,x-cx))-width/2
    struct.pack_into('<ffii',item.body,at,start,width,ring,height)
    if added:
        require(struct.unpack_from('<I',item.body,at+32)[0]==4,'MAP_STREET_FLAGS')
        item.body[at+36:at+40]=bytes(4)


def validate_object(o):
    keys={'amount','asset','elevation','enabled','footprint','id','name','pos','rotation','scale','solid'}
    require(type(o) is dict and keys<=set(o)<=keys|{'polar','role'} and type(o['id']) is str and
            re.fullmatch('[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}',o['id'])
            and type(o['asset']) is str and type(o['name']) is str and 0<len(o['name'])<=100
            and type(o['enabled']) is bool and type(o['solid']) is bool
            and number(o['elevation'],-1000,1000) and number(o['scale'],0.05,20)
            and number(o['rotation'],-360,360),'MAP_INVALID_OBJECT')
    integer(o['amount'])
    point(o['pos'])
    box=o['footprint']
    require(type(box) is list and len(box)==4 and all(number(x,-10000,10000) for x in box)
            and box[0]<box[2] and box[1]<box[3],'MAP_INVALID_FOOTPRINT')
    return uuid.UUID(o['id']).hex


def place(scene,profile,source,asset,key,pos,angle,scale,y,variant=None,polar=None):
    spec=profile['assets'].get(asset)
    require(spec,'MAP_UNSUPPORTED_ASSET '+asset[:32])
    origin,guid,kind,template=spec
    ref=source(origin)
    donor=ref.items[guid]
    layer=scene.city['layer']
    if scene.root==ref.root:
        layer=donor.layer
    if polar is not None and not scene.city['campaign']:
        layer=scene.items[scene.street_center].layer
    _,obj=scene.clone(donor,key,scene.root,layer)
    require(obj.template==template,'MAP_TEMPLATE_MISMATCH')
    obj.transform(*pos,y,angle,scale)
    at=ref.city['areas'].get(guid)
    if at is not None:
        center=scene.city['center']
        obj.body[at+16:at+32]=bytes.fromhex(center)
        if polar is None:
            sector(obj,at,scene.items[center],scene.root,True,scale)
        else:
            center=scene.street_center
            obj.body[at+16:at+32]=bytes.fromhex(center)
            struct.pack_into('<ffii',obj.body,at,polar['start'],polar['span'],polar['ring'],polar['depth']+1)
            require(struct.unpack_from('<I',obj.body,at+32)[0]==4,'MAP_STREET_FLAGS')
            obj.body[at+36:at+40]=bytes(4)
    if variant:
        obj.template,component=variant
        require(at and at==246,'MAP_VARIANT_COMPONENT')
        obj.body[226:242]=bytes.fromhex(component)
    scene.templates.add(obj.template)
    return obj


def arc_overlap(a,w,b,h):
    return abs((a+w/2-b-h/2+180)%360-180)<(w+h)/2-.0001


def edges_cross(a,b):
    def side(p,q,r):
        return (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
    for u,v in zip(a,a[1:]+a[:1]):
        for x,y in zip(b,b[1:]+b[:1]):
            if any(max(u[j],v[j])<min(x[j],y[j]) or max(x[j],y[j])<min(u[j],v[j]) for j in (0,1)):
                continue
            if side(u,v,x)*side(u,v,y)<=0 and side(x,y,u)*side(x,y,v)<=0:
                return True
    return False


def reserve(net,lot):
    if lot['minimum'] is not None:
        return net['base']+lot['minimum']*net['step']
    return net['reserve']


def polar_pose(net,center,lot,s):
    require(type(s) is dict and set(s)=={'ring','depth','turn','start','span'},'MAP_POLAR_FORMAT')
    ring=integer(s['ring'],128)
    turn=integer(s['turn'],3)
    w,h=lot['width'],lot['depth']
    if turn%2:
        w,h=h,w
    r=net['base']+net['step']*ring
    require(r>=reserve(net,lot) and integer(s['depth'],8)==h,'MAP_POLAR_RESERVED_OR_DEPTH')
    a,b=s['start'],s['span']
    require(number(a,0,360) and a<360 and number(b,.0001,360),'MAP_POLAR_ANGLE')
    mid=r+net['step']*h/2
    columns=math.ceil(w/.68)
    pitch=mid*math.radians(b)/columns
    require(.68*net['step']-.0001<=pitch<=.68*net['step']*(1+1/columns)+.0001,'MAP_POLAR_WIDTH')
    def at(radius,angle):
        t=math.radians(angle)
        return [center[0]+radius*math.cos(t),center[1]+radius*math.sin(t)]
    n=math.ceil(b/3)
    outline=[at(radius,a+b*j/n) for radius,indices in ((r,range(n+1)),(r+h*net['step'],range(n,-1,-1))) for j in indices]
    return at(mid,a+b/2),(a+b/2-lot['bearing']+turn*90+180)%360-180,outline


def polar_free(net,s,occupied,bounds,piles,outline):
    r,t=s['ring'],s['ring']+s['depth']
    a,b=s['start'],s['span']
    for u in occupied:
        if u['ring']<t and u['ring']+u['depth']>r and arc_overlap(a,b,u['start'],u['span']):
            return False
    for road in net['roads']:
        if road['inner']<t and road['outer']>r and arc_overlap(a,b,road['start'],road['span']):
            return False
    if not inside(outline[0],bounds[0]) or edges_cross(outline,bounds[0]):
        return False
    for box in bounds[1:]+piles:
        if inside(box[0],outline) or inside(outline[0],box) or edges_cross(outline,box):
            return False
    return True


def polar_layout(scene,profile,design,moves,grid):
    mode=street_mode(scene.city,design)
    net=grid['nets'][mode]
    scene.street_center=net['id']
    center=scene.items[net['id']].xyz()[::2]
    occupied=[]
    for u in net['occupied']:
        item=scene.items[u['id']]
        a,b,i,h=struct.unpack_from('<ffii',item.body,scene.city['areas'][u['id']])
        occupied.append(dict(start=a,span=b,ring=i,depth=h-1))
    piles=[]
    for guid,box in grid['piles'].items():
        if guid in moves:
            delta=[a-b for a,b in zip(moves[guid]['after'],moves[guid]['before'])]
            box=[[x+delta[0],z+delta[1]] for x,z in box]
        piles.append(box)
    for o in design['objects']:
        if not o['enabled'] or 'polar' in o or not o['solid']:
            continue
        x,z=o['pos']
        a=math.radians(o['rotation'])
        l,d,r,t=o['footprint']
        piles.append([[x+o['scale']*(u*math.cos(a)-v*math.sin(a)),z+o['scale']*(u*math.sin(a)+v*math.cos(a))]
                      for u,v in ((l,d),(r,d),(r,t),(l,t))])
    return net,center,occupied,piles


def polar_plots(net,center,occupied,bounds,piles,lot):
    cols=math.ceil(lot['width']/.68)
    depth=lot['depth']
    for ring in range(math.ceil((reserve(net,lot)-net['base'])/net['step']),40,depth):
        mid=net['base']+net['step']*(ring+depth/2)
        n=math.floor(2*math.pi*mid/(net['step']*.68))
        for j in range(0,n-cols+1,cols):
            s=dict(ring=ring,depth=depth,start=360*j/n,span=360*cols/n,turn=0)
            pos,angle,outline=polar_pose(net,center,lot,s)
            if polar_free(net,s,occupied,bounds,piles,outline):
                occupied.append(s)
                yield pos,angle,s
    raise ValueError('MAP_NO_FREE_PLOT')




LINE=b'FrostpunkRadialStreetNetSegment'
ARC=b'FrostpunkRadialStreetNetArcSegment'
NODE=struct.Struct('<Bii fif 4f')


def street_graph(body,net,streets):
    begin,end,digest=net['streetData']
    raw=body[begin:end]
    require(api.sha(raw)==digest,'MAP_STREET_PROFILE')
    pos=0

    def take(fmt):
        nonlocal pos
        result=struct.unpack_from(fmt,raw,pos)
        pos+=struct.calcsize(fmt)
        return result

    links=[]
    for _ in range(take('<I')[0]):
        size=take('<B')[0]
        kind,now,last=take('<%dsii'%size)
        require(kind in (LINE,ARC) and now==last==0,'MAP_STREET_TYPE')
        if kind==ARC:
            take('<5f')
        i,r,j,t=take('<4I')
        require(t==r+(kind==LINE),'MAP_STREET_STEP')
        links.append(((r,i),(t,j)))
    base,*center,count=take('<5fI')
    nodes=[]
    for r in range(count):
        flag,n=take('<BI')
        require(flag==1,'MAP_STREET_RING')
        nodes.append([take(NODE.format) for _ in range(n)])
    require(pos==len(raw) and base==net['base'] and center[::2]==net['center'],'MAP_STREET_LAYOUT')

    def radius(r):
        return base+net['step']*r

    def encode(edges):
        out=bytearray(struct.pack('<I',len(edges)))
        for (r,i),(t,j) in edges:
            kind=ARC if r==t else LINE
            out+=bytes([len(kind)])+kind+bytes(8)
            if r==t:
                out+=struct.pack('<5f',*center,radius(r))
            out+=struct.pack('<4I',i,r,j,t)
        out+=struct.pack('<5fI',base,*center,len(nodes))
        for ring in nodes:
            out+=struct.pack('<BI',1,len(ring))
            for node in ring:
                out+=NODE.pack(*node)
        return out

    require(encode(links)==raw,'MAP_STREET_ROUNDTRIP')

    def angle(v):
        return nodes[v[0]][v[1]][3]

    def vertex(r,a):
        while len(nodes)<=r:
            nodes.append([])
        ring=nodes[r]
        for j,u in enumerate(ring):
            if abs((a-u[3]+180)%360-180)<.0001:
                return r,j
        a=struct.unpack('<f',struct.pack('<f',(a+90)%360-90))[0]
        b=math.radians(a)
        d=radius(r)
        x,y,z,w=center
        ring.append((1,0,0,a,r,d,x+d*math.cos(b),y,z+d*math.sin(b),w+1))
        return r,len(ring)-1

    added=[]
    for s in streets:
        r,t,a,b=(s[k] for k in ('inner','outer','start','span'))
        if b:
            added.append((vertex(r,a),vertex(r,a+b)))
        else:
            chain=[vertex(k,a) for k in range(r,t+1)]
            added.extend(zip(chain,chain[1:]))
    edges=[]
    neighbors={}
    for u,v in links+added:
        chain=[u]
        r=u[0]
        if r==v[0]:
            length=(angle(v)-angle(u))%360 or 360
            cuts=[((n[3]-angle(u))%360,(r,j)) for j,n in enumerate(nodes[r])]
            chain.extend(k for delta,k in sorted(cuts) if .0001<delta<length-.0001)
        chain.append(v)
        for a,b in zip(chain,chain[1:]):
            edges.append((a,b))
            neighbors.setdefault(a,set()).add(b)
            neighbors.setdefault(b,set()).add(a)
    require(len(edges)==len(set(edges)),'MAP_STREET_DUPLICATE')
    reached={u for u in neighbors if u[0]==0}
    queue=list(reached)
    while queue:
        for v in neighbors[queue.pop()]:
            if v not in reached:
                reached.add(v)
                queue.append(v)
    require(all(u in reached and v in reached for u,v in added),'MAP_STREET_DISCONNECTED')
    body[begin:end]=encode(edges)
    return len(edges),sum(map(len,nodes)),[u in reached for u,v in links]


def build_streets(scene,net,center,occupied,piles,design,info):
    streets=design['streets']
    require(net['id'] not in design['anchors'] and list(center)==net['center'] and
            type(streets) is list and bool(streets),'MAP_STREET_NETWORK')
    roads=list(net['roads'])
    for s in streets:
        require(type(s) is dict and set(s)=={'inner','outer','start','span'},'MAP_STREET_FORMAT')
        r,t=integer(s['inner'],128),integer(s['outer'],128)
        a,b=s['start'],s['span']
        require(number(a,0,360) and a<360 and number(b,0,360) and
                ((b==0 and r<t) or (1<=b<=180 and r==t and r>0)),'MAP_STREET_SHAPE')
        for other in roads:
            if b and other['span']:
                require(r!=other['inner'] or not arc_overlap(a,b,other['start'],other['span']),'MAP_STREET_OVERLAP')
            elif not b and not other['span']:
                require(t<=other['inner'] or r>=other['outer'] or abs((a-other['start']+180)%360-180)>=.0001,
                        'MAP_STREET_OVERLAP')
        require(not any(r<u['ring']+u['depth'] and t>u['ring'] and
                        arc_overlap(a,b,u['start'],u['span']) for u in occupied),'MAP_STREET_OCCUPIED')
        n=max(1,math.ceil(b/3))
        path=[]
        for j in range(n+1):
            d=net['base']+net['step']*(r+(t-r)*j/n)
            theta=math.radians(a+b*j/n)
            path.append([center[0]+d*math.cos(theta),center[1]+d*math.sin(theta)])
        require(inside(path[0],scene.bounds[0]) and
                not any(inside(path[0],p) for p in scene.bounds[1:]+piles) and
                not any(edges_cross([u,v],p) for p in scene.bounds+piles for u,v in zip(path,path[1:])),
                'MAP_STREET_BLOCKED')
        roads.append(dict(s,connected=True))
    segments,nodes,connected=street_graph(scene.items[net['id']].body,net,streets)
    for i,linked in enumerate(connected):
        roads[i]=dict(roads[i],connected=linked)
    info.update(streetNetwork=net['id'],streets=len(streets),streetSegments=segments,streetNodes=nodes,streetContacts=0)
    return dict(net,roads=roads)


def street_contact(s,roads):
    r,t=s['ring'],s['ring']+s['depth']
    for road in roads:
        if not road['connected']:
            continue
        if road['span']:
            if road['inner'] in (r,t) and arc_overlap(s['start'],s['span'],road['start'],road['span']):
                return True
        elif road['inner']<t and road['outer']>r:
            delta=abs((road['start']-s['start']-s['span']/2+180)%360-180)
            if abs(delta-s['span']/2)<.001:
                return True
    return False





LANDSHIP = (
    ('507c82be9381c1b5134c69454a11b4df','eff_dreadnought_01'),
    ('12f2c0589f98e89c0840604ad6554062','eff_dreadnought_02'),
)
LANDSHIP_PATH='graphics/effects/00sequences/winterhome/'


def steel_templates(load, *, windows=None):
    """Solo sobre los cuatro miembros verificados por MapProfile. Conservar buffers y rangos de dibujo."""
    from frost_ids import murmur2
    table=load('fdf27723')
    first,second,metal=map(load,('e6e18f50','5dd5174d','746fcfb5'))


    material=metal[701552:702591]
    require(material.startswith(struct.pack('<I',608)) and
            material.endswith(b'ALBEDO_TEXTURE INTERIOR_AFFECT_EMISSIVE MATERIAL_TEXTURE NORMAL_MAPPING'+bytes(1))
            and b'RES_Metal_002_ALB_00.dds' in material and b'RES_Metal_002_NOR_00.dds' in material,
            'MAP_STEEL_MATERIAL')
    if windows is None: windows=bool(api.platform_io)
    start=323690 if windows else 323081
    require(struct.unpack_from('<II',table)==(0xc0deeeef,6305 if windows else 6292) and
            table[start:start+11]==b'Winterhome'+bytes(1) and
            struct.unpack_from('<I',table,start+11)==(15,) and
            table[start+31:start+63]==first[:16]+second[:16], 'MAP_STEEL_CATALOG')


    neutral=metal[702591+249:702591+289]
    require(neutral==metal[704023+249:704023+289]==struct.pack('<10f',1,0,1,0,1,1,1,1,0,0)
            and metal[702591+16]==metal[704023+16]==1,'MAP_STEEL_PARAMETERS')
    result={}
    for (guid,name),(raw,start,end,triangles) in zip(LANDSHIP,(
            (first,1404900,1405904,31042),(second,1440104,1441084,32277))):
        key=bytes.fromhex(guid)
        ident=murmur2((LANDSHIP_PATH+name+'.binarytemplate').encode())
        require(raw[:16]==key and b'EFF_'+name[4:].encode()+bytes(1)+key+struct.pack('<I',1) in table and
                raw[start:start+4]==material[:4] and b'EMISSIVE_MASK' in raw[start:end] and
                struct.unpack_from('<II',raw,end+17)==(0,triangles),'MAP_STEEL_GROUP')


        groups=([(end,0,triangles,3500),(1407292,93126,60,4000)] if raw is first else
                [(end,0,triangles,3000)])
        body=bytearray(raw)
        for at,offset,count,power in groups:
            require(raw[at-1]==0 and raw[at+16]==0x10 and
                    struct.unpack_from('<II',raw,at+17)==(offset,count) and
                    raw[at+149:at+185]==struct.pack('<III',offset,count,0)*3 and
                    struct.unpack_from('<f',raw,at+285)==(power,),'MAP_LANDSHIP_PARAMETERS')
            body[at+16]=metal[702591+16]
            body[at+249:at+289]=neutral
        body[start:end]=material
        result[ident]=bytes(body)
    require(set(result)=={0xe6e18f50,0x5dd5174d},'MAP_STEEL_IDS')
    return result


def place_static(scene,profile,source,key,o,parts,scale,directory):
    donor=source(BUILDERS).items['3a3ac61d140b248fd749142e568a6a05']
    require(donor.kind==1 and len(donor.body)==238 and
            donor.template=='fde19ae408dbe0bf014a53b5ad386508','MAP_LANDSHIP_PROFILE')
    for guid,name in parts:
        _,obj=scene.clone(donor,key+'/'+name,scene.root,scene.city['layer'])
        obj.template=guid

        struct.pack_into('<16f',obj.body,43,1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)
        obj.transform(*o['pos'],o['elevation'],o['rotation'],scale*o['scale'])
        profile['dependencies'][guid]=['templates/'+directory+name,1,0,[]]
        scene.templates.add(guid)


def objects(scene,profile,source,design,info,moves,parts=(),roles=None):
    seen=set()
    info.update(objects=0,markers={},buildings=0)
    variants=profile['variants'] if scene.city==profile['cities'][BUILDERS] else {}
    counts=(design.get('rules') or {}).get('buildings',{}) if scene.city['campaign'] else {}
    for o in design['objects']:
        validate_object(o)
    grid=profile['grids'][scene.map_id]
    net,center,occupied,piles=polar_layout(scene,profile,design,moves,grid)
    if 'streets' in design:
        net=build_streets(scene,net,center,occupied,piles,design,info)
    info.update(polar=0,legacyReserved=0)
    for o in design['objects']:
        key=validate_object(o)
        require(key not in seen,'MAP_DUPLICATE_OBJECT')
        seen.add(key)
        if not o['enabled']:
            continue
        asset=o['asset']
        sector_data=o.get('polar')
        lot=profile['lots'].get(asset)
        if 'role' in o:
            base,lot=frostroles.resolve(profile,o,scene.map_id==BUILDERS)
        if 'polar' in o:
            require(lot and o['scale']==1 and o['solid'],'MAP_POLAR_ASSET')
            pos,angle,outline=polar_pose(net,center,lot,sector_data)
            require(math.dist(pos,o['pos'])<.002 and abs(angle-o['rotation'])<.002,'MAP_POLAR_POSE')
            require(polar_free(net,sector_data,occupied,scene.bounds,piles,outline),'MAP_POLAR_BLOCKED')
            occupied.append(sector_data)
            info['polar']+=1
            if 'streets' in design and street_contact(sector_data,net['roads']):
                info['streetContacts']+=1
        elif lot and math.dist(center,o['pos'])-lot['depth']*net['step']*o['scale']/2<reserve(net,lot):
            info['legacyReserved']+=1
        if 'role' in o:
            require(roles is not None,'ROLE_CONTEXT')
            roles.place(scene,source,key,o,base,parts,info,center)
            info['objects']+=1
            continue
        if asset in MARKERS:
            info['markers'][asset]=info['markers'].get(asset,0)+1
            continue
        require(o['amount']==1,'MAP_OBJECT_QUANTITY_UNSUPPORTED')
        if asset=='wh_dreadnought':
            place_static(scene,profile,source,key,o,LANDSHIP,8,LANDSHIP_PATH)
            info["landship"]="steel"
        elif asset.startswith('ff_static'):
            require(asset in parts,'MESH_MISSING_PACKAGE')
            place_static(scene,profile,source,key,o,parts[asset],1,frostmesh.DIRECTORY)
        else:
            place(scene,profile,source,asset,key,o['pos'],o['rotation'],o['scale'],o['elevation'],variants.get(asset),sector_data)
        info['objects']+=1
    if not counts:
        return


    reverse={v[3]:k for k,v in profile['assets'].items() if v and v[2]=='city' and v[1] in profile['cities'][v[0]]['areas']}
    reverse.update({v[0]:k for k,v in variants.items()})
    require(sum(integer(n) for n in counts.values())+len(seen)<=65535,'MAP_BUILDING_LIMIT')
    for template,n in sorted(counts.items()):
        if not n:
            continue
        require(template in reverse,'MAP_UNSUPPORTED_BUILDING '+template[:32])
        asset=reverse[template]
        plots=polar_plots(net,center,occupied,scene.bounds,piles,profile['lots'][asset])
        for j in range(n):
            pos,angle,plot=next(plots)
            place(scene,profile,source,asset,template+'/'+str(j),pos,angle,1,0,variants.get(asset),plot)
            info['buildings']+=1


def check_ring(ring,original):

    def side(a,b,c):
        return (b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1])

    if len(original)==len(ring):
        ring=[p for j,p in enumerate(ring) if not j or p!=ring[j-1] or original[j]!=original[j-1]]
    segments=list(zip(ring,ring[1:]+ring[:1]))
    require(len(ring)>=3 and abs(sum(side(ring[0],a,b) for a,b in segments))>1e-5,'MAP_ZERO_AREA')
    for j,(a,b) in enumerate(segments):
        require(math.dist(a,b)>1e-6,'MAP_ZERO_EDGE')
        for k in range(j+2,len(segments)):
            if not j and k==len(segments)-1:
                continue
            c,d=segments[k]
            if max(a[0],b[0])<min(c[0],d[0]) or max(c[0],d[0])<min(a[0],b[0]):
                continue
            if max(a[1],b[1])<min(c[1],d[1]) or max(c[1],d[1])<min(a[1],b[1]):
                continue
            require(side(a,b,c)*side(a,b,d)>0 or side(c,d,a)*side(c,d,b)>0,'MAP_ZONE_CROSSING')


def inside(p,ring):
    x,z=p
    hit=False
    a,b=ring[-1]
    for c,d in ring:
        if (b>z)!=(d>z) and x<(c-a)*(z-b)/(d-b)+a:
            hit=not hit
        a,b=c,d
    return hit


def preload(scene,profile,load,result,stats):
    if not scene.templates:
        return
    key,at,end=scene.city['reslist']
    data=load(key)
    pos=at+4
    entries={}
    for _ in range(struct.unpack_from('<I',data,at)[0]):
        stop=data.index(0,pos+1,end)
        entries[data[pos+1:stop]]=data[pos:stop+9]
        pos=stop+9
    require(pos==end,'MAP_RESOURCE_LIST')
    original=len(entries)
    pending=list(scene.templates)
    visited=set()
    while pending:
        guid=pending.pop()
        if guid in visited:
            continue
        visited.add(guid)
        name,kind,flags,children=profile['dependencies'][guid]
        pending.extend(children)
        path=name.encode()
        entries.setdefault(path,b'\1'+path+b'\0'+struct.pack('<II',kind,flags))
    stats['preload']=len(entries)-original
    if stats['preload']:
        table=struct.pack('<I',len(entries))+b''.join(entries[n] for n in sorted(entries))
        result.setdefault('scenes',{})[int(key,16)]=data[:at]+table+data[end:]


def paths(framework):
    folder=api.safe_path(framework,'Maps')
    if not os.path.lexists(folder):
        return []
    require(folder.is_dir(),'MAP_DIRECTORY_INVALID')
    return sorted(p for p in folder.iterdir() if not p.name.startswith('.') and
                  p.name.lower().endswith(('.frostmap.json','.frostdesign.json')))


def payloads(framework,members,project=None,files=None,external=None,changes=None,*,composer=None,owners=None):
    if files is None:
        files=[project] if project is not None else paths(framework)
    if not files:
        return {},{}
    profile=api.read_json(Path(__file__).with_name('MapProfile.json'))
    projects=read_projects(profile,files)
    base_cache={}
    cache={}
    donors={}

    def load_base(key):
        if key not in base_cache:
            family=profile['members'][key][0]
            if composer is not None:
                base_cache[key]=composer.get_base_member(
                    family,int(key,16),
                    lambda fam,ident,k=key: members(framework,profile,{k:[]})[fam][ident])
            else:
                base_cache[key]=members(framework,profile,{key:[]})[family][int(key,16)]
        return base_cache[key]

    def load(key):
        if key not in cache:
            family=profile['members'][key][0]
            if composer is not None:
                cache[key]=composer.get_member(family,int(key,16),lambda *_: load_base(key))
            else:
                cache[key]=load_base(key)
        return cache[key]

    def source(key):
        if key not in donors:
            donors[key]=Scene(load_base(key),profile['cities'][key])
        return donors[key]

    def owner_for(scene_id,digest):
        if isinstance(owners,dict):
            if digest in owners:
                return owners[digest]
            if scene_id in owners:
                return owners[scene_id]
        return 'frostmaps'

    result,info,edits={},{},{}
    roles=frostroles.Roles(framework,profile,load_base,result,changes or {})
    registered={}
    mesh_members=set()
    if external:
        require(external.keys()<={digest for _,digest in projects.values()},'MESH_MISSING_MAP')
        mesh_owners={digest: owner_for(key,digest) for key,(_,digest) in projects.items()
                     if digest in external and owners and (digest in owners or key in owners)}
        registered=frostmesh.compile_static(framework,external,load_base,profile,result,
                                             composer=composer,owners=mesh_owners)

        mesh_members={(family,ident) for family,data in result.items() for ident in data}
    for key,(doc,digest) in projects.items():
        owner=owner_for(key,digest)
        if composer is not None:
            for point_guid in doc['moves']:
                composer.claim('world:move',f'{key}:{point_guid}',owner)
            if 'design' in doc:
                d_claim=doc['design']
                for anchor_guid in d_claim['anchors']:
                    composer.claim('world:anchor',f'{key}:{anchor_guid}',owner)
                if d_claim.get('zones') is not None:
                    composer.claim('world:zones',key,owner)
                if 'streets' in d_claim:
                    composer.claim('world:streets',key,owner)
                for obj in d_claim['objects']:
                    if type(obj) is dict and obj.get('enabled'):
                        composer.claim('world:object',f'{key}:{validate_object(obj)}',owner)
        stats=info[key]=dict(moves=len(doc['moves']),sha256=digest)
        raw=move_resources(load(key),profile['points'][key],doc['moves'])
        parts={}
        if digest in registered:
            parts,stats['external']=registered[digest]
            used={o['asset'] for o in doc.get('design',{}).get('objects',[])
                  if type(o) is dict and o.get('enabled') and type(o.get('asset')) is str
                  and o['asset'].startswith('ff_static')}
            require(used==parts.keys(),'MESH_ASSET_MISMATCH')
        if 'design' in doc:
            d=doc['design']
            city=profile['cities'][key]
            scene=Scene(raw,city)
            scene.anchors(d['anchors'],source)
            if d.get('zones') is not None:
                scene.zones(d['zones'],source)
            if city['campaign'] and d.get('rules') is not None:
                patch_rules(profile,city,d['rules'],load,edits)
            scene.map_id=key
            scene.bounds=d.get('zones') or original_bounds(scene)
            objects(scene,profile,source,d,stats,doc['moves'],parts,roles)
            stats.update(anchors=len(d['anchors']),zones=len(d.get('zones') or []),rules=bool(city['campaign'] and d.get('rules') is not None))
            if stats.get('landship') and 0xe6e18f50 not in result.get('templates',{}):
                result.setdefault('templates',{}).update(steel_templates(load_base))
            preload(scene,profile,load,result,stats)
            raw=scene.encode()
        stats['scene_sha256']=api.sha(raw)
        if raw!=load(key):
            result.setdefault('scenes',{})[int(key,16)]=raw
    if composer is not None and roles.additions:
        result['templates'][frostmesh.CATALOG]=composer.merge_template_catalog(
            roles.additions,{guid:1281 for guid,_ in roles.additions},'frostmaps',
            lambda *_: load_base('fdf27723'),windows=bool(api.platform_io))
        mesh_members.add(('templates',frostmesh.CATALOG))
    else:
        roles.finish()
    if edits:
        result['common']=apply_rules(edits,load)
    require(result,'MAP_NO_GAME_CHANGES')
    if composer is not None:
        for family,data in result.items():
            for ident,body in data.items():
                if (family,ident) in mesh_members:
                    continue
                composer.put_member(family,ident,body,allow_replace=True,owner='frostmaps',mode='STRUCTURAL_CODEC')
    return result,info


def original_bounds(scene):
    rings=[]
    for mesh,graph,ids in scene.city['rings']:
        m=struct.unpack_from('<16f',scene.items[mesh].body,43)
        ring=[]
        for guid in ids:
            x,y,z,w=struct.unpack_from('<4f',scene.items[guid].body,91)
            ring.append([x*m[j]+y*m[4+j]+z*m[8+j]+w*m[12+j] for j in (0,2)])
        rings.append(ring)
    return rings


if __name__=='__main__':

    import argparse
    import json
    import gameplay_resources
    parser=argparse.ArgumentParser(description='Check a FrostEditor project without launching Frostpunk.')
    parser.add_argument('--check',type=Path,required=True)
    file=parser.parse_args().check.absolute()
    try:
        payload,report=payloads(Path(__file__).resolve().parents[2],gameplay_resources.members,file)
        for group in payload.values():
            gameplay_resources.pack(group)
        print(json.dumps(report,indent=2))
    except (OSError,ValueError,RuntimeError,TypeError,KeyError,RecursionError,struct.error) as error:
        parser.error(str(error)[:160])
