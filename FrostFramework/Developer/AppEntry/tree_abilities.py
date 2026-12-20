"""FrostSerializer F4. Habilidades, estados y árboles de efectos de F1."""
import tree_agent_statistics as agent_statistics
import tree_modifiers as modifiers
import tree_scenarios as scenarios
import tree_society as society
from tree_tables import check, string, u

ZERO = scenarios.ZERO
INSTANT = "FrostpunkInstantEffectAbility"
TOGGLE = "FrostpunkToggleModifierAbility"
COMPONENT = "FrostpunkAbilitiesComponentTemplate"
CLASSES = {INSTANT: "Instant", TOGGLE: "Toggle"}
BASE = dict(name="name", id="id", upgrades="empty", show="*requirement", error="id",
            display="name", category="name", hidden="bool")
ENTRIES = {
    INSTANT: dict(BASE, use="*requirement", cost="*amount", conditions="*condition", effects="*effect",
                  cooldown="interval", global_cooldown="bool", link="name", shutdown="bool", asleep="bool",
                  description="name", icon="tile", sound="id"),
    TOGGLE: dict(BASE, states="*state", initial="int")
}
SCHEMAS = {
    "config": dict(entries="*ability"),
    "state": dict(cost="*amount", modifier="id", title="name", description="name", icon="tile",
                  sound="id", upkeep="*ui_change"),
    "ui_change": dict(requirements="*requirement", **modifiers.SCHEMAS["upkeep_change"]),
    "scalar": modifiers.SCHEMAS["scalar"],
    "amount": scenarios.SCHEMAS["amount"],
    "case": society.SCHEMAS["case"],
    "possibility": dict(id="id", name="name", weight="float", conditions="*condition", effects="*effect"),
    "union_part": dict(selector="selector", conditions="*condition", max_count="?int"),
    "space": dict(minimum="int", maximum="int", labels="label_group"),
    COMPONENT: scenarios.TEMPLATES[COMPONENT]
}


# Solo las variantes vistas en los nueve miembros. Las listas vacías mantienen su contador.
def subset(spec, names):
    return {k: spec[k] for k in names}


REQUIREMENTS = subset(scenarios.REQUIREMENTS, ("FrostpunkSociotechRequirement", "FrostpunkPolicyRequirement",
                      "FrostpunkCompositeRequirement", "FrostpunkTechnologyRequirement",
                      "FrostpunkActiveModifierRequirement", "FrostpunkUnlockRequirement"))
REQUIREMENTS["FrostpunkWorkplaceOnStrikeRequirement"] = dict(error="id", error_text="name")
CONDITIONS = {
    **subset(society.CONDITIONS, ("IntegerComparisonExpression", "FloatComparisonExpression",
             "FrostpunkAgentLabelCheckExpression", "FrostpunkPolicyIsActiveExpression",
             "FrostpunkUnlockCheckExpression", "FrostpunkPlaceRigorCheckExpression")),
    **subset(modifiers.CONDITIONS, ("BooleanOperationExpression", "FrostpunkSociotechIsActiveExpression")),
    "FrostpunkAgentStatisticCheckExpression": dict(filter="filter"),
    "FrostpunkEnumerationComparisonExpression": dict(left="enumeration", comparison="int", right="enumeration"),
    "FrostpunkPredefinedBooleanExpressionExpression": dict(reference="id"),
    "FrostpunkAgentIsAssignedExpression": dict(role="int", negate="bool"),
    "FrostpunkModifierIsActiveExpression": dict(modifier="id", negate="bool"),
    "FrostpunkMalfunctionCheckExpression": dict(state="int", negate="bool"),
    "FrostpunkBuildingIsActiveExpression": dict(negate="bool"),
    "FrostpunkWorkplaceIsOnStrikeExpression": dict(negate="bool")
}
SELECTORS = dict(subset(society.SELECTORS, ("AgentsAssignedToPlace", "AgentsWithLabel", "Buildings",
                                            "AllAgents", "PlacesForAgent")),
                 BuildingsOfCategory=dict(category="id", active="int", constructed="int"),
                 Union=dict(parts="*union_part", keep_order="bool"), AgentsInsidePlace=dict(agent="int", activity="id"))
