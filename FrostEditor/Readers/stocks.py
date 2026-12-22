from collections import Counter, defaultdict

from contextlib import closing

import math

import sqlite3

import balance

import blueprints

import difficulty

import economy

import frost

import missions

import production

import scenarios

import society

import tables

from tables import check

CURRENT, VERSIONS = missions.CURRENT, missions.VERSIONS

START = "Economy_StartingResources"

ZERO = scenarios.ZERO

DEPOT_MOD = "8be29acc34f4daa99445d754044a55ba"

def records(model, raw):
    pos = 0
    result = {}
    for table, codec in economy.SCHEMAS["economy"].items():
        value = model[table]
        if not codec.startswith("*"):
            data = economy.encode(codec, value)
            check(data == raw[pos:pos+len(data)], table)
            result[table] = dict(at=pos, end=pos+len(data), sha=frost.digest(data), values=value)
            pos += len(data)
            continue
        check(tables.u(len(value)) == raw[pos:pos+4], table)
        pos += 4
        rows = []
        for x in value:
            end = x["end"]
            data = economy.encode(codec[1:], x)
            check(x["at"] == pos+1 and data == raw[pos:end], f"intervalo de {table}")
            nodes = []
            for n in society.walk(x):
                check(pos < n["at"] < n["end"] <= end and
                      scenarios.encode("requirement", n) == raw[n["at"]:n["end"]], "intervalo de requisito")
                nodes.append(dict(kind=n["kind"], at=n["at"], end=n["end"]))
            rows.append(dict(name=x["name"], id=x["id"], at=pos, end=end, sha=frost.digest(data),
                             id_at=x["at"]+len(tables.string(x["name"])), nodes=nodes))
            pos = end
        result[table] = rows
    check(pos == len(raw), "fin de Economy")
    return result

def requirements(model, raw, idx):
    nodes = list(society.walk(model))
    targets = dict(technology=idx["tech"], scenario=idx["scenarios"],
                   law=society.index(society.parse(raw["society"])["laws"]),
                   unlock=missions.named_ids(raw["unlocks"], {n["unlock"] for n in nodes if "unlock" in n}))
    key = model["generator"]["off_error"]
    result = [dict(table="gameerrors", **missions.named_ids(raw["gameerrors"], {key})[key])]
    for n in nodes:
        check(n["error"] == ZERO, "error de requisito sin clasificar")
        for field, table in targets.items():
            if field in n:
                check(n[field] in table, f"requisito sin destino {n['at']}")
                row = table[n[field]]
                result.append(dict(table=field, at=n["at"], name=row["name"], id=row["id"]))
    return result

def upgrade(data, tech, goods):
    # Dos intervalos de Modifiers 1.6.1, sin atribuir estructura a los campos intermedios.
    lead = tables.string("FrostpunkPlaceModifier") + tables.ident(DEPOT_MOD)
    check(data.count(lead) == 1 and data.index(lead) == 179053, "cabecera de mejora")
    q = economy.Reader(data, 179053 + len(lead))
    name = q.string()
    check(name == "UPGRADE: Resource Depot" and q.pos == 179118, "nombre de mejora")
    at = 179262
    q = difficulty.Reader(data, at)
    values = q.get("*resource")
    check(q.pos == 179458 and difficulty.encode("*resource", values) == data[at:q.pos], "vector de capacidad")
    changes = {x["resource"]: x["change"] for x in values}
    check(len(changes) == len(values) and changes.keys() <= goods.keys(), "recursos de mejora")
    links = [dict(name=t["name"], id=t["id"], template=k)
             for t in tech.values() for k, mod in t["places"] if mod == DEPOT_MOD]
    check(links, "mejora sin tecnología")
    return dict(name=name, id=DEPOT_MOD, header=[179053, 179118], at=at, end=q.pos,
                sha=frost.digest(data[at:q.pos]), changes=changes, links=links)

def components(cls, keys=None):
    lead = tables.string(cls)
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        rows = db.execute("""SELECT r.*, t.key, t.name AS title, t.kind, c.occurrences FROM component c
            JOIN resource r ON r.pack='templates' AND r.id=c.id JOIN template t ON r.id=t.id
            WHERE c.name=? ORDER BY t.key""", (cls,))
        for r in rows:
            if keys is not None and r["key"] not in keys:
                continue
            data = frost.load(r)
            check(r["kind"] == 1281 and r["occurrences"] == data.count(lead) == 1, "plantilla ambigua")
            at = data.index(lead)
            q = economy.Reader(data, at+len(lead))
            obj = q.get(cls)
            check(lead + economy.encode(cls, obj) == data[at:q.pos], "intervalo de componente")
            yield dict(name=r["title"], id=r["key"], member=r["id"], path=r["resolved"], sha=r["sha"],
                       at=at, end=q.pos, component=obj.get("component", obj.get("id")),
                       component_sha=frost.digest(data[at:q.pos])), obj

