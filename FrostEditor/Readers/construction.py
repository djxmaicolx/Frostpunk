from collections import Counter, defaultdict

from contextlib import closing

import sqlite3

import buildings as b

import citizens

import difficulty

import economy

import frost

import missions

import scenarios

import society

import tables

from tables import check

CURRENT, VERSIONS = missions.CURRENT, missions.VERSIONS

COMMON = ("buildings", "scenarios", "messages", "difficulty", "economy")

EXTRA = ("technologies", "society", "unlocks", "placeactivity")

COSTS = ("construction", "activation", "repair", "upkeep")

def records(model, raw):
    pos = 0
    result = {}
    for field, codec in b.TABLES.items():
        start = pos
        value = model[field]
        rows = []
        if codec.startswith("*"):
            check(tables.u(len(value)) == raw[pos:pos+4], field)
            pos += 4
            for row in value:
                data = b.encode(codec[1:], row)
                end = pos+len(data)
                check(raw[pos:end] == data, f"intervalo de {field}")
                if isinstance(row, dict):
                    check(row["at"] == pos+int(codec.startswith("*+")) and row["end"] == end, field)
                    rows.append(dict(at=pos, end=end, sha=frost.digest(data),
                                     **{k: row[k] for k in row if k not in ("at", "end")}))
                else:
                    rows.append(dict(at=pos, end=end, id=row))
                pos = end
        else:
            data = b.encode(codec, value)
            check(raw[pos:pos+len(data)] == data, field)
            pos += len(data)
        result[field] = dict(at=start, end=pos, sha=frost.digest(raw[start:pos]),
                             value=rows if codec.startswith("*") else value)
    check(pos == len(raw), "fin de Buildings")
    return result

def read_templates():
    templates = {}
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        for field, cls in b.COMPONENTS.items():
            rows = db.execute("""SELECT r.*, t.key, t.name AS title, t.kind, c.occurrences FROM component c
                JOIN resource r ON r.pack='templates' AND r.id=c.id JOIN template t ON r.id=t.id
                WHERE c.name=? ORDER BY t.key""", (cls,))
            for r in rows:
                key = r["key"]
                check(r["kind"] == 1281 and r["occurrences"] == 1, "plantilla ambigua")
                if key not in templates:
                    templates[key] = dict(id=key, name=r["title"], member=r["id"], path=r["resolved"],
                                          sha=r["sha"], data=frost.load(r), components={})
                t = templates[key]
                check(t["member"] == r["id"] and t["data"][:16].hex() == key, "identidad de plantilla")
                obj = b.component(t["data"], cls)
                check(obj["id"] != b.ZERO and field not in t["components"], "identidad de componente")
                t["components"][field] = obj
        names = {r["key"]: dict(r) for r in db.execute("SELECT key,name,kind,id AS member FROM template")}
    for t in templates.values():
        data = t.pop("data")
        end = 0
        for obj in sorted(t["components"].values(), key=lambda x: x["at"]):
            check(end <= obj["at"] < obj["end"] <= len(data), "solapamiento")
            end = obj["end"]
            obj["sha"] = frost.digest(data[obj["at"]:end])
            for n in society.walk(obj):
                check(obj["at"] < n["at"] < n["end"] <= end and
                      b.encode("requirement", n) == data[n["at"]:n["end"]], "intervalo de requisito")
    return templates, names

def check_costs(obj, goods):
    for field in COSTS:
        for x in obj.get(field, []):
            check(x["resource"] in goods and x["amount"] > 0, f"coste de {field}")
    if obj.get("refund") is not None:
        check(0 <= obj["refund"] <= 1, "devolución local")

def overrides(sc, raw, templates, goods):
    result = {}
    for group in sc["overrides"]:
        replacements = {}
        for entry in group["entries"]:
            key = entry["template"]
            for obj in entry["components"]:
                if obj["kind"] not in (b.BUILDING, b.ECONOMICS):
                    continue
                field = "building" if obj["kind"] == b.BUILDING else "economics"
                check(key in templates and field in templates[key]["components"], "sustitución sin plantilla")
                check(scenarios.encode("component", obj) == raw[obj["at"]:obj["end"]], "intervalo de sustitución")
                if field == "economics":
                    check_costs(obj, goods)
                dest = replacements.setdefault(key, {})
                check(field not in dest, "sustitución repetida")
                dest[field] = dict(obj, sets=entry["sets"])
        result[group["id"]] = replacements
    return result

