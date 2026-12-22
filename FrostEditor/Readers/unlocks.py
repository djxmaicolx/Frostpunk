"""FrostSerializer F4. Tabla de FrostpunkUnlockEntry en orden de archivo."""
import society
from tables import Reader, check, ident, seq, string


def validate(model):
    rows = model["entries"]
    check(0 < len(rows) <= society.LIMIT, "contador de desbloqueos")
    for x in rows:
        check(isinstance(x["id"], str) and len(x["id"]) == 32 and
              ident(x["id"]).hex() == x["id"], "GUID no canónico")
        for field in ("name", "display"):
            value = x[field]
            if field == "display" and value is None:
                continue
            check(isinstance(value, str) and len(value.encode()) <= 4096 and "\0" not in value,
                  f"cadena inválida en {field}")
        check(x["name"], "nombre ausente")
    society.index(rows)
    return model


def parse(data):
    q = Reader(data)
    rows = []
    for _ in q.count(society.LIMIT):
        check(q.take(1) == b"\1", f"entrada ausente en {q.pos-1}")
        at = q.pos
        name = q.string()
        key_at = q.pos
        key = q.take(16).hex()
        display = q.string()
        rows.append(dict(name=name, id=key, display=display, at=at, id_at=key_at, end=q.pos))
    q.end()
    return validate(dict(entries=rows))


def encode(row):
    return string(row["name"]) + ident(row["id"]) + string(row["display"])


def serialize(model):
    return seq(validate(model)["entries"], lambda x: b"\1" + encode(x))
