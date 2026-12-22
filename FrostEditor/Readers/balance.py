from collections import Counter

import struct

import difficulty as d

import missions

from tables import check

TARGETS = dict(TemperatureLevel="temperatures", CitizenHealthLevel="health", CitizenNutritionLevel="nutrition",
               AgentStatisticEffect="rules", Technology="tech", Scenario="scenarios", GameAct="act",
               ScenarioStartingResources="resources", ScenarioWorldMapRandomizationTable="randomization",
               ExtractionBlueprint="blueprints", ProductionBlueprint="blueprints",
               HuntSending="templates", ResourceGathering="templates")

def f32(x):
    return struct.unpack("<f",struct.pack("<f",x))[0]

def apply(value, change):
    # En el corpus, los sumandos no nulos proyectados ya usan la unidad de destino.
    return f32(f32(value + change["add"]) * change["multiplier"])

def applicable(mod, scenario):
    return mod["required"] in (d.ZERO,scenario) and mod["excluded"] != scenario

def selected(model, setting, level, scenario):
    row, = [s for s in model["settings"] if s["name"] == setting]
    matches = [l for l in row["levels"] if l["name"].casefold() == level.casefold()]
    check(len(matches) == 1, f"nivel {level} no disponible en {setting}")
    return [m for m in matches[0]["modifications"] if applicable(m,scenario)]

def stock(row, idx, mods):
    base = Counter()
    for x in row["amounts"]:
        base[x["resource"]] += x["amount"]
    values = base.copy()
    for m in mods:
        if m["target"] == row["id"]:
            for x in m["resources"]:
                key = x["resource"]
                values[key] = int(apply(values[key],x["change"]))
    return dict(name=row["name"], id=row["id"],
                amounts=[dict(name=idx["goods"][k]["name"], id=k, base=base[k], adjusted=v, initial=max(0,v), negative=v<0)
                         for k,v in values.items()])

def matches(row, langs, term, exact):
    titles = missions.titles(row,langs) if row.get("display") or row.get("texts") else {}
    names = [row["name"],row["id"]] + [x for group in titles.values() for x in group]
    term = term.casefold()
    return any(term == x.casefold() if exact else term in x.casefold() for x in names if x)
