"""FrostSerializer F4. Efectos predefinidos, predicados y enumeraciones de F1."""
from graphlib import CycleError, TopologicalSorter

import tree_abilities as abilities
import tree_society as society
from tree_tables import check, string, u

SECTIONS = dict(effects="effect_entry", predicates="predicate", enumerations="enumeration")
HEADER = dict(name="name", id="id")
SCHEMAS = {
    "config": {k: "*+"+v for k,v in SECTIONS.items()},
    "effect_entry": dict(HEADER, effects="*effect"),
    "predicate": dict(HEADER, conditions="*condition"),
    "enumeration": dict(HEADER, values="*value"),
    "value": HEADER,
    "case": society.SCHEMAS["case"],
    "possibility": abilities.SCHEMAS["possibility"],
    "time": dict(hour="byte", minute="byte")
}


def variants(group, names):
    return {"Frostpunk"+k+group: v for k,v in names.items()}


EFFECTS = abilities.subset(abilities.EFFECTS, ("Frostpunk"+z+"Effect" for z in (
    "AddAgentLabel ApplyModifier ApplyTag CreateDilemma CreateMessage FinishQuest KillAgent "
    "ModifyCitizenStatistics ModifySocialAttitudes Predefined Randomized RemoveAgentLabel Select "
    "SetVariable SocialComments Switch Timed WorkplaceLabourStrike").split()))
EFFECTS.update(variants("Effect", {
    **abilities.subset(society.EFFECTS, ("FinishTask","RemoveModifier","ResolveManifestation","StartSequence")),
    "AddUnlock": dict(unlock="id"),
    "AssignAgents": dict(role="int", max_count="?int", max_fraction="?float", selector="selector",
                         conditions="*condition"),
    "InvokeEventPriorityGroup": dict(priority_group="id", ignore_daily_limit="bool", forced_event="id"),
    "ModifySettlementStatistic": dict(statistic="id", addition="float", multiplier="float"),
    "SetSettlementStatistic": dict(statistic="id", value="float"),
    "StartGameAct": dict(act="id"),
    "UpgradeSnowStage": {},
    "SetSiteVariant": dict(variant="?int"),
    "SetSnowfall": dict(enable="bool"),
    "SetAppearanceStatus": dict(is_global="bool", enable="bool", status="name"),
    "SetLayerVisible": dict(layer="name", visible="bool")
}))
CONDITIONS = {k:v for k,v in abilities.CONDITIONS.items() if k not in (
    "FrostpunkEnumerationComparisonExpression", "FrostpunkPredefinedBooleanExpressionExpression",
    "FrostpunkMalfunctionCheckExpression", "FrostpunkBuildingIsActiveExpression")}
CONDITIONS.update(variants("Expression", {
    "AgentIsReplenishingStatistic": dict(agent_statistic="int", negate="bool"),
    "CitizenNeedIsSatisfied": dict(need="id", negate="bool"),
    "CurrentScenarioCheck": society.CONDITIONS["FrostpunkCurrentScenarioCheckExpression"],
    "CurrentTimeOfDayCheck": dict(begin="time", end_time="time"),
    "CustomScenarioParameterCheck": dict(parameter_value="id", negate="bool"),
    "EntityTemplateCheck": dict(template="id", negate="bool")
}))
CONDITIONS["SelectedContextCheckExpression"] = dict(check="int", selector="selector", conditions="*condition")
SELECTORS = variants("Selector", {
    **abilities.subset(abilities.SELECTORS, ("AgentsAssignedToPlace","AgentsWithLabel","AllAgents",
                                            "Buildings","BuildingsOfCategory")),
    "AgentsWithTag": dict(agent="int", tag="id", dead="int", absent="int"),
    "CitizenAssignedPlace": dict(role="int"),
    "ExpeditionSites": dict(site_type="id"),
    "Generator": {}, "Settlements": {}
})
ALIGNMENT = dict(alignment="id")
POLY = {
    "effect": EFFECTS, "condition": CONDITIONS, "selector": SELECTORS, "filter": society.POLY["filter"],
    "integer": dict(society.INTEGER, FrostpunkDilemmaChoiceSelectionCountExpression=dict(choice="id")),
    "real": dict(society.POLY["real"], FrostpunkAlignmentExpression=ALIGNMENT,
                 FrostpunkSettlementStatisticExpression=dict(statistic="id")),
    "operand": dict(society.POLY["real"], **society.POLY["operand"], FrostpunkAlignmentExpression=ALIGNMENT,
                    FrostpunkAverageCitizenDiscontentExpression=dict(selector="selector", conditions="*condition",
                                                                    null_value="float"))
}


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind == "byte":
            return self.take(1)[0]
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in society.SHORT else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls, codec=kind)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in POLY or kind in (*SECTIONS.values(), "value", "possibility", "case"):
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind == "byte":
        return bytes([obj])
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], obj, depth+1)
    if kind.startswith("?"):
        return b"\0" if obj is None else b"\1" + encode(kind[1:], obj, depth+1)
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind in society.SHORT else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return society.encode(kind, obj, depth)
    return lead + b"".join(encode(codec, obj[k], depth+1) for k,codec in spec.items())


def indexes(model):
    groups = {k:society.index(model[k]) for k in SECTIONS}
    groups["values"] = society.index(z for x in model["enumerations"] for z in x["values"])
    rows = society.index(x for group in groups.values() for x in group.values())
    check(all(groups.values()) and all(x["name"] for x in rows.values()), "nombre o sección vacía")
    return groups


def validate(model):
    groups = indexes(model)
    graph = TopologicalSorter()
    for x in model["effects"]:
        for node in society.walk(x):
            if "reference" in node:
                target = node["reference"]
                check(target in groups["effects"], "efecto predefinido sin destino")
                graph.add(x["id"], target)
    try:
        graph.prepare()
    except CycleError as exc:
        raise ValueError("ciclo de efectos predefinidos") from exc
    for n in society.walk(model):
        if "comparison" in n:
            check(n["comparison"] in range(6), "comparación")
        if "children" in n:
            check(n["children"] and n["operator"] in (0,1,2) and
                  (n["operator"] != 2 or len(n["children"]) == 1), "operador o aridad")
        if "operands" in n:
            check(len(n["operands"]) == 2 and n["operator"] in range(4), "aritmética")
        if "begin" in n:
            for t in (n["begin"],n["end_time"]):
                check(0 <= t["hour"] < 24 and 0 <= t["minute"] < 60, "hora")
        for field in ("probability","max_fraction","decay"):
            if n.get(field) is not None:
                check(0 <= n[field] <= 1, "probabilidad o fracción")
        if n.get("max_count") is not None:
            check(n["max_count"] >= 0, "máximo de selección")
        if "possibilities" in n:
            options = society.index(n["possibilities"]).values()
            check(all(z["weight"] >= 0 for z in options) and any(z["weight"] > 0 for z in options), "pesos")
        if "hope" in n:
            intervals = (n["hope"]["duration"], n["discontent"]["duration"])
        elif "delay" in n:
            intervals = (n["delay"], n["spread"])
        else:
            continue
        for t in intervals:
            check(t["unit"] in (0,1,2) and t["value"] >= 0, "intervalo")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))
