import struct

import frost

import profiles



CURRENT = '1.6.1'

import society

import dilemmas

from tables import check, string, u

NUM = {'uint':'I','byte':'B','ushort':'H','short':'h','signed char':'b'}

def primitive(kind):
    if kind=='enum:eIntensityFunction':
        return 'uint'
    if kind.startswith('enum:'):
        return 'int'
    if kind.startswith('enum8:'):
        return 'byte'
    return kind

BASIC = {'bool','int','name','float','vector','id'}

class Codec:
    def __init__(self, schema, version=CURRENT):
        check(version in (CURRENT,),'versión')
        self.version = version
        self.cache = {}
        self.schema = schema
        self.used = set()
        self.trace = []
        self.links = {}
        self.guids = {}
        self.legacy = False
        self.poly = set()

    def fields(self,cls):
        if cls in self.cache:
            return self.cache[cls]
        check(cls in self.schema,'tipo '+cls)
        self.used.add(cls)
        x = self.schema[cls]
        base = x['base']
        result = list(self.fields(base)) if base in self.schema else []
        for name,kind,*_ in x['fields']:
            check(name and name not in dict(result),f'campo repetido {cls} {name}')
            if self.version!=CURRENT and cls in ('AchievementDefinitionEntry','DLCDefinitionEntry','FrostpunkGameConfig') and kind.startswith('#9:'):
                kind = '#8:'+kind[3:]
            result.append((name,kind))
        self.cache[cls] = result
        return result

    def parse(self,data,cls):
        self.legacy = cls=='FrostpunkDilemmasConfig'
        q = Decoder(data)
        q.codec = self
        self.trace.clear()
        self.links.clear()
        self.guids.clear()
        obj = q.get(cls)
        q.end()
        return obj

    def encode(self,kind,value,depth=0):
        check(depth<100,'profundidad')
        def put(k,x):
            return self.encode(k,x,depth+1)
        if depth==0:
            self.legacy = kind=='FrostpunkDilemmasConfig'
        if kind.startswith('@'):
            kind = 'id'
        kind = primitive(kind)
        if self.legacy and kind=='name' and value is not None:
            return b'\1'+dilemmas.name_bytes(value)+b'\0'
        if kind in BASIC:
            return society.encode(kind,value)
        if kind=='UniString':
            check('\0' not in value,kind)
            return value.encode('utf-16le')+b'\0\0'
        if kind in NUM:
            return struct.pack('<'+NUM[kind],value)
        if kind[0] in '+?':
            check(kind[0]=='?' or value is not None,kind)
            if kind=='?name' and value is not None:
                return b'\1'+put('name',value['present'])
            return b'\0' if value is None else b'\1'+put(kind[1:],value)
        if kind.startswith('*'):
            check(len(value)<=65535,'contador')
            return u(len(value))+b''.join(put(kind[1:],x) for x in value)
        if kind.startswith(('#','2:')):
            count,k = kind.strip('#').split(':',1)
            check(len(value)==int(count),kind)
            return (u(len(value)) if kind.startswith('#') else b'')+b''.join(put(k,x) for x in value)
        if kind.startswith('pair:'):
            check(len(value)==2,kind)
            return b''.join(put(k,x) for k,x in zip(kind[5:].split('|'),value))
        lead = b''
        if kind.startswith(('!','~')):
            if value is None:
                return b'\0'
            short = kind.startswith('~')
            check(kind[1:] in profiles.hierarchy(self.schema,value['$type']),'clase incompatible')
            kind = value['$type']
            lead = (bytes([len(kind)])+kind.encode('ascii')) if short else string(kind)
        check(value['$type']==kind,kind)
        return lead+b''.join(put(k,value[key]) for key,k in self.fields(kind))

class Decoder(dilemmas.Reader):
    def string(self):
        return super().string() if self.codec.legacy else society.Reader.string(self)

    def get(self,kind,depth=0):
        check(depth<100,'profundidad')
        start = self.pos
        def get(k):
            return self.get(k,depth+1)
        if kind.startswith('@'):
            self.codec.links[start] = kind[1:]
            kind = 'id'
        elif kind=='id':
            self.codec.guids[start] = None
        kind = primitive(kind)
        if kind in BASIC:
            return society.Decoder.get(self,kind)
        if kind in NUM:
            fmt = '<'+NUM[kind]
            return struct.unpack(fmt,self.take(struct.calcsize(fmt)))[0]
        if kind=='UniString':
            while self.take(2)!=b'\0\0':
                check(self.pos-start<=8192,kind)
            return self.data[start:self.pos-2].decode('utf-16le')
        if kind.startswith(('+','?')):
            if not get('bool'):
                check(kind[0]=='?',kind)
                return None
            if kind=='?name':
                return {'present':get('name')}
            return get(kind[1:])
        if kind.startswith('*'):
            return [get(kind[1:]) for _ in self.count(65535)]
        if kind.startswith(('#','2:')):
            count,k = kind.strip('#').split(':',1)
            if kind.startswith('#'):
                check(get('uint')==int(count),kind)
            return [get(k) for _ in range(int(count))]
        if kind.startswith('pair:'):
            return [get(k) for k in kind[5:].split('|')]
        if kind.startswith(('!','~')):
            base = kind[1:]
            kind = (self.take(get('byte')).decode('ascii') or None) if kind[0]=='~' else self.string()
            if kind:
                check(base in profiles.hierarchy(self.codec.schema,kind),f'{kind} incompatible con {base}')
                self.codec.poly.add((base,kind))
            if kind is None:
                return None
        obj = {'$type':kind,'$at':start}
        for key,k in self.codec.fields(kind):
            self.codec.trace.append((self.pos,kind,key,k))
            obj[key] = get(k)
        obj['$end'] = self.pos
        return obj

def walk(obj):
    if isinstance(obj,dict) and '$type' in obj:
        yield obj
        for x in obj.values():
            yield from walk(x)
    elif isinstance(obj,list):
        for x in obj:
            yield from walk(x)

def verify(schema,row,k,version):
    check(row['src']=='configs/frostpunk'+k+'config.bin' and
          (row['version'] or CURRENT)==version,'fuente incorrecta')
    raw = frost.load(row)
    cls = schema['roots'][k]
    codec = Codec(schema['classes'],version)
    model = codec.parse(raw,cls)
    rebuilt = codec.encode(cls,model)
    codec.rebuilt_sha = frost.digest(rebuilt)
    check(rebuilt==raw and codec.rebuilt_sha==row['sha'],'diferencia '+row['id'])
    return codec,model,raw

def read_schema():
    return frost.layout()
