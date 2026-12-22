"""Language and template catalog writers for the Frost162 generator."""
import struct

from resource_names import template_layout
from tables import Reader, check, ident, seq, u


def parse_lang(data):
    q = Reader(data)
    check(q.take(4) == u(len(data)-4), "tamaño de idioma")
    rows = []
    for _ in q.count(min(100000, (len(data)-8)//4)):
        at = q.pos
        key = q.take(int.from_bytes(q.take(2), "little"))
        text = q.take(2 * int.from_bytes(q.take(2), "little")).decode("utf-16le")
        rows.append((at, key, text))
    q.end()
    return rows


def encode_lang(rows):
    out = bytearray(u(len(rows)))
    for _, key, text in rows:
        raw = text.encode("utf-16le")
        out.extend(len(key).to_bytes(2, "little") + key)
        out.extend((len(raw)//2).to_bytes(2, "little") + raw)
    return u(len(out)) + out


def parse_catalog(data):
    try:
        index, offsets, start, folders = template_layout(data)
    except (struct.error, KeyError, RuntimeError) as err:
        raise ValueError("catálogo incompleto o clave desconocida") from err
    entries = [dict(offset=offsets[k], **v) for k, v in index.items()]
    q = Reader(data, start)

    def folder(depth):
        check(depth < 128, "profundidad")
        at = q.pos
        size = int.from_bytes(q.take(4), "little")
        name = q.take(size)
        check(name.endswith(b"\0"), at)
        keys = [q.take(16).hex() for _ in q.count(len(data)//16)]
        children = [folder(depth+1) for _ in q.count(len(data)//9)]
        return dict(offset=at, name=name[:-1].decode(), keys=keys, children=children)
    root = folder(0)
    q.end()
    return dict(entries=entries, root=root, folders=sum(map(len, folders.values())))


def encode_catalog(catalog):
    def entry(e):
        return e["name"].encode() + b"\0" + ident(e["key"]) + u(e["kind"])

    def folder(f):
        name = f["name"].encode() + b"\0"
        return u(len(name)) + name + seq(f["keys"], ident) + seq(f["children"], folder)
    return u(0xc0deeeef) + seq(catalog["entries"], entry) + folder(catalog["root"])
