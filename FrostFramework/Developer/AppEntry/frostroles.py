"""Funciones por instancia sobre plantillas y sectores verificados de Steam 1.6.1."""
import math
import struct
import integration as api
import frostmesh

require=api.require
STATIC=('Decoración','Naturaleza','Infraestructura','Ambiente')
IDENTITY=(1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1)


def resolve(profile,o,autumn):
    role=o['role']
    require(type(role) is dict and set(role)=={'kind','template'} and
            all(type(v) is str for v in role.values()),'ROLE_FORMAT')
    kind,key=role['kind'],role['template']
    require(o['amount']>=1 and (kind=='Recurso' or o['amount']==1),'ROLE_AMOUNT')
    r=profile['roles']
    if kind in STATIC or kind=='Generador':
        require(not key and 'polar' not in o,'ROLE_UNEXPECTED_TEMPLATE')
        return (None,None) if kind in STATIC else (r['generator'],None)
    if kind=='Recurso':
        require(key in r['resources'] and 'polar' not in o,'ROLE_UNSUPPORTED_RESOURCE')
        return r['resources'][key],None
    require(key in r['buildings'] and r['specs'][key]['kind']==kind,'ROLE_UNSUPPORTED_BUILDING')
    donor=r['specs'][key]['donor']
    lot=dict(profile['lots'][donor])
    if key==r['house']:
        lot.update(width=2,depth=2,bearing=0,minimum=None)
        if autumn:
            key=r['autumnHouse']
    else:
        if o['asset']!=donor:
            lot['bearing']=0
        if autumn and donor in profile['variants']:
            key=profile['variants'][donor][0]
    require('polar' in o,'ROLE_SECTOR_REQUIRED')
    return key,lot


def local(matrix,angle,scale=1):
    """Componer en el sistema local del edificio, sin girar el acceso ni la colisión."""
    c,s=math.cos(math.radians(angle))*scale,math.sin(math.radians(angle))*scale
    out=[]
    for i in range(0,16,4):
        x,y,z,w=matrix[i:i+4]
        out.extend((x*c-z*s,y*scale,x*s+z*c,w))
    return out


def name(value):
    return b'\1'+value.encode('utf8')+b'\0'


def customize(raw,spec,guid,parts,amount):
    data=bytearray(raw)
    data[:16]=bytes.fromhex(guid)
    for at in spec['variants']:

        data[at:at+16]=data[:16]
    if 'amount' in spec:
        struct.pack_into('<i',data,spec['amount'],amount)
    if len(parts)>1:
        at=spec['extra']
        count,=struct.unpack_from('<I',data,at)
        struct.pack_into('<I',data,at,count+len(parts)-1)
        for j,(path,mat) in enumerate(parts[1:],1):
            data+=name('ff_part_'+str(j))+name(path)+struct.pack('<16f',*mat)+b'\0\0\0\xff'+bytes(6)
    start,end=spec['mesh']
    path,mat=parts[0]
    data[start:end]=name(path)+struct.pack('<16f',*mat)+bytes(2)
    return bytes(data)


def mappings(obj,spec,extra):


    body=obj.body
    if spec['kind']=='Generador':
        at=body.rfind(struct.pack('<I',spec['count'])+bytes(16)+b'\xff'*4)
        require(at>196,'ROLE_GENERATOR_MAPPING')
    else:
        at=305 if spec['kind']=='Recurso' else 395
    count,=struct.unpack_from('<I',body,at)
    stop=at+4+20*count
    require(count<=256 and stop+4<=len(body),'ROLE_LIGHTMAP')
    if count!=spec['count']:
        require(spec['donor']=='d23f4f20' and count==51 and spec['count']==36,'ROLE_ELEMENT_COUNT')

        body[at:]=struct.pack('<I',36)+(bytes(16)+b'\xff'*4)*36+bytes(4)
        stop=at+4+20*36
    if extra:
        struct.pack_into('<I',body,at,spec['count']+extra)
        body[stop:stop]=(bytes(16)+b'\xff'*4)*extra


