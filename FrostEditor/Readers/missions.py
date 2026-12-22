from collections import Counter, defaultdict

import re

import frost

import laws

import scenarios as s

import society

import tables

from tables import check

CURRENT = laws.CURRENT

VERSIONS = ("1.0.1", "1.1.1", "1.1.2", "1.2.1", "1.3.2", "1.3.3", "1.4.1", "1.5.1", CURRENT)

PATHS = {"configs/frostpunk"+k+"config.bin": k for k in
         ("scenarios", "customscenarios", "technologies", "society", "population", "economy")}

GAPS = {"1.3.3": {"BUILDERS": 13, "Reconquest": 10}, "1.4.1": {"BUILDERS": 12, "Reconquest": 10},
        "1.5.1": {"Reconquest": 10}}

def named_ids(data, keys):
    # Contraste nominal limitado a cabeceras contiguas de nombre e ID en la misma versión.
    result = {}
    for match in re.finditer(rb"\x01\x01([ -~]{1,256})\x00", data):
        at = match.end()
        key = data[at:at+16].hex()
        if key in keys:
            check(key not in result, f"nombre ambiguo {key}")
            result[key] = dict(name=match[1].decode("ascii"), id=key, id_at=at)
    check(keys == result.keys(), f"sin nombre {sorted(keys-result.keys())}")
    return result

def entries(raw, model):
    # Incluye el byte de presencia de cada entrada o el nombre de clase del clima.
    pos = 16
    for table, codec in s.TABLES.items():
        rows = model[table]
        check(raw[pos:pos+4] == tables.u(len(rows)), f"contador de {table}")
        pos += 4
        for row in rows:
            end = row["end"]
            check(row["at"] == pos + int(codec.startswith("*+")), f"inicio de {table}")
            check(s.encode(codec[1:], row) == raw[pos:end], f"intervalo de {table}")
            if table == "scenarios":
                at = row["at"] + len(tables.string(row["name"]))
                check(raw[at:at+16].hex() == row["id"], "posición de ID")
                yield dict(name=row["name"], id=row["id"], at=pos, id_at=at, end=end,
                           sha=frost.digest(raw[pos:end]), enabled=row["enabled"])
            pos = end
    check(pos + 48 == len(raw), "final de tablas")

def link_custom(custom, idx):
    for mode in ("normal", "endless"):
        for table, items in custom[mode].items():
            for item in items:
                key = item["setup"] if isinstance(item, dict) else item
                check(key in idx[table], f"{mode}.{table} sin destino")
                if isinstance(item, dict):
                    variants = {x["id"] for x in idx[table][key]["variations"]}
                    check(set(item["variations"]) <= variants, "variación fuera del mapa")
    for group in custom["categories"]:
        for slider in group["sliders"]:
            for key in slider["visible"] + slider["invisible"]:
                check(key in idx["scenarios"], "escenario de dificultad")

def reverse_links(idx, social, tech):
    refs = defaultdict(list)
    for table in ("problems", "laws"):
        for row in social[table]:
            for field, value in row.items():
                for x in society.walk(value):
                    if "scenario" in x:
                        key = x["scenario"]
                        check(key in idx["scenarios"], "escenario de Society")
                        refs[key].append(dict(source=table, id=row["id"], name=row["name"], field=field,
                                              at=x["at"], kind=x["kind"], negate=x["negate"]))
    parameters = []
    for tab in tech["tabs"]:
        for x in society.walk(tab["expressions"]):
            if x["kind"] == "FrostpunkCurrentScenarioCheckExpression":
                check(x["id"] in idx["scenarios"], "escenario de pestaña")
                refs[x["id"]].append(dict(source="tabs", name=tab["name"], id=tab["id"], flag=x["flag"]))
            elif x["kind"] == tables.SCENARIO:
                for field, table in zip(tables.PARAMETERS, ("cities", "worlds", "populations", "weather")):
                    key = x[field]
                    if key != s.ZERO:
                        check(key in idx[table], f"parámetro de pestaña {field}")
                        parameters.append(dict(tab=tab["name"], table=table, id=key, name=idx[table][key]["name"]))
    return dict(refs), parameters

