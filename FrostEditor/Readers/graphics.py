import entities

import frostarchive

import scene_profile as profile

from tables import Reader, check, ident, u

def inventory(f1):
    return f1.execute("""select a.*,t.key,t.kind,t.name label from template t
        join asset a on a.pack='templates' and a.id=t.id order by t.kind,t.id""")

def decode_template(raw,row,codec):
    """Lectura dirigida, también para consultas espaciales sin reserialización."""
    kind = row['kind']
    root,magic = profile.TEMPLATES[kind]
    header = ident(row['key'])+u(kind)+u(magic)
    check(raw.startswith(header),'identidad '+row['id'])
    codec.trace.clear()
    codec.guids.clear()
    codec.links.clear()
    q = entities.Decoder(raw)
    q.codec = codec
    q.take(len(header))
    body = q.get(root)
    if kind!=1:
        q.end()
    return body
