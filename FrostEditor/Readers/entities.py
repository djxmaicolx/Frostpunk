import sqlite3

import atlas

import corpus

import tables

from tables import check

ROOTS = {0: ('EntityTemplate', 0xd49c007a), 2: ('FlagTemplate', 0x8e6b7409),
         5: ('CompoundTemplate', 0x91f48ade), 1281: ('FrostpunkEntityTemplate', 0x91f48ade)}

def inventory(db):
    db.row_factory = sqlite3.Row
    return [dict(x) for x in db.execute("""SELECT a.*, t.key, t.name label, t.kind, t.path source
        FROM template t JOIN asset a ON a.id=t.id AND a.pack='templates'
        WHERE t.kind IN (?,?,?,?) ORDER BY t.kind,t.id""", tuple(ROOTS))]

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
        check(guid == row['key'] and guid != corpus.ZERO, 'GUID de plantilla')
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
        check(model['guid'] != corpus.ZERO and all(model['body']['Components']), 'identidad o componente')
        return (tables.ident(model['guid']) + tables.u(kind) + tables.u(model['magic'])
                + self.encode(ROOTS[kind][0], model['body']))
