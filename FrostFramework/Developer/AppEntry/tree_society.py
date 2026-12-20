"""Society de F1. Esquemas en orden de archivo compartidos por lectura y escritura."""
import math
import struct
from tree_tables import Reader, check, ident, string, u

LAW = "FrostpunkSociotechEntry"
# * indica una lista con contador u32. + indica un objeto presente sin nombre de clase.
# Las referencias conservan los 16 bytes en el orden de almacenamiento.
SCHEMAS = {
    "society": dict(problems="*+problem", issues="*+issue", permanent="*principle", conditional="*+rules",
                    categories="*+category", laws="*entry", need="id", discontent_limit="float", costs="empty",
                    readonly="*requirement", labels="*+label", slots="*slot", prisoner="id",
                    opposition_policy="id", opposition_label="id", enforcer="id", ratio_texts="*name",
                    generation="*generation", consequences="*consequence", brothel_law="id",
                    brothel_issue="id", brothel_policy="id", icons="name", icon_count="pair",
                    active_ornament="name", ornament="name", ornament_count="pair", intensity="id",
                    comment_delay="interval", hospice="id"),
    "problem": dict(name="name", id="id", manifestations="*+manifestation", ignored="interval",
                    dispersed="interval", failed="interval", last_result="interval"),
    "manifestation": dict(name="name", id="id", template="id", effects="*effect"),
    "issue": dict(name="name", id="id", policies="*+policy"),
    "policy": dict(name="name", id="id", default="bool", principles="*principle", display="name", description="name"),
    "rules": dict(name="name", id="id", requirements="*requirement", principles="*principle"),
    "category": dict(name="name", id="id", requirements="*requirement", display="name", short="name",
                     description="name", image="tile", highlight="tile", variants="*variant"),
    "variant": dict(modifier="id", image="tile", highlight="tile", root="name"),
    "label": dict(name="name", id="id", scenario="bool", meaning="int", appearance="*name",
                  on_add="*effect", on_remove="*effect"),
    "label_group": dict(required="*id", prohibited="*id"),
    "slot": dict(condition="label_group", size="int"),
    "generation": dict(hope="float", preset="name", tooltip="name"),
    "consequence": dict(conditions="*condition", tooltip="name"),
    "discontent": dict(change="float", duration="interval", reason="id"),
    "interval": dict(value="float", unit="int"),
    "pair": dict(x="int", y="int"),
    "tile": dict(texture="name", index="pair", count="pair"),
    "sfx": dict(template="id", scene="id", fov="float"),
    "comment": dict(path="name", oneliner="bool", social="bool", emotion="int", time="float"),
    "entity_modifier": dict(entity="id", modifier="id"),
    "case": dict(name="name", conditions="*condition", effects="*effect"),
    "attitude": dict(change="float", factor="float", duration="interval", reason="id"),
    "law": dict(name="name", id="id", enabled="bool", requirements="*requirement",
                show_requirements="*requirement", display="name", description="name", short="name",
                icon_tile="pair", grid="pair", category="id", signable="bool", frustration="float",
                bonuses="empty", base_time="interval", dilemma="id", exclusion="name", effects="*effect",
                global_modifiers="empty", entity_modifiers="*entity_modifier", building_modifiers="empty",
                hope="float", hope_reason="id", difficulty_affected="bool", popup="name",
                positive="*name", negative="*name", icon="tile", picture="tile", settings="sfx",
                conditional="empty", ornament="pair", special="bool",
                generator_missing="*requirement", comments="*comment")
}