def gathering(goods, refs):
    changes = defaultdict(list)
    for k, groups in refs.items():
        for m in groups.get("difficulty", []):
            if m["type"] == "ResourceGathering":
                changes[m["target"]].append((k, m))
    result = {}
    for entry, obj in components("FrostpunkResourceGatheringComponentTemplate", changes):
        key = entry["id"]
        rates = {}
        for rate in obj["rates"]:
            k = rate["resource"]
            check(k in goods and k not in rates and rate["rate"]["unit"] == 2, "tasa de recogida")
            rates[k] = dict(name=goods[k]["name"], **rate, modified={})
        for k, m in changes[key]:
            check(k in rates and m["level"] not in rates[k]["modified"], "ajuste de recogida ambiguo")
            check(m["required"] == m["excluded"] == ZERO and m["change"]["unit"] == 2, "ajuste condicionado")
            rates[k]["modified"][m["level"]] = balance.apply(rates[k]["rate"]["value"], m["change"])
        result[key] = dict(entry, rates=list(rates.values()))
    check(result.keys() == changes.keys(), "plantilla de recogida ausente")
    return result

def depots(goods, mod):
    result = {}
    for entry, obj in components(economy.DEPOT):
        links = [t for t in mod["links"] if t["template"] == entry["id"]]
        options = []
        seen = set()
        for item in obj["designations"]:
            k, base = item["resource"], item["amount"]
            check(k in goods and k not in seen and base > 0, "designación")
            seen.add(k)
            upgraded = None
            if links:
                check(k in mod["changes"], "designación sin mejora")
                upgraded = int(balance.apply(base, mod["changes"][k]))
            options.append(dict(name=goods[k]["name"], **item, upgraded=upgraded))
        check(options and entry["id"] not in result, "depósito vacío o repetido")
        result[entry["id"]] = dict(entry, options=options, technologies=links)
    check({t["template"] for t in mod["links"]} <= result.keys(), "plantilla de mejora")
    return result

def connections(model, idx, diff, current):
    refs = {k: defaultdict(list) for k in idx["goods"]}

    def add(group, key, row, **values):
        check(key in refs, f"recurso sin resolver {group} {key}")
        refs[key][group].append(dict(name=row["name"], id=row["id"], **values))

    for table in ("resources", "capacities", "randomization", "debug"):
        for row in idx[table].values():
            for field in ("amounts", "resources", "bonus"):
                for item in row.get(field, []):
                    add(table, item["resource"], row, field=field, amount=item["amount"])
    for row in model["steam"]:
        for item in row["cost"]:
            add("activation", item["resource"], row, amount=item["amount"])
    for setting, level in difficulty.levels(diff):
        for m in level["modifications"]:
            kind = difficulty.CLASSES[m["kind"]]
            for field in ("rates", "resources", "bonus"):
                for item in m.get(field, []):
                    target = balance.TARGETS[kind]
                    if target != "templates":
                        check(m["target"] in idx[target], "destino de Difficulty")
                    add("difficulty", item["resource"], setting, level=level["name"], at=m["at"],
                        target=m["target"], required=m["required"], excluded=m["excluded"],
                        type=kind, field=field, change=item.get("change", item.get("rate")))
    for row in idx["production"].values():
        for item in row["cost"]:
            add("costs", item["resource"], row, amount=item["amount"])
        for i, item in enumerate(row["products"]):
            if "resource" in item:
                key = item["resource"]
            elif "quality" in item:
                key = model["special"]["food_rations"]
            elif "template" in item and current:
                template = idx["templates"].get(item["template"])
                check(template and template["source"], "producto recogible sin fuente")
                key = template["source"]["resource"]
            else:
                continue
            add("products", key, row, product=i, type=item["kind"], steps=item["steps"], amount=item["amount"])
    for t in idx["templates"].values():
        if t["source"]:
            add("sources", t["source"]["resource"], t, recipes=t["component"]["recipes"],
                member=t["member"], sha=t["sha"], at=t["source"]["at"], end=t["source"]["end"])
    return refs

def threshold(cap, factor):
    return math.ceil(balance.f32(balance.f32(cap) * balance.f32(factor)))

