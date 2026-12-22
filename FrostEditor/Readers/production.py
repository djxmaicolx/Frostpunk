from contextlib import closing

import sqlite3

import blueprints as bp

import frost

import tables

from tables import check

COMPONENTS = dict(production="FrostpunkProductionComponentTemplate",
                  extraction="FrostpunkResourceExtractionComponentTemplate")

SOURCE = "FrostpunkResourceSourceComponentTemplate"

def read_component(data,cls):
    lead = tables.string(cls)
    check(data.count(lead) == 1, f"componente ambiguo {cls}")
    at = data.index(lead)
    q = bp.Reader(data,at+len(lead))
    row = q.get(cls)
    check(lead + bp.encode(cls,row) == data[at:q.pos], "intervalo de componente")
    return dict(**row, at=at, end=q.pos, sha=frost.digest(data[at:q.pos]))

def templates(idx):
    result = {}
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        for table,cls in COMPONENTS.items():
            rows = db.execute("""SELECT r.*,t.key,t.name AS title,t.kind,c.occurrences FROM component c
                JOIN resource r ON r.pack='templates' AND r.id=c.id JOIN template t ON r.id=t.id
                WHERE c.name=? ORDER BY t.key""",(cls,))
            for r in rows:
                data = frost.load(r)
                check(r["occurrences"] == 1 and r["kind"] == 1281, "plantilla fuera de perfil")
                comp = read_component(data,cls)
                check(comp["recipes"] and set(comp["recipes"]) <= idx[table].keys(), "enlace de plantilla")
                source = read_component(data,SOURCE) if tables.string(SOURCE) in data else None
                check(r["key"] not in result, "plantilla duplicada")
                result[r["key"]] = dict(id=r["key"], name=r["title"], member=r["id"], sha=r["sha"],
                                        table=table, component=comp, source=source)
    return result