def relations(version, model, custom, tech, social):
    idx = s.indexes(model)
    link_custom(custom, idx)
    gaps = []
    for row in model["scenarios"]:
        for table, key in s.targets(row):
            if key not in idx[table]:
                gaps.append(dict(scenario=row["name"], table=table, id=key))
    counts = Counter(x["scenario"] for x in gaps)
    check(counts == GAPS.get(version, {}), f"destinos de {version} {counts}")
    idx.update(law=society.index(social["laws"]), tech=society.index(tech["entries"]),
               sets=society.index(tech["scenarios"]), label=society.index(social["labels"]),
               policy=society.index(p for issue in social["issues"] for p in issue["policies"]))
    for table, field, target in (("laws", "starting", "law"), ("laws", "locked", "law"),
                                 ("technologies", "starting", "tech"), ("sets", "ids", "tech"),
                                 ("debug", "technologies", "tech"), ("debug", "laws", "law"),
                                 ("debug", "policies", "policy"), ("labels", "labels", "label")):
        for row in idx[table].values():
            check(set(row[field]) <= idx[target].keys(), f"{table}.{field} sin destino")
    for row in model["technologies"]:
        check(row["tech_set"] == s.ZERO or row["tech_set"] in idx["sets"], "conjunto tecnológico")
    for node in society.walk(model["overrides"]):
        for field, target in (("law", "law"), ("technology", "tech")):
            if field in node:
                check(node[field] in idx[target], f"requisito de {field}")
    refs, parameters = reverse_links(idx, social, tech)
    return idx, gaps, refs, parameters

def decode(version, inputs):
    raw = {k: frost.load(item) for k, item in inputs.items()}
    model = s.parse(raw["scenarios"])
    custom = s.parse(raw["customscenarios"], True)
    social = society.parse(raw["society"])
    tech = tables.parse_tech(raw["technologies"], "M" if version == CURRENT else version)
    rebuilt = dict(scenarios=s.serialize(model), customscenarios=s.serialize(custom, True),
                   society=society.serialize(social), technologies=tables.encode_tech(tech))
    for k, data in rebuilt.items():
        check(data == raw[k], f"reconstrucción distinta {version} {k}")
    records = list(entries(raw["scenarios"], model))
    idx, gaps, refs, parameters = relations(version, model, custom, tech, social)
    classes = {g["social_class"] for x in model["populations"] for g in x["distribution"]}
    goods = {a["resource"] for k in ("resources", "capacities") for x in model[k] for a in x["amounts"]}
    idx["class"] = named_ids(raw["population"], classes)
    idx["resource"] = named_ids(raw["economy"], goods)
    info = {k: dict(resource=x["pack"]+"/"+x["id"], sha=x["sha"], size=x["size"]) for k,x in inputs.items()}
    for k, data in rebuilt.items():
        info[k]["rebuilt"] = frost.digest(data)
    report = dict(inputs=info, tables={k: len(model[k]) for k in s.TABLES}, records=records,
                  unresolved=gaps, references=refs, tab_parameters=parameters,
                  classes=idx["class"], goods=idx["resource"],
                  components=Counter(x["kind"] for x in society.walk(model["overrides"])),
                  custom={mode: {k: len(rows) for k, rows in custom[mode].items()} for mode in ("normal","endless")})
    return model, custom, idx, report

def titles(row, langs):
    key = row["texts"][0] if "texts" in row else row["display"]
    return laws.title({"display": key}, langs) if key else {}

def describe(row, idx, report, langs, full=False):
    def item(table, key):
        obj = idx[table][key]
        return dict(id=key, name=obj["name"], titles=titles(obj, langs))

    setups = defaultdict(list)
    for table, key in s.targets(row):
        obj = idx[table].get(key)
        if obj is None:
            setups[table].append(dict(id=key, unresolved=True))
            continue
        result = dict(id=key, name=obj["name"])
        if table == "populations":
            result["distribution"] = [dict(g, name=idx["class"][g["social_class"]]["name"])
                                      for g in obj["distribution"]]
        elif table in ("resources", "capacities"):
            result["amounts"] = [dict(g, name=idx["resource"][g["resource"]]["name"]) for g in obj["amounts"]]
        elif table == "laws":
            for field in ("starting", "locked"):
                result[field] = [item("law", x) for x in obj[field]]
        elif table == "technologies":
            result["starting"] = [item("tech", x) for x in obj["starting"]]
            group = idx["sets"].get(obj["tech_set"])
            if group:
                ids = group["ids"]
                result["tech_set"] = dict(id=group["id"], name=group["name"], count=len(ids),
                                          unique=len(set(ids)), outside=[x for x in obj["starting"] if x not in ids])
                if full:
                    result["tech_set"]["entries"] = [item("tech", x) for x in ids]
        elif table in ("cities", "worlds"):
            result["scene"] = obj["scene"]
        elif table == "overrides":
            result["requirements"] = [
                dict(at=node["at"], target=target, **item(target, node[field]))
                for node in society.walk(obj) for field, target in (("law", "law"), ("technology", "tech"))
                if field in node]
        if full:
            result["record"] = obj
        setups[table].append(result)
    references = [dict(x, **item("law", x["id"])) if x["source"] == "laws" else x
                  for x in report["references"].get(row["id"], [])]
    record = next(x for x in report["records"] if x["id"] == row["id"])
    return dict(**record, titles=titles(row, langs), record=row, setups=dict(setups), references=references)

def resources():
    return {CURRENT:frost.configs('scenarios customscenarios technologies society population economy')}