REQ = {
    "Sociotech": dict(law="id"), "Policy": dict(policy="id"), "Unlock": dict(unlock="id"),
    "Composite": dict(operator="int", children="*requirement"),
    "SociotechExclusion": dict(group="name"), "Scenario": dict(scenario="id", negate="bool")
}
EFFECTS = {
    "ApplyTag": dict(tag="id"), "ResolveManifestation": dict(resolution="int"),
    "FinishTask": {}, "DestroyBuilding": dict(reserved="null"), "KillAgent": dict(loss="id"),
    "AddAgentLabel": dict(label="id"), "RemoveAgentLabel": dict(label="id"),
    "CreateMessage": dict(message="id", context="bool"),
    "StartQuest": dict(quest="id"), "ChangePolicy": dict(policy="id"),
    "ApplyModifier": dict(modifier="id"), "RemoveModifier": dict(modifier="id"),
    "CreateDilemma": dict(dilemma="id"), "Predefined": dict(reference="id"),
    "FinishQuest": dict(quest="id", result="int", finish_objectives="bool"),
    "Switch": dict(cases="*+case"),
    "Select": dict(selector="selector", conditions="*condition", probability="null", max_count="?int",
                   max_fraction="null", effects="*effect"),
    "SetVariable": dict(is_global="bool", variable="name", operator="int", value="integer"),
    "Timed": dict(guid="id", delay="interval", spread="interval", effects="*effect"),
    "ModifyWorkplace": dict(suspension="int", rigor="id", restore="bool", blueprint="id"),
    "ModifySocialAttitudes": dict(citizens="selector", difficulty="bool", hope="attitude", discontent="discontent"),
    "SocialComments": dict(clear="bool", intensity="id", comments="*comment"),
    "StartSequence": dict(sequence="name", flags="empty"),
    "PutFlag": dict(flag="id", child="bool", position="vector", angles="vector"),
    "AddLocalizationTag": dict(tag="name")
}
SELECTORS = {
    "AgentsAssignedToPlace": dict(agent="int", role="int", in_place="bool"),
    "AgentsWithLabel": dict(agent="int", label="id", dead="int", absent="int"),
    "Buildings": dict(building="id", active="int", constructed="int"),
    "Generator": {}, "AllAgents": dict(agent="int", dead="int", absent="int"),
    "PlacesForAgent": dict(place="id", role="int")
}
INTEGER = {
    "FrostpunkActiveQuestCountExpression": dict(quest="id"),
    "FrostpunkVariableValueIntegerExpression": dict(is_global="bool", variable="name"),
    "ConstantIntegerExpression": dict(value="int"),
    "CountExpression": dict(selector="selector", conditions="*condition")
}
CONDITIONS = {
    "FrostpunkEntityTagCheckExpression": dict(tag="id", negate="bool"),
    "FrostpunkAgentLabelCheckExpression": dict(label="id", negate="bool"),
    "FrostpunkPolicyIsActiveExpression": dict(policy="id", negate="bool"),
    "FloatComparisonExpression": dict(left="real", comparison="int", right="real"),
    "IntegerComparisonExpression": dict(left="integer", comparison="int", right="integer"),
    "FrostpunkCurrentScenarioCheckExpression": dict(scenario="id", negate="bool"),
    "FrostpunkUnlockCheckExpression": dict(unlock="id", negate="bool"),
    "FrostpunkPlaceRigorCheckExpression": dict(rigor="id", negate="bool")
}
POLY = {
    "principle": {
        "FrostpunkWorkAssignmentProhibition": dict(citizens="label_group", poi="int"),
        "FrostpunkTargetingProhibition": dict(citizens="label_group", activity="int", poi="int"),
        "FrostpunkNeedReplenishmentProhibition": dict(place="id", filter="filter"),
        "FrostpunkBurialProhibition": {},
        "FrostpunkImmediateFeedingPermission": {},
        "FrostpunkHousingAssignmentRule": dict(label="id", priority="int", ignore_family="bool"),
        "FrostpunkFoodRationingPrinciple": dict(citizens="label_group", employed="bool", multiplier="float")
    },
    "filter": {"FrostpunkCitizenHealthFilter": dict(first="id", second="id")},
    "real": {"ArithmeticFloatExpression": dict(operator="int", operands="*operand"),
             "ConstantFloatExpression": dict(value="float")},
    "operand": {"CountExpression": INTEGER["CountExpression"]},
    "entry": {LAW: SCHEMAS["law"]},
    "requirement": {"Frostpunk"+k+"Requirement": dict(error="id", error_text="name", **v) for k,v in REQ.items()},
    "effect": {"Frostpunk"+k+"Effect": v for k,v in EFFECTS.items()},
    "selector": {"Frostpunk"+k+"Selector": v for k,v in SELECTORS.items()},
    "condition": CONDITIONS, "integer": INTEGER
}
SHORT = {"selector", "integer", "filter", "real"}
NUMERIC = {"int": "<i", "float": "<f", "vector": "<4f"}
LIMIT = 1024


