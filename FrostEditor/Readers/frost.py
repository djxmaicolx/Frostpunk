"""Índice local de solo lectura para los códecs de FrostEditor. Perfil Steam macOS 1.6.1."""
from functools import lru_cache
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import struct
import zlib

from frostarchive import murmur2, read_index
from resource_names import CONFIGS, template_index

EXECUTABLE = '1c239d4a3c61ec97bac3f1e624cf9353d5a119e6e4f491ea5b0a39cb2c92ec7a'
INDICES = {
    'templates':'e3745cf6a8ddcb3572d3fd4851e042c51a1b88f2328f458a81383225b248d434',
    'scenes':'9030fc5e819e65784f84cd254733f57c1f2f68d00d37b3d8bda8c5601b139534',
    'common':'ab525e3d02bd8bbff5dbc0d77cdbea76f797f6319aba81250e6311bf6f884f9a',
    'textures-s3':'95c51889f3791c514b03158e158fb72aad6b6ad1d07c98014da7cd17c23fac86',
    'localizations':'3f328f81c46cb65eef9d736be1f1e786bc8028c1cd4914dbc24d019984b3b271',
}

DATA = {
    "common": "9fee9c207407c1d74e3c11bae7db49912030eabda76a12340f20e311ac05d743",
    "scenes": "dcb55f7da43deebefa79a6ef9795bacfc6c76d852f7d5b2a723ca4e0044620a9",
    "templates": "cfc2b88cf201721e7aea000c901f9e870bffd97822d120e10de0af45e3ae65b7",
    "localizations": "2deaf4eea8b25d968d30b8410fa74b8494a4ff308958ee616e5f5cf9efd68783",
    "textures-s3": "5558d48440b63f6899c1256516f9b054f307ba1ef6432f9704224537e3efe5dd"
}

def verify_data(pack):
    sha=hashlib.sha256()
    with (ARCHIVE.base/(pack+'.dat')).open('rb') as stream:
        for chunk in iter(lambda:stream.read(8*1024*1024),b''):
            sha.update(chunk)
    require(sha.hexdigest()==DATA[pack],'Paquete dañado o de otra versión · '+pack+'.dat')

def require(ok, message):
    if not ok:
        raise ValueError(message)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def identity(value):
    return digest(json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False).encode())

def key(name):
    return f'{murmur2(name.encode()):08x}'

@lru_cache(maxsize=1)
def layout():
    return json.loads(Path(__file__).with_name('Layout.json').read_bytes())

class Archive:
    def __init__(self):
        self.texture_hashes = {}

    @property
    def base(self):
        return Path(os.environ['FROSTPUNK_APP'])/'Contents/Resources'

    @lru_cache(maxsize=5)
    def entries(self, pack):
        idx = self.base/(pack+'.idx')
        require(pack in INDICES and digest(idx.read_bytes())==INDICES[pack],
                'Índice incompatible con Frostpunk 1.6.1 · '+pack)
        dat, entries = read_index(idx)
        result = {}
        for ident, (item,) in entries.items():
            stored, size, offset, flag = item
            require(flag == 1 and stored > 0 and size >= 0, 'Miembro inválido')
            result[f'{ident:08x}'] = item
        return result

    def unpack(self, pack, ident, limit=128*1024*1024):
        stored, size, offset, _ = self.entries(pack)[ident]
        require(max(stored,size) <= limit, 'Miembro demasiado grande · '+ident)
        with (self.base/(pack+'.dat')).open('rb') as stream:
            stream.seek(offset)
            data = stream.read(stored)
        # Algunos miembros no llevan el cierre gzip. El tamaño expandido figura en el índice.
        decoder = zlib.decompressobj(31)
        raw = decoder.decompress(data, size+1)
        require(len(data)==stored and len(raw)==size and not decoder.unused_data and not decoder.unconsumed_tail,
                'Datos incompletos · '+pack+'/'+ident)
        return raw

    def read(self, record, limit=128*1024*1024):
        raw = self.unpack(record['pack'], record['id'], limit)
        if record['pack']=='textures-s3':
            actual=digest(raw)
            require(self.texture_hashes.setdefault(record['id'],actual)==actual,'Textura modificada')
        else:
            require(digest(raw)==record['sha'], 'Recurso modificado · '+record['id'])
        return raw

ARCHIVE = Archive()

def load(record):
    return ARCHIVE.read(record,8*1024*1024)