def validate_templates(templates, model, idx, raw, replacements):
    goods = idx["goods"]
    keys = idx["entries"].keys()
    check(keys <= templates.keys(), "construcción sin plantilla")
    categories = society.index(model["categories"])
    steps = set()
    counts = Counter()
    for k, t in templates.items():
        c = t["components"]
        if k in keys:
            check({"building", "economics"} <= c.keys() and t["path"].startswith("gameentities/"),
                  "componentes de construcción")
        if "building" in c:
            x = c["building"]
            check(set(x["categories"]) <= categories.keys(), "categoría de edificio")
            check(x["build_time"]["unit"] == x["remove_time"]["unit"] == 2, "unidad de construcción")
            check(x["build_time"]["value"] >= 0, "duración de construcción")
            counts["category_links"] += len(x["categories"])
            for other in x["conversions"]:
                if other == b.ZERO:
                    counts["null_conversions"] += 1
                else:
                    check(other in templates and "building" in templates[other]["components"], "conversión sin destino")
                    counts["conversions"] += 1
        if "economics" in c:
            check_costs(c["economics"], goods)
            for field in COSTS:
                counts[field] += len(c["economics"][field])
                if k in keys:
                    counts["menu_"+field] += len(c["economics"][field])
        if "generator" in c:
            x = c["generator"]
            check(x["duration"]["unit"] == 2 and x["duration"]["value"] > 0, "tiempo de obra")
            steps.add(x["step"])
            for target in (x["finished"], x["last"]):
                if target != b.ZERO:
                    check(target in c["building"]["conversions"], "fase sin conversión")
        if "heater" in c:
            for level in c["heater"]["levels"]:
                check_costs(dict(upkeep=level["upkeep"]), goods)
                counts["heat_levels"] += 1
                counts["heat_upkeep"] += len(level["upkeep"])
        counts.update(c.keys())
    # Resolver cada referencia con la tabla de su clase.
    social = society.parse(raw["society"])
    targets = dict(technology=society.index(tables.parse_tech(raw["technologies"], "M")["entries"]),
                   law=society.index(social["laws"]), category=categories, building=templates,
                   policy=society.index(p for i in social["issues"] for p in i["policies"]),
                   scenario=idx["scenarios"])
    nodes = list(society.walk(templates))+list(society.walk(model))
    for group in replacements.values():
        for fields in group.values():
            if "building" in fields:
                check(set(fields["building"]["categories"]) <= categories.keys(), "categoría de sustitución")
            for row in fields.values():
                nodes.extend(n for n in society.walk(row) if n["kind"].endswith("Requirement"))
    unlocks = {n["unlock"] for n in nodes if "unlock" in n}
    absent = {k for k in unlocks if tables.ident(k) not in raw["unlocks"]}
    targets["unlock"] = missions.named_ids(raw["unlocks"], unlocks-absent)
    missing = []
    for n in nodes:
        if "operator" in n:
            op = n["operator"]
            check(op in (0, 1, 2) and (op != 2 or len(n["children"]) == 1), "operador o aridad")
        for field, table in targets.items():
            if field not in n:
                continue
            if field == "unlock" and n[field] in absent:
                owner, = [t for t in templates.values() if any(item is n for item in society.walk(t))]
                check(owner["id"] not in keys, "desbloqueo ausente en catálogo")
                missing.append(dict(id=n[field], at=n["at"], template=owner["id"], member=owner["member"]))
            else:
                check(n[field] in table, f"requisito sin destino {field} {n[field]}")
    names = {k: {n[k]: table[n[k]]["name"] for n in nodes if k in n and n[k] in table}
             for k, table in targets.items()}
    names["step"] = {k: v["name"] for k, v in missions.named_ids(raw["placeactivity"], steps).items()}
    counts["requirements"] = len(nodes)
    return counts, names, missing

def generator_changes(diff, entries):
    levels = []
    changes = defaultdict(dict)
    for setting, level in difficulty.levels(diff):
        if setting["name"] == "Generator":
            levels.append(level["name"])
        for n in level["modifications"]:
            if difficulty.CLASSES[n["kind"]] != "GeneratorConstructionTime":
                continue
            check(setting["name"] == "Generator" and n["required"] == n["excluded"] == b.ZERO,
                  "ajuste de obra condicionado")
            for k in n["templates"]:
                check(k in entries and level["name"] not in changes[k], "destino de obra")
                check(n["duration"]["unit"] == 2 or n["duration"]["add"] == 0, "unidad del ajuste")
                changes[k][level["name"]] = dict(at=n["at"], **n["duration"])
    return levels, dict(changes)