def schema(kind, cls):
    if cls not in POLY[kind]:
        raise ValueError(f"{kind} desconocido {cls!r}")
    return POLY[kind][cls]


class Decoder(Reader):
    def get(self, kind, depth=0):
        check(depth < 60, f"profundidad en {self.pos}")
        start = self.pos
        if kind.startswith("?"):
            return self.get(kind[1:], depth+1) if self.get("bool", depth+1) else None
        if kind.startswith("*"):
            return [self.get(kind[1:], depth+1) for _ in self.count(LIMIT)]
        if kind.startswith("+"):
            check(self.take(1) == b"\1", f"presencia de {kind} en {start}")
            return self.get(kind[1:], depth+1)
        if kind in NUMERIC:
            fmt = NUMERIC[kind]
            values = struct.unpack(fmt, self.take(struct.calcsize(fmt)))
            check(all(math.isfinite(x) for x in values), f"número no finito en {start}")
            return list(values) if kind == "vector" else values[0]
        if kind == "name":
            return self.string()
        if kind == "id":
            return self.take(16).hex()
        if kind == "bool":
            v = self.take(1)[0]
            check(v <= 1, f"booleano en {start}")
            return bool(v)
        if kind in ("empty", "null"):
            size = 4 if kind == "empty" else 1
            check(self.take(size) == bytes(size), f"variante no admitida en {start}")
            return [] if kind == "empty" else None
        obj = {}
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in SHORT else self.string()
            spec = schema(kind, cls)
            obj.update(kind=cls, at=start)
        else:
            spec = SCHEMAS[kind]
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{field} en {self.pos}: {exc}") from exc
        if kind in POLY:
            obj["end"] = self.pos
        return obj


def encode(kind, value, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("?"):
        return b"\0" if value is None else b"\1" + encode(kind[1:], value, depth+1)
    if kind.startswith("*"):
        check(len(value) <= LIMIT, "contador")
        return u(len(value)) + b"".join(encode(kind[1:], x, depth+1) for x in value)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], value, depth+1)
    if kind in NUMERIC:
        args = value if kind == "vector" else [value]
        check(all(math.isfinite(x) for x in args), "número no finito")
        return struct.pack(NUMERIC[kind], *args)
    if kind == "name":
        check(value is None or len(value.encode()) <= 4096, "nombre demasiado largo")
        return string(value)
    if kind == "id":
        return ident(value)
    if kind == "bool":
        check(type(value) is bool, "booleano")
        return bytes([value])
    if kind in ("empty", "null"):
        check(value == ([] if kind == "empty" else None), "campo fuera de perfil")
        return bytes(4 if kind == "empty" else 1)
    lead = b""
    if kind in POLY:
        cls = value["kind"]
        spec = schema(kind, cls)
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind in SHORT else string(cls)
    else:
        spec = SCHEMAS[kind]
    return lead + b"".join(encode(codec, value[field], depth+1) for field, codec in spec.items())


def walk(value):
    """Nodos polimórficos en orden de archivo, con intervalos semiabiertos."""
    if isinstance(value, dict):
        if "kind" in value:
            yield value
        for item in value.values():
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)


def index(rows):
    by_id = {}
    for row in rows:
        key = row["id"]
        check(key != "0"*32 and key not in by_id, f"identidad nula o duplicada {key}")
        by_id[key] = row
    return by_id


def validate(model):
    laws = index(model["laws"])
    categories = index(model["categories"])
    index(model["issues"])
    policies = index(p for issue in model["issues"] for p in issue["policies"])
    for law in laws.values():
        check(law["category"] in categories, "categoría sin resolver")
        check(law["base_time"]["unit"] in (0, 1, 2), "unidad de tiempo")
        for obj in walk(law):
            if "policy" in obj:
                check(obj["policy"] in policies, "política sin resolver")
            if "law" in obj:
                check(obj["law"] in laws, "ley sin resolver")
            if obj["kind"] == "FrostpunkCompositeRequirement":
                op = obj["operator"]
                check(op in (0, 1, 2) and (op != 2 or len(obj["children"]) == 1), "operador o aridad")
    return model


def parse(data):
    q = Decoder(data)
    model = q.get("society")
    q.end()
    return validate(model)


def serialize(model):
    return encode("society", validate(model))
