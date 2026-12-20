"""FrostSerializer F4. Modificadores en orden binario del perfil de F1."""
import tree_difficulty as difficulty
import tree_economy as economy
import tree_society as society
from tree_tables import check, string, u

ZERO = difficulty.ZERO
BASE = dict(id="id", name="name", conditions="*condition", duration="interval", shared="bool",
            stacks="int", initial="*effect", expire="*effect", display="name", description="name",
            alignment="int", display_duration="bool", icon="tile", color="hdr", priority="int",
            statuses="*name")
PAYLOAD = {
    "Place": dict(disable="bool", preclude_work="bool", disable_assignment="bool",
                  efficiency="scalar", efficiency_conditions="empty", work="*float",
                  active_temperature="int", temperature="int", radius="scalar", heat="amount",
                  hope="*bonus", discontent="*bonus", frustration="*frustration_bonus",
                  illness="*illness_bonus", labels="*label", upkeep="*upkeep_change",
                  upkeep_conditions="*condition", capacity="*resource", no_dismantle="bool",
                  gathering="float", gathering_range="scalar", hunt="amount", disability="scalar",
                  expedition_limit="amount", safety="amount", safety_reason="int", strike="int",
                  levels="*bonus_level", disable_error="id", dismantle_error="id", freeze="bool"),
    "Global": dict(construction_time="float", global_radius="float", global_heat="int",
                   entities="*entity_modifier", categories="*category_modifier", costs="*building_cost",
                   highlight="id", overdrive="bool", stress_increase="timed", stress_decrease="timed",
                   generator_radius="scalar", agents="*scalar", agent_conditions="label_group",
                   cold_illness="float", survivors="scalar", transport="scalar"),
    "Agent": dict(speed="scalar", efficiency="scalar", cold_illness="scalar"),
    "Expedition": dict(speed="scalar", unresponsive="bool", hide_path="bool", error="id"),
    "Outpost": dict(cargo="*resource", interval_multiplier="float")
}
CLASSES = {"Frostpunk"+k+"Modifier": k for k in PAYLOAD}
SCHEMAS = {
    "config": dict(entries="*modifier"),
    **{k: difficulty.SCHEMAS[k] for k in ("timed", "amount", "scalar", "resource")},
    "bonus": dict(role="int", bonus="float", reason="id", difficulty="bool"),
    "frustration_bonus": dict(role="int", need="id", bonus="float", divide="bool"),
    "illness_bonus": dict(role="int", add="float", terms="empty", multiplier="float", factors="empty"),
    "label": dict(role="int", label="id"),
    "upkeep_change": dict(resource="id", change="scalar"),
    "bonus_level": dict(value="float", text="name"),
    "category_modifier": dict(category="id", modifier="id"),
    "building_cost": dict(template="id", changes="*cost"),
    "cost": dict(resource="id", amount="int"),
    "case": society.SCHEMAS["case"]
}
CONDITIONS = {
    **{k: society.CONDITIONS[k] for k in ("IntegerComparisonExpression", "FloatComparisonExpression")},
    "BooleanOperationExpression": dict(operator="int", children="*condition"),
    "FrostpunkEntityTemplateCheckExpression": dict(template="id", negate="bool"),
    "FrostpunkGeneratorIsActiveExpression": dict(negate="bool"),
    "FrostpunkToggleModifierAbilityIsActiveExpression": dict(ability="id", negate="bool"),
    "FrostpunkSociotechIsActiveExpression": dict(law="id", negate="bool")
}
POLY = {
    "modifier": {cls: dict(BASE, **PAYLOAD[k]) for cls,k in CLASSES.items()},
    "condition": CONDITIONS,
    "integer": {**{k: society.INTEGER[k] for k in ("ConstantIntegerExpression", "FrostpunkVariableValueIntegerExpression",
                                              "CountExpression")},
                "FrostpunkResourceAmountExpression": dict(resource="id"),
                "FrostpunkFinishedQuestCountExpression": dict(quest="id", result="int")},
    "real": {"ConstantFloatExpression": dict(value="float"), "FrostpunkGeneratorSteamPowerExpression": {}},
    "effect": {**{"Frostpunk"+k+"Effect": society.EFFECTS[k] for k in
                ("CreateDilemma", "CreateMessage", "ApplyModifier", "RemoveModifier", "SetVariable",
                 "Switch", "ModifySocialAttitudes")},
               "FrostpunkAddUnlockEffect": dict(unlock="id"),
               "FrostpunkEndGameEffect": dict(ending="id", cinematic="id"),
               "FrostpunkChangeResourcesEffect": dict(resource="id", addition="integer",
                                                       multiplier="real", change_type="int")}
}
SHORT = society.SHORT


class Reader(economy.Reader):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in SHORT else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls, at=at)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in POLY:
            obj["end"] = self.pos
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], obj, depth+1)
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido")
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind in SHORT else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return economy.encode(kind, obj, depth)
    return lead + b"".join(encode(codec, obj[k], depth+1) for k,codec in spec.items())


def validate(model):
    entries = society.index(model["entries"])
    check(entries and all(x["name"] for x in entries.values()), "catálogo o nombre vacío")
    for x in entries.values():
        cls = x["kind"]
        check(cls in CLASSES, "clase desconocida")
        check(x["stacks"] == -1 or x["stacks"] > 0, "acumulación")
        check(x["alignment"] in (0, 1, 2), "alineación")
        check(x["duration"]["value"] == -1 or x["duration"]["value"] >= 0, "duración")
        for field in ("duration", "stress_increase", "stress_decrease"):
            if field in x:
                check(x[field]["unit"] in (0, 1, 2), "unidad")
        for field in ("work", "agents"):
            if field in x:
                check(len(x[field]) == 2, "tipos de agente")
        for field in ("upkeep", "capacity", "cargo"):
            keys = [z["resource"] for z in x.get(field, [])]
            check(ZERO not in keys and len(keys) == len(set(keys)), "recurso nulo o repetido")
        for z in x.get("costs", []):
            check(z["template"] != ZERO and all(c["resource"] != ZERO for c in z["changes"]), "coste nulo")
        for z in x.get("entities", []):
            check(z["entity"] != ZERO, "entidad nula")
        for field in ("entities", "categories"):
            for z in x.get(field, []):
                check(z["modifier"] in entries, "modificador de grupo desconocido")
        if x.get("highlight", ZERO) != ZERO:
            check(x["highlight"] in entries, "resaltado desconocido")
        for node in society.walk(x):
            if "modifier" in node:
                check(node["modifier"] in entries, "efecto sin modificador")
            if "comparison" in node:
                check(node["comparison"] in range(6), "comparación")
            if "children" in node:
                check(node["children"] and node["operator"] in (0, 1, 2) and
                      (node["operator"] != 2 or len(node["children"]) == 1), "operación booleana")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))