def decode(version, inputs):
    current = version == CURRENT
    raw = {k: frost.load(v) for k, v in inputs.items()}
    model = b.parse(raw["buildings"])
    rebuilt = b.serialize(model)
    check(rebuilt == raw["buildings"], f"reconstrucción distinta {version}")
    sc = scenarios.parse(raw["scenarios"])
    config = economy.parse(raw["economy"])
    idx = scenarios.indexes(sc)
    idx.update(tabs=society.index(model["tabs"]), categories=society.index(model["categories"]),
               entries={x["template"]: x for x in model["entries"]}, goods=society.index(config["goods"]),
               settings=config["settings"])
    key = model["message"]
    lead = tables.string("FrostpunkConfirmationMessageEntry")+tables.string("BuildingsLimitReached")
    check(raw["messages"].count(lead+tables.ident(key)) == 1, "mensaje de límite")
    msg = dict(name="BuildingsLimitReached", id=key, at=raw["messages"].index(lead+tables.ident(key)))
    for node in society.walk(model):
        check(b.encode("requirement", node) == rebuilt[node["at"]:node["end"]], "intervalo de transporte")
    for link in model["links"]:
        check({link["first"], link["second"]} <= idx["entries"].keys(), "extremos de conector")
    gaps = []
    for row in sc["scenarios"]:
        check(len(row["buildings"]) <= 1, "selección múltiple de edificios")
        if current:
            check(row["overrides"] == b.ZERO or row["overrides"] in idx["overrides"], "grupo de sustituciones")
        for k in row["buildings"]:
            if k not in idx["buildings"]:
                check(row["name"] in missions.GAPS.get(version, {}), "grupo ausente")
                gaps.append(dict(scenario=row["name"], id=k))
    locks = [k for group in sc["buildings"] for k in group["locked"]]
    levels, changes = generator_changes(difficulty.parse(raw["difficulty"]), idx["entries"])
    counts = Counter({k: len(v) for k, v in model.items() if isinstance(v, list)})
    counts.update(enabled=sum(x["enabled"] for x in model["entries"]), locks=len(locks), gaps=len(gaps),
                  generator_changes=sum(map(len, changes.values())),
                  null_connectors=sum(k == b.ZERO for x in model["links"] for k in x["connectors"]))
    if current:
        templates, names = read_templates()
        idx["templates"] = templates
        connector_ids = {k for x in model["links"] for k in x["connectors"] if k != b.ZERO}
        marker = model["settings"]["marker"]
        check(all(k in names and names[k]["kind"] == 5 for k in connector_ids), "plantilla de conector")
        check(marker in names and names[marker]["kind"] == 1, "marcador")
        check(all(k in names and names[k]["kind"] in (5, 1281) for k in locks), "bloqueo sin plantilla")
        check(all("generator" in templates[k]["components"] for k in changes), "ajuste sin componente de obra")
        repl = overrides(sc, raw["scenarios"], templates, idx["goods"])
        extra, targets, missing = validate_templates(templates, model, idx, raw, repl)
        counts.update(extra)
        counts["overrides"] = sum(len(o) for group in repl.values() for o in group.values())
        counts["menu_conversions"] = sum(k != b.ZERO for key in idx["entries"]
                                         for k in templates[key]["components"]["building"]["conversions"])
        counts["graphics"] = sum(t["path"].startswith("graphics/") for t in templates.values())
        idx["names"] = {k: names[k] for k in sorted(connector_ids | {marker} | set(locks))}
    else:
        templates, repl, targets, missing = None, None, None, None
    info = {k: dict(resource=x["pack"]+"/"+x["id"], size=x["size"], sha=x["sha"]) for k,x in inputs.items()}
    info["buildings"]["rebuilt"] = frost.digest(rebuilt)
    report = dict(inputs=info, records=records(model, rebuilt), counts=counts, message=msg,
                  levels=levels, changes=changes, templates=templates, names=idx.get("names"),
                  targets=targets, unresolved_unlocks=missing, overrides=repl, gaps=gaps,
                  locks=[dict(name=x["name"], id=x["id"], locked=x["locked"]) for x in sc["buildings"]])
    return model, idx, report

def resources():
    return {CURRENT:frost.configs('buildings scenarios messages difficulty economy technologies society unlocks placeactivity')}