EFFECTS = {
    **{"Frostpunk"+k+"Effect": society.EFFECTS[k] for k in
       ("ApplyTag", "KillAgent", "AddAgentLabel", "RemoveAgentLabel", "CreateMessage", "ApplyModifier",
        "CreateDilemma", "Predefined", "FinishQuest", "Switch", "SetVariable", "Timed", "ModifyWorkplace",
        "ModifySocialAttitudes", "SocialComments")},
    "FrostpunkChangeResourcesEffect": modifiers.POLY["effect"]["FrostpunkChangeResourcesEffect"],
    "FrostpunkSelectEffect": dict(society.EFFECTS["Select"], probability="?float", max_fraction="?float"),
    "FrostpunkRandomizedEffect": dict(id="id", possibilities="*+possibility", decay="float"),
    "FrostpunkModifyCitizenStatisticsEffect": agent_statistics.POLY["effect"]["FrostpunkModifyCitizenStatisticsEffect"],
    "FrostpunkProgressCustomQuestObjectiveEffect": dict(quest="id", objective="name", progress="int"),
    "FrostpunkRepairPlaceMalfunctionEffect": dict(progress="float"),
    "FrostpunkModifyGeneratorEffect": dict(stress="float", change_type="int"),
    "FrostpunkProgressGeneratorConstructionEffect": dict(progress="float"),
    "FrostpunkUnassignAgentEffect": dict(role="int"),
    "FrostpunkWorkplaceLabourStrikeEffect": dict(action="int"),
    "FrostpunkSendExpeditionEffect": dict(template="id", spaces="*space", forming_cost="empty",
                                          employed="bool", fewer="bool", custom="empty")
}
POLY = {
    "ability": ENTRIES, "requirement": REQUIREMENTS,
    "effect": EFFECTS, "condition": CONDITIONS,
    "selector": {"Frostpunk"+k+"Selector": v for k,v in SELECTORS.items()},
    "filter": society.POLY["filter"],
    "real": dict(ConstantFloatExpression=dict(value="float"), CountExpression=society.INTEGER["CountExpression"]),
    "integer": {**society.INTEGER,
                "FrostpunkFinishedQuestCountExpression": modifiers.POLY["integer"]["FrostpunkFinishedQuestCountExpression"],
                "FrostpunkDilemmaChoiceSelectionCountExpression": dict(choice="id"),
                "FrostpunkWorkplacesOnStrikeCountExpression": {},
                "FrostpunkAbilityUseCountExpression": dict(ability="id", is_global="bool")},
    "enumeration": {"FrostpunkEnumerationValueExpression": dict(value="id"),
                    "FrostpunkVariableValueEnumerationExpression": dict(is_global="bool", variable="name")}
}
SHORT = society.SHORT | {"enumeration"}


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in SHORT else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls, codec=kind, at=at)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in POLY or kind in ("state", "ui_change", "possibility"):
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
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
        check(cls in POLY[kind], f"{kind} desconocido")
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind in SHORT else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return society.encode(kind, obj, depth)
    return lead + b"".join(encode(codec, obj[k], depth+1) for k,codec in spec.items())


def validate(model):
    entries = society.index(model["entries"])
    check(entries and all(x["name"] for x in entries.values()), "catálogo o nombre vacío")
    for x in entries.values():
        check(x["kind"] in ENTRIES, "clase de habilidad desconocida")
        if x["kind"] == TOGGLE:
            check(len(x["states"]) == 2 and x["initial"] in (0, 1), "estado inicial o cardinalidad")
            for z in x["states"]:
                for change in z["upkeep"]:
                    check(change["resource"] != ZERO, "recurso de interfaz")
        else:
            t = x["cooldown"]
            check(t["unit"] in (0, 1, 2) and t["value"] >= 0, "recarga")
        for owner in x.get("states", [x]):
            for cost in owner["cost"]:
                check(cost["resource"] != ZERO and cost["amount"] > 0, "coste de habilidad")
        for n in society.walk(x):
            if "ability" in n:
                check(n["ability"] in entries, "habilidad sin destino")
            if "children" in n:
                check(n["children"] and n["operator"] in (0, 1, 2) and
                      (n["operator"] != 2 or len(n["children"]) == 1), "operador o aridad")
            if "comparison" in n:
                check(n["comparison"] in range(6), "comparación")
            for field in ("probability", "max_fraction", "decay"):
                if n.get(field) is not None:
                    check(0 <= n[field] <= 1, "probabilidad o fracción")
            if n.get("max_count") is not None:
                check(n["max_count"] >= 0, "máximo de selección")
            if "possibilities" in n:
                options = n["possibilities"]
                society.index(options)
                check(all(z["weight"] >= 0 for z in options) and any(z["weight"] > 0 for z in options),
                      "pesos de alternativas")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))
