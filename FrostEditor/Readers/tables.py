import struct

import community_tech as tech

from frost import require as check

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

PARAMETERS = ("city", "world", "population", "weather")

BOOL = "BooleanOperationExpression"

SCENARIO = "FrostpunkCurrentScenarioParametersCheckExpression"

CHECKS = {"FrostpunkCurrentScenarioCheckExpression", "FrostpunkUnlockCheckExpression"}

def parse_tech(data, source="M"):
    # El lector previo delimita las entradas. Reconstruimos también pestañas y
    # listas de escenario cuyo orden original se perdía en el resumen.
    rows, groups = tech.parse(data, source)
    check(rows and not groups["extra_bytes"], "variante de tecnologías")
    q = Reader(data)

    def expr(depth=0):
        check(depth < 10, "profundidad de expresión")
        kind = q.string()
        if kind == BOOL:
            op = int.from_bytes(q.take(4), "little")
            return dict(kind=kind, op=op, children=[expr(depth+1) for _ in q.count(64)])
        if kind == SCENARIO:
            return dict(kind=kind, **{k: q.take(16).hex() for k in PARAMETERS})
        check(kind in CHECKS, f"expresión desconocida {kind}")
        return dict(kind=kind, id=q.take(16).hex(), flag=q.take(1)[0])

    tabs = []
    for _ in q.count(64):
        check(q.take(1) == b"\1", "pestaña nula")
        tabs.append(dict(name=q.string(), id=q.take(16).hex(), label=q.string(),
                         expressions=[expr() for _ in q.count(64)]))
    check(len(q.count(500)) == len(rows) and q.pos == rows[0]["at"], "inicio de tecnologías")
    check(len(tabs) == len(groups["tabs"]) and {t["id"]: t["name"] for t in tabs} == groups["tabs"],
          "pestañas discordantes")
    q.pos = groups["at"]
    pairs = [struct.unpack("<ff", q.take(8)) for _ in q.count(32)]
    scenarios = []
    for _ in q.count(64):
        check(q.take(1) == b"\1", "escenario nulo")
        scenarios.append(dict(name=q.string(), id=q.take(16).hex(),
                              ids=[q.take(16).hex() for _ in q.count(10000)]))
    textures = [(q.string(), *struct.unpack("<ii", q.take(8))) for _ in range(2)]
    q.end()
    return dict(tabs=tabs, entries=rows, pairs=pairs, scenarios=scenarios, textures=textures)

COSTS = {v: k.hex() for k, v in tech.COSTS.items()}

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