def scenario_view(row, model, idx, diff, levels):
    missing = {}
    groups = {}
    for table in ("resources", "capacities"):
        ids = row[table]
        check(len(ids) <= 1, "selección múltiple sin resolver")
        groups[table] = idx[table].get(ids[0]) if ids else None
        if ids and not groups[table]:
            missing[table] = ids[0]
    stock, caps = groups["resources"], groups["capacities"]
    limits = {x["resource"]: x["amount"] for x in caps["amounts"]} if caps else {}
    inventory = []
    for k, g in idx["goods"].items():
        cap = None if "capacities" in missing else limits.get(k, g["cap"])
        check(cap is None or cap > 0, "capacidad de escenario")
        inventory.append(dict(name=g["name"], id=k, cap=cap,
                              warning=threshold(cap, model["settings"]["almost_full"]) if cap else None,
                              cap_source="unresolved" if cap is None else "scenario" if k in limits else "economy",
                              amounts={}))
    for level in levels:
        mods = balance.selected(diff, START, level, row["id"])
        amounts = {a["id"]: a for a in balance.stock(stock, idx, mods)["amounts"]} if stock else {}
        for item in inventory:
            k = item["id"]
            if "resources" in missing:
                item["amounts"][level] = None
                continue
            base = 0 if stock else idx["goods"][k]["initial"]
            a = amounts.get(k, dict(base=base, adjusted=base, initial=base))
            item["amounts"][level] = dict(base=a["base"], adjusted=a["adjusted"], initial=a["initial"],
                                          remaining=item["cap"]-a["initial"] if item["cap"] is not None else None)
    return dict(name=row["name"], id=row["id"], unresolved=missing, inventory=inventory,
                **{k: dict(name=x["name"], id=x["id"]) if x else None for k, x in groups.items()})

def decode(version, inputs):
    current = version == CURRENT
    raw = {k: frost.load(x) for k, x in inputs.items()}
    model = economy.parse(raw["economy"])
    rebuilt = economy.serialize(model)
    check(rebuilt == raw["economy"], f"reconstrucción distinta en {version}")
    ranges = records(model, rebuilt)
    idx = scenarios.indexes(scenarios.parse(raw["scenarios"]))
    idx["goods"] = society.index(model["goods"])
    nominal = missions.named_ids(rebuilt, idx["goods"].keys())
    for r in ranges["goods"]:
        n = nominal[r["id"]]
        check((r["name"], r["id_at"]) == (n["name"], n["id_at"]), "cabecera de recurso")
    idx["tech"] = society.index(tables.parse_tech(raw["technologies"], "M" if current else version)["entries"])
    external = requirements(model, raw, idx)
    bp = blueprints.parse(raw["blueprints"])
    idx.update({k: society.index(bp[k]) for k in blueprints.TABLES})
    idx["templates"] = production.templates(idx) if current else {}
    diff = difficulty.parse(raw["difficulty"])
    levels = [l["name"] for s, l in difficulty.levels(diff) if s["name"] == START]
    check("Medium" in levels, "niveles de reservas")
    refs = connections(model, idx, diff, current)
    views = [scenario_view(r, model, idx, diff, levels) for r in idx["scenarios"].values()]
    missing = [dict(scenario=r["name"], table=t, id=k) for r in views for t, k in r["unresolved"].items()]
    check(not current or not missing, "enlace actual sin resolver")
    check(all(x["scenario"] in missions.GAPS.get(version, {}) for x in missing), "ausencia histórica inesperada")
    mod = upgrade(raw["modifiers"], idx["tech"], idx["goods"]) if current else None
    stores = depots(idx["goods"], mod) if current else {}
    gather = gathering(idx["goods"], refs) if current else {}
    info = {k: dict(resource=x["pack"]+"/"+x["id"], sha=x["sha"], size=x["size"]) for k,x in inputs.items()}
    info["economy"]["rebuilt"] = frost.digest(rebuilt)
    counts = Counter(goods=len(model["goods"]), steam=len(model["steam"]), requirements=len(list(society.walk(model))),
                     special=sum(x != ZERO for x in model["special"].values()), scenarios=len(views),
                     stock_groups=len(idx["resources"]), cap_groups=len(idx["capacities"]), gaps=len(missing),
                     gather_templates=len(gather), depot_templates=len(stores), designations=sum(len(t["options"]) for t in stores.values()))
    counts.update({kind: sum(len(v.get(kind, [])) for v in refs.values())
                   for kind in ("costs", "products", "sources", "difficulty", "resources", "capacities",
                                "randomization", "debug", "activation")})
    types = Counter(m["type"] for v in refs.values() for m in v.get("difficulty", []))
    report = dict(inputs=info, counts=counts, difficulty_types=types, records=ranges, external=external,
                  references=refs, levels=levels, gaps=missing, gathering=gather, depots=stores, upgrade=mod,
                  scenarios=[dict(name=x["name"], id=x["id"], resources=x["resources"], capacities=x["capacities"],
                                  unresolved=x["unresolved"]) for x in views])
    return model, idx, report, views

def resources():
    return {CURRENT:frost.configs('economy scenarios blueprints difficulty technologies society unlocks gameerrors modifiers')}
