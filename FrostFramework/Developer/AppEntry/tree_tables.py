import struct
from integration import require as check
def u(n):
    return struct.pack("<I", n)


def i(n):
    return struct.pack("<i", n)


def seq(items, encode):
    return u(len(items)) + b"".join(map(encode, items))


def ident(key):
    raw = bytes.fromhex(key)
    check(len(raw) == 16, "clave de 16 bytes")
    return raw


def string(value):
    if value is None:
        return b"\0"
    check("\0" not in value, "NUL interior")
    return b"\1" + value.encode() + b"\0"


class Reader:
    def __init__(self, data, pos=0):
        self.data = data
        self.pos = pos

    def take(self, n):
        p = self.pos
        check(0 <= n <= len(self.data)-p, f"lectura truncada en {p}")
        self.pos += n
        return self.data[p:self.pos]

    def count(self, limit):
        n = int.from_bytes(self.take(4), "little")
        check(n <= limit, f"contador {n} en {self.pos-4}")
        return range(n)

    def string(self):
        flag = self.take(1)
        if flag == b"\0":
            return None
        check(flag == b"\1", self.pos)
        end = self.data.index(0, self.pos, self.pos+4097)
        return self.take(end+1-self.pos)[:-1].decode()

    def end(self):
        check(self.pos == len(self.data), f"bytes restantes en {self.pos}")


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


PARAMETERS = ("city", "world", "population", "weather")
BOOL = "BooleanOperationExpression"
SCENARIO = "FrostpunkCurrentScenarioParametersCheckExpression"
CHECKS = {"FrostpunkCurrentScenarioCheckExpression", "FrostpunkUnlockCheckExpression"}


COSTS={'Wood': '6605a1a77594c3b80a43e62770eb2342', 'Steel': 'd3f79d03a4ed94918c4bfae90690ba67', 'SteamCore': 'd4d223367a2042b44d465141b7c4472b'}

def parse_tech(data):
    q=Reader(data)
    def key():
        return q.take(16).hex()
    def number():
        return struct.unpack('<i',q.take(4))[0]
    def byte():
        return q.take(1)[0]
    def pair():
        return [number(),number()]
    def real():
        return struct.unpack('<f',q.take(4))[0]

    def expr(depth=0):
        check(depth<10,'TREE_EXPRESSION_DEPTH')
        k=q.string()
        if k==BOOL:
            return dict(kind=k,op=number(),children=[expr(depth+1) for _ in q.count(64)])
        if k==SCENARIO:
            return dict(kind=k,**{field:key() for field in PARAMETERS})
        check(k in CHECKS,'TREE_EXPRESSION')
        return dict(kind=k,id=key(),flag=byte())

    def requirement(depth=0):
        check(depth<10,'TREE_REQUIREMENT_DEPTH')
        k=q.string()
        check(q.take(17)==bytes(17),'TREE_REQUIREMENT_HEADER')
        if k=='FrostpunkCompositeRequirement':
            return dict(kind=k,op=number(),children=[requirement(depth+1) for _ in q.count(64)])
        check(k in ('FrostpunkTechnologyRequirement','FrostpunkUnlockRequirement','FrostpunkPolicyRequirement'),
              'TREE_REQUIREMENT_TYPE')
        return dict(kind=k,id=key())

    tabs=[]
    for _ in q.count(64):
        check(byte()==1,'TREE_TAB')
        tabs.append(dict(name=q.string(),id=key(),label=q.string(),expressions=[expr() for _ in q.count(64)]))
    materials={v:k for k,v in COSTS.items()}
    entries=[]
    for _ in q.count(500):
        check(q.string()=='FrostpunkTechnologyEntry','TREE_ENTRY')
        item=dict(name=q.string(),id=key(),state=byte())
        for field in ('needs','conditions'):
            item[field]=[requirement() for _ in q.count(64)]
        item.update(texts=[q.string() for _ in range(3)],icon=pair(),cell=pair(),tab=key())
        item['cost']=[]
        for _ in q.count(16):
            resource=key()
            item['cost'].append([materials.get(resource,resource),number()])
        item.update(hours=real(),mode=number(),global_ids=[key() for _ in q.count(500)])
        for field in ('places','other'):
            item[field]=[[key(),key()] for _ in q.count(500)]
        item.update(group=number(),tag=q.string(),end_fields=pair()+[byte()])
        entries.append(item)
    pairs=[[real(),real()] for _ in q.count(32)]
    scenarios=[]
    for _ in q.count(64):
        check(byte()==1,'TREE_SET')
        scenarios.append(dict(name=q.string(),id=key(),ids=[key() for _ in q.count(10000)]))
    textures=[[q.string(),*pair()] for _ in range(2)]
    q.end()
    return dict(tabs=tabs,entries=entries,pairs=pairs,scenarios=scenarios,textures=textures)


def encode_tech(table):
    def expr(x):
        kind = x["kind"]
        if kind == BOOL:
            return string(kind) + u(x["op"]) + seq(x["children"], expr)
        if kind == SCENARIO:
            return string(kind) + b"".join(ident(x[k]) for k in PARAMETERS)
        check(kind in CHECKS, kind)
        return string(kind) + ident(x["id"]) + bytes([x["flag"]])

    def tab(t):
        return b"\1" + string(t["name"]) + ident(t["id"]) + string(t["label"]) + seq(t["expressions"], expr)

    def requirement(x):
        head = string(x["kind"]) + bytes(17)
        if x["kind"] == "FrostpunkCompositeRequirement":
            return head + i(x["op"]) + seq(x["children"], requirement)
        return head + ident(x["id"])

    def entry(r):
        out = string("FrostpunkTechnologyEntry") + string(r["name"]) + ident(r["id"]) + bytes([r["state"]])
        out += seq(r["needs"], requirement) + seq(r["conditions"], requirement)
        out += b"".join(map(string, r["texts"])) + struct.pack("<4i", *r["icon"], *r["cell"]) + ident(r["tab"])
        out += seq(r["cost"], lambda item: ident(COSTS.get(item[0], item[0])) + i(item[1]))
        out += struct.pack("<fi", r["hours"], r["mode"]) + seq(r["global_ids"], ident)
        for key in ("places", "other"):
            out += seq(r[key], lambda pair: ident(pair[0]) + ident(pair[1]))
        return out + i(r["group"]) + string(r["tag"]) + struct.pack("<iiB", *r["end_fields"])

    def scenario(s):
        return b"\1" + string(s["name"]) + ident(s["id"]) + seq(s["ids"], ident)

    return (seq(table["tabs"], tab) + seq(table["entries"], entry)
            + seq(table["pairs"], lambda p: struct.pack("<ff", *p)) + seq(table["scenarios"], scenario)
            + b"".join(string(name) + i(x) + i(y) for name, x, y in table["textures"]))