class Roles:
    def __init__(self,framework,profile,load,result,changes):
        self.framework,self.profile,self.load,self.result=framework,profile,load,result
        self.changes=changes
        self.additions=[]
        self.occupied=None

    def models(self,asset,parts,info):
        r=self.profile['roles']
        deps=self.profile['dependencies']
        if asset.startswith('ff_static'):
            require(asset in parts,'MESH_MISSING_PACKAGE')
            for g,label in parts[asset]:
                deps[g]=['templates/graphics/'+label,1,0,[]]
            return [(g,IDENTITY) for g,_ in parts[asset]]
        if asset=='wh_dreadnought':
            from frostmaps import LANDSHIP
            info['landship']='steel'
            return [(g,local(IDENTITY,0,8)) for g,_ in LANDSHIP]
        require(asset in r['meshes'],'ROLE_MODEL')
        return r['visuals'].get(asset,[(r['meshes'][asset],IDENTITY)])

    def publish(self,scene,key,base,spec,visuals,angle,o):
        from frost_ids import murmur2
        from gameplay_resources import ENTRY
        if self.occupied is None:
            index=(api.repository(self.framework)/'templates.idx').read_bytes()
            require(api.sha(index)==self.profile['indices']['templates'],'ROLE_TEMPLATE_INDEX')
            self.occupied={row[0] for row in ENTRY.iter_unpack(index[11:])}
        token=api.sha(('FrostRole/1/'+scene.root+'/'+key+'/'+base).encode())
        guid=token[:32]
        label='ff_role_'+token[:24]
        path='graphics/'+label
        ident=murmur2((path+'.binarytemplate').encode())
        templates=self.result.setdefault('templates',{})
        deps=self.profile['dependencies']
        require(ident not in self.occupied and ident not in templates and guid not in deps,'ROLE_ID_CONFLICT')
        member=spec['member']
        raw=self.load(member)
        if int(member,16) in self.changes:
            edited=self.changes[int(member,16)]
            require(len(edited)==len(raw),'ROLE_GAMEPLAY_LAYOUT')
            raw=edited
        require(raw[:16].hex()==base,'ROLE_BASE')
        pieces=[(deps[g][0][10:],local(m,angle,o['scale'])) for g,m in visuals]
        templates[ident]=customize(raw,spec,guid,pieces,o['amount'])
        self.additions.append((guid,label))
        deps[guid]=['templates/'+path,1281,deps[base][2],deps[base][3]+[g for g,_ in visuals]]
        scene.templates.add(guid)
        return guid

    def place(self,scene,source,key,o,base,parts,info,center):
        from frostmaps import place,BUILDERS
        models=self.models(o['asset'],parts,info)
        kind=o['role']['kind']
        stats=info.setdefault('roles',{})
        stats[kind]=stats.get(kind,0)+1
        if base is None:
            donor=source(BUILDERS).items['3a3ac61d140b248fd749142e568a6a05']
            require(donor.kind==1 and len(donor.body)==238,'ROLE_STATIC_DONOR')
            for j,(g,m) in enumerate(models):
                _,obj=scene.clone(donor,key+'/'+str(j),scene.root,scene.city['layer'])
                obj.template=g
                mat=local(m,o['rotation'],o['scale'])
                for i,x in enumerate((o['pos'][0],o['elevation'],o['pos'][1])):
                    mat[12+i]+=x
                struct.pack_into('<16f',obj.body,43,*mat)
                scene.templates.add(g)
            return
        spec=self.profile['roles']['specs'][base]
        if kind=='Generador':
            obj=scene.items[scene.street_center]
            require(stats[kind]==1 and obj.template==base and math.dist(center,o['pos'])<.002
                    and abs(obj.xyz()[1]-o['elevation'])<.002,'ROLE_GENERATOR_CENTER')
        else:
            asset=spec['donor']
            sector=o.get('polar')
            angle=0
            if sector:
                lot=self.profile['lots'][asset]
                angle=sector['start']+sector['span']/2-lot['bearing']+sector['turn']*90
            obj=place(scene,self.profile,source,asset,key,o['pos'],angle,1,o['elevation'],polar=sector)
            if sector:
                require(obj.body[226:242].hex()==self.profile['roles']['specs'][obj.template]['area'],'ROLE_SECTOR')
                obj.body[226:242]=bytes.fromhex(spec['area'])
            else:
                struct.pack_into('<12f',obj.body,43,*IDENTITY[:12])
        x,_,z=struct.unpack_from('<3f',obj.body,43)
        yaw=math.degrees(math.atan2(z,x))
        mappings(obj,spec,len(models)-1)
        obj.template=self.publish(scene,key,base,spec,models,o['rotation']-yaw,o)

    def finish(self):
        if self.additions:
            templates=self.result['templates']
            table=templates.get(frostmesh.CATALOG,self.load('fdf27723'))
            templates[frostmesh.CATALOG]=frostmesh.catalog(table,self.additions,{g:1281 for g,_ in self.additions})