def db_open():
    path = Path(os.environ['FROST_INDEX'])
    return sqlite3.connect(path.as_uri()+'?mode=ro&immutable=1', uri=True)

def row(pack, name):
    ident = key(name)
    return dict(pack=pack, id=ident, resolved=name, name=name, size=ARCHIVE.entries(pack)[ident][1], sha=digest(ARCHIVE.unpack(pack,ident)))

def configs(fields):
    return {k:row('common','configs/frostpunk'+k+'config.bin') for k in fields.split()}

def build_index(path):
    names = {}
    def add(name):
        name = name.lower().replace(chr(92),'/')
        names[key(name)] = name
    for field in CONFIGS:
        add('configs/frostpunk'+field+'config.bin')
    for name in ['templateinfo.bin','english.lang','spanish.lang','environment/terrain/substances/env_mud_004_col.texture',
                 'environment/terrain/substances/snow_flat_nor_shiny.texture','environment/terrain/substances/snow_col_dark.texture',
                 'environment/terrain/substances/moss/moss_full2_col.texture']:
        add(name)
    templates = template_index(ARCHIVE.unpack('templates',key('templateinfo.bin')))
    for item in templates.values():
        for folder in item.get('folders',[]):
            stem = '/'.join(folder.split('/')[1:]+[item['name']])
            add(stem+'.binarytemplate')
            if item['kind']==22:
                add(stem+'.hm.texture')
    db = sqlite3.connect(path)
    try:
        db.executescript("""
            CREATE TABLE resource(pack,id,name,sha,size,resolved,PRIMARY KEY(pack,id));
            CREATE VIEW asset AS SELECT * FROM resource;
            CREATE TABLE template(key PRIMARY KEY,name,kind,id UNIQUE,path);
            CREATE TABLE component(id,name,occurrences);
            CREATE INDEX component_name ON component(name);
        """)
        # La edición 1.6.1 declara una malla de tren sin miembro físico.
        missing = templates.pop(bytes.fromhex('05df432e5fea16bb5f46fd3ef76f2fe2'))
        db.execute('INSERT INTO template VALUES(?,?,?,NULL,NULL)',(missing['key'],missing['name'],missing['kind']))
        for pack in ('templates','scenes','common','localizations','textures-s3'):
            print('Leyendo '+pack, flush=True)
            verify_data(pack)
            records = []
            for ident, (_,size,_,_) in ARCHIVE.entries(pack).items():
                # Los DAT ya se verificaron. Diferir la expansión de texturas hasta su primer uso.
                if pack=='textures-s3' or (pack=='common' and size>8*1024*1024):
                    records.append((ident,None,size))
                    continue
                raw = ARCHIVE.unpack(pack,ident)
                if pack=='scenes' and raw[:4]==b'\x14\xeb\xe4\\':
                    stem = raw[21:raw.index(0,21)].decode()
                    for ext in ('binaryscene','gi','reslist','opt'):
                        add(stem+'.'+ext)
                if pack=='templates' and raw[:16] in templates:
                    t = templates[raw[:16]]
                    require(struct.unpack_from('<I',raw,16)[0]==t['kind'], 'Tipo de plantilla inválido')
                    db.execute('INSERT INTO template VALUES(?,?,?,?,?)',
                               (t['key'],t['name'],t['kind'],ident,names.get(ident)))
                    if t['kind']==1281:
                        for cls in set(re.findall(rb'\x01([A-Za-z0-9_]+ComponentTemplate)\x00',raw)):
                            db.execute('INSERT INTO component VALUES(?,?,?)',
                                       (ident,cls.decode(),raw.count(b'\1'+cls+b'\0')))
                records.append((ident,digest(raw),size))
            db.executemany('INSERT INTO resource VALUES(?,?,?,?,?,?)',
                           ((pack,i,names.get(i),sha,n,names.get(i)) for i,sha,n in records))
        require(db.execute('SELECT count(*) FROM template').fetchone()[0]==len(templates)+1,'Faltan plantillas')
        db.commit()
    finally:
        db.close()

class Textures(dict):
    """Resuelve cada ruta DDS en el momento de leer el material."""
    def __init__(self, rows):
        super().__init__()
        self.by_id = {r['id']: r for r in rows}

    def __missing__(self, name):
        record = dict(self.by_id[key(name)], resolved=name, name=name)
        self[name] = record
        return record

    def get(self, name, default=None):
        try:
            return self[name]
        except KeyError:
            return default

    def __contains__(self, name):
        return self.get(name) is not None
