"""FrostSerializer F4. Dificultad en el perfil de archivos de F1."""
import tree_society as society
from tree_tables import check, string, u

ZERO = "0"*32
SOCIAL = ("hope_bonus_positive", "hope_bonus_negative", "hope_effect_positive", "hope_effect_negative",
          "hope_law_positive", "hope_law_negative", "needs_discontent", "frustration_gain",
          "frustration_decay", "discontent_bonus_positive", "discontent_bonus_negative",
          "discontent_effect_positive", "discontent_effect_negative")
SCHEMAS = {
    "config": dict(settings="*+setting"),
    "setting": dict(name="name", id="id", levels="*+level", analytics="name"),
    "level": dict(name="name", id="id", default="bool", modifications="*mod"),
    "timed": dict(add="float", unit="int", multiplier="float"),
    "scalar": dict(add="float", multiplier="float"),
    "amount": dict(add="int", multiplier="float"),
    "resource": dict(resource="id", change="amount"),
    "survivor": dict(social_class="id", change="amount"),
    "gather": dict(resource="id", rate="timed"),
}
# Las listas de parámetros requeridos están vacías en las nueve versiones.
COMMON = dict(parameters="empty", required="id", excluded="id")
PAYLOAD = {
    "AgentStatisticEffect": dict(target="id", chance="timed"),
    "CitizenHealthLevel": dict(target="id", deterioration="timed"),
    "CitizenNutritionLevel": dict(target="id", min_starvation="scalar"),
    "TemperatureLevel": dict(target="id", illness="scalar"),
    "ExtractionBlueprint": dict(target="id", rate="timed"),
    "ProductionBlueprint": dict(target="id", produced="amount", duration="timed"),
    "ResourceGathering": dict(target="id", rates="*gather"),
    "HuntSending": dict(target="id", food="amount"),
    "Technology": dict(target="id", research="timed", cost_multiplier="float"),
    "GameAct": dict(target="id", weather="*id"),
    "Scenario": dict(target="id", weather="*id"),
    "ScenarioStartingResources": dict(target="id", resources="*resource"),
    "ScenarioWorldMapRandomizationTable": dict(target="id", resources="*resource",
                                               bonus="*resource", survivors="*survivor"),
    "SocialAttitudes": dict.fromkeys(SOCIAL, "float"),
    "GeneratorConstructionTime": dict(duration="timed", templates="*id"),
    "ShipmentRequest": dict(interval="timed", increase="amount", templates="*id")
}
CLASSES = {"Frostpunk"+k+"DifficultyModification": k for k in PAYLOAD}
MODS = {cls: dict(**COMMON, **PAYLOAD[k]) for cls,k in CLASSES.items()}


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "mod":
            cls = self.string()
            check(cls in MODS, f"modificador desconocido {cls!r} en {at}")
            spec, row = MODS[cls], dict(kind=cls)
        elif kind in SCHEMAS:
            spec, row = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        for field, codec in spec.items():
            try:
                row[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in ("setting", "level", "mod"):
            row.update(at=at, end=self.pos)
        return row


def encode(kind, row, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(row) <= society.LIMIT, "contador")
        return u(len(row)) + b"".join(encode(kind[1:], x, depth+1) for x in row)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], row, depth+1)
    lead = b""
    if kind == "mod":
        check(row["kind"] in MODS, "modificador desconocido")
        lead, spec = string(row["kind"]), MODS[row["kind"]]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return society.encode(kind, row, depth)
    return lead + b"".join(encode(codec, row[k], depth+1) for k,codec in spec.items())


def levels(model):
    for setting in model["settings"]:
        for level in setting["levels"]:
            yield setting, level


def validate(model):
    settings = model["settings"]
    check(settings and all(x["name"] for x in settings), "ajustes sin nombre")
    society.index(settings)
    society.index(level for _,level in levels(model))
    for setting in settings:
        rows = setting["levels"]
        check(sum(x["default"] for x in rows) == 1, "nivel predeterminado")
        check(all(x["name"] for x in rows) and len({x["name"] for x in rows}) == len(rows),
              "nombre de nivel")
    for mod in society.walk(model):
        check(mod["kind"] in MODS, "modificador desconocido")
        check(mod["required"] == ZERO or mod["required"] != mod["excluded"], "condición imposible")
        check(mod.get("target") != ZERO and ZERO not in mod.get("weather", [])
              and ZERO not in mod.get("templates", []), "destino nulo")
        for field in ("deterioration","chance","rate","research","duration","interval"):
            if field in mod:
                check(mod[field]["unit"] in (0,1,2), "unidad")
        for row in mod.get("rates", []):
            check(row["rate"]["unit"] in (0,1,2), "unidad de recogida")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))
