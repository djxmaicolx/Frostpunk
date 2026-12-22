"""Recursos de interfaz y relaciones gráficas. Lectura local sin extraer archivos del juego."""
import collections
import frost,graphics,scene_profile

def index(db,codec,rows,edge,patch,base):
    textures=set(frost.ARCHIVE.entries('textures-s3'))|{f'{k:08x}' for k in patch['textures-s3']}
    counts=collections.Counter()
    def scan(value,label):
        if isinstance(value,dict):
            for field,child in value.items():
                if not field.startswith('$'):
                    yield from scan(child,field)
        elif isinstance(value,list):
            for child in value:
                if isinstance(child,(dict,list,str)):yield from scan(child,label)
        elif isinstance(value,str) and value:
            if value in rows:
                yield ('Plantilla gráfica',label,value)
            elif value.lower().endswith('.dds'):
                path=value.lower().replace(chr(92),'/')[:-4]+'.texture'
                tex=frost.key(path)
                yield ('Textura' if tex in textures else 'Textura sin resolver',label,value+' · '+tex)
    added=[dict(id=r['member'],key=k,kind=int(r['kind'].split()[-1]))
           for k,r in rows.items() if k not in base and r['kind'].startswith('Plantilla ')]
    for v in [*graphics.inventory(db),*added]:
        kind=v['kind']
        if kind not in scene_profile.TEMPLATES:continue
        raw=patch['templates'].get(int(v['id'],16)) or frost.load(v)
        body=graphics.decode_template(raw,v,codec)
        if codec.encode(body['$type'],body)!=raw[24:body['$end']]:
            raise ValueError('Perfil gráfico distinto '+v['id'])
        key=v['key']
        r=rows[key]
        for group,label,target in dict.fromkeys(scan(body,'')):
            edge(r,group,label,target)
            if group=='Plantilla gráfica' and target!=key:
                edge(rows[target],'Usado por '+body['$type'],label,key)
            counts[group]+=1
        if kind==22:
            for field in ('Static bounding box','Height displacement','Number of terrain tile rings','Tessellation enabled','Enable ground holes support'):
                edge(r,'Terreno',field,body[field])
        elif kind in (8,19):
            values=body.get('Common',body)
            for field in ('Light type','Color','Intensity','Temperature','Max radius','Start falloff','End falloff'):
                if field in values:edge(r,'Iluminación',field,values[field])
        elif kind==7:
            if not body['Element definitions']['Element definitions']:
                edge(r,'Emisión','Activación al inicio',body['StartAtGameInit'])
            for i,element in enumerate(body['Element definitions']['Element definitions']):
                edge(r,'Capas del efecto',str(i)+' · '+element['$type'],element.get('Description') or str(element['$at']))
        elif kind==6:
            system=body['Particle system definition']
            for field in ('Life time','Life time variable','Spawn rate','Initial velocity'):
                if field in system:edge(r,'Emisión',field,system[field])
        elif kind==1:
            edge(r,'Geometría','Límites de la malla',body['Static bounding box'])
            edge(r,'Colisión','Volumen de colisión',body['Collision bounding box'])
        counts[kind]+=1
    print('Dependencias gráficas',dict(counts))


def behavior_trees(rows,edge,patch):
    """Estructura estática de BT. Las tareas conservan su ruta dentro del miembro.

    Los GUID de tarea pueden repetirse en otros árboles. La ruta incluye el
    índice de la raíz y todos los ordinales. Las coincidencias de bytes con
    otros recursos se muestran como indicios, sin inferir su campo ni efecto.
    """
    import re
    import struct
    literal=(frost.ARCHIVE.base.parent/'MacOS/Frostpunk').read_bytes()
    ids={bytes.fromhex(k):k for k in rows if re.fullmatch('[a-f0-9]{32}',k) and k!='0'*32}
    headers={1284:'d3706ddf',1285:'f643d862',1286:'3c967a72'}
    classes=set()
    count=0
    for template,r in rows.items():
        if not r['kind'].startswith('Plantilla '):continue
        kind=int(r['kind'].split()[-1])
        if kind not in headers:continue
        member=r['member']
        raw=patch['templates'].get(int(member,16)) or frost.ARCHIVE.unpack('templates',member)
        frost.require(raw[:16].hex()==template and int.from_bytes(raw[16:20],'little')==kind
                      and raw[20:24].hex()==headers[kind],'Cabecera BT · '+member)
        stack=[]
        paths=[]
        roots=0
        for match in re.finditer(rb'(?:Frostpunk)?BTTask[A-Za-z0-9_]+',raw):
            at=match.start()
            size=raw[at-1]
            # Las raíces llevan longitud de un byte. Los hijos llevan NameString.
            if size==1:
                frost.require(stack and raw[match.end()]==0,'Hijo BT sin padre · '+member)
                cls=match[0]
                offset=match.end()+1
                parent=stack[-1]
                path=parent[0]+'.'+str(parent[1])
                parent[1]+=1
            else:
                frost.require(not stack and 1<size<=len(match[0]),'Raíz BT incompleta · '+member)
                cls=match[0][:size]
                offset=at+size
                roots+=1
                path=str(roots)
            if cls not in classes:
                frost.require(cls+b'\0' in literal,'Clase de tarea sin nombre en la imagen · '+member)
                classes.add(cls)
            uid=raw[offset:offset+16].hex()
            pos=offset+16
            frost.require(raw[pos] in (0,1),'Nombre de tarea · '+member)
            end=raw.index(0,pos+1) if raw[pos] else pos
            title=raw[pos+1:end].decode()
            flags=raw[end+1:end+11]
            frost.require(flags[0]==1 and flags[1] in (0,1) and flags[2:]==b'\1'+bytes(7),
                          'Formato de tarea · '+member)
            children=struct.unpack_from('<I',raw,end+11)[0]
            if children:
                frost.require(raw[end+15]==1 and raw.startswith((b'BTTask',b'FrostpunkBTTask'),end+16),
                              'Inicio de hijos · '+member)
                stack.append([path,1,children])
            while stack and stack[-1][1]>stack[-1][2]:stack.pop()
            name=cls.decode().removeprefix('Frostpunk').removeprefix('BTTask')
            paths.append([path,name,title,uid,at,str(children)])
        frost.require(paths and not stack,'Tareas incompletas · '+member)
        for path,name,title,uid,at,children in paths:
            label=path+' · '+name
            edge(r,'Árbol de tareas',label,(title+' · ' if title else '')+uid+' · +'+str(at)+' · Hijos '+children)
        count+=len(paths)
        for i in range(24,len(raw)-15):
            target=ids.get(raw[i:i+16])
            if not target or target==template:continue
            edge(r,'Coincidencia BT','+'+str(i)+' · '+rows[target]['name'],target)
            edge(rows[target],'Coincidencia BT',r['name']+' · +'+str(i),template)
    frost.require((count,len(classes))==(5184,101),'Inventario de árboles BT incompleto')
    print(count,'tareas en',len(classes),'clases BT')
