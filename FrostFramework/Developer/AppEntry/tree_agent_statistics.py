"""FrostSerializer F4. FrostpunkAgentStatisticsConfig en orden de archivo."""
import tree_scenarios as scenarios
import tree_society as society
from tree_tables import check, string, u

ZERO = "0"*32
ENUMS = {
    "eAgentStatistic": (0x101764c90, ("Warmth", "Food", "Health", "Fuel", "Maintenance", "Safety")),
    "eCitizenStatisticReplenishmentNeed": (0x101764cd0, ("Not needed", "Needed", "Needed critically")),
    "eFoodQuality": (0x10176c4d0, ("Very bad", "Bad", "Neutral sawdust", "Neutral", "Good", "Very good")),
    "eImmediateFeeding": (0x101779b40, ("Always", "When permitted by principle", "Never")),
    "eNutritionVisibilityLevel": (0x101779b20, ("None", "Visible", "Visible critical"))
}
HEAD = dict(name="name", id="id")
LEVEL = dict(**HEAD, color="int", intensity="float", hidden="bool", need="int", priority="float",
             signal="bool", labels="*id", modifiers="*id", display="name", description="name",
             average="name", statuses="*name", mark="bool")
EXPOSURE = dict(**LEVEL, threshold="id", duration="interval", visible="bool")
FAMILIES = ("warmth", "safety", "nutrition", "health", "fuel", "maintenance")
FILTERS = {"FrostpunkCitizenWarmthFilter": "warmth", "FrostpunkCitizenHealthFilter": "health",
           "FrostpunkCitizenNutritionFilter": "nutrition", "FrostpunkAutomatonMaintenanceFilter": "maintenance"}
SCHEMAS = {
    "config": dict(warmth="warmth_config", safety="safety_config", nutrition="nutrition_config",
                   health="health_config", hope="hope_config", fuel="fuel_config",
                   maintenance="maintenance_config", stability="float", requirements="*requirement",
                   rules="*+rule"),
    "warmth": EXPOSURE, "safety": EXPOSURE,
    "nutrition": dict(**LEVEL, min_starvation="float", immediate="int", visibility="int"),
    "health": dict(**LEVEL, deterioration="interval", healing="interval", disability_risk="bool"),
    "fuel": dict(**LEVEL, min_used_fuel="float"),
    "maintenance": dict(**LEVEL, min_condition="float"),
    "nutrition_config": dict(analytics="name", levels="*+nutrition", max_meals="int",
                             estimated_meals="float", illness="*float"),
    "health_config": dict(analytics="name", levels="*+health", min_start="interval",
                          max_start="interval", healing_factor="float", disability="id", augmented="id"),
    "fuel_config": dict(analytics="name", levels="*+fuel"),
    "maintenance_config": dict(analytics="name", levels="*+maintenance", activity="id"),
    "hope_config": dict(reasons="*+reason", disable="*+disable", restore="rate", recent="interval",
                        thresholds="*threshold", display="name", empty_list="name", motivation="name",
                        motivation_empty="name", motivation_efficiency="name"),
    "reason": dict(**HEAD, text="name", permanent="bool", positive="bool", show_count="bool",
                   show_citizens="bool"),
    "disable": dict(requirements="*requirement", **HEAD, display="name", description="name", element="name"),
    "threshold": dict(threshold="float", efficiency="float", inclusive="bool"),
    "rule": dict(**HEAD, offset="time", period="interval", filters="*range_filter", allowed="*bool",
                 chance="rate", effects="*effect"),
    "case": society.SCHEMAS["case"],
    # Solo la tabla térmica de Environment. Se verifica de forma independiente.
    "temperature": dict(**HEAD, status="name", illness="float", overlay="int", overlay_scale="float",
                        citizen_heat="float", default_heat="float", color="int", intensity="float",
                        display="name", citizen="name", place="name", preset="name", legend="bool")
}
for family in ("warmth", "safety"):
    SCHEMAS[family+"_config"] = dict(analytics="name", levels="*+"+family, earliest="time",
                                     latest="time", average_length="interval")

# Los filtros de esta lista usan nombre terminado en NUL. Los operandos enteros usan longitud.
POLY = {
    "range_filter": {k: dict(min_level="id", max_level="id") for k in FILTERS},
    "effect": {"FrostpunkSwitchEffect": society.EFFECTS["Switch"],
               "FrostpunkKillAgentEffect": society.EFFECTS["KillAgent"],
               "FrostpunkModifyCitizenStatisticsEffect": dict(warmth="id", health="id", make_ill="bool",
                                                               nutrition="id")},
    "condition": {"IntegerComparisonExpression": society.CONDITIONS["IntegerComparisonExpression"]},
    "integer": {"FrostpunkResourceAmountExpression": dict(resource="id"),
                "ConstantIntegerExpression": society.INTEGER["ConstantIntegerExpression"]}
}


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "time":
            value = dict(hour=self.take(1)[0], minute=self.take(1)[0])
            scenarios.clock(value)
            return value
        if kind in ("interval", "rate"):
            value = super().get("interval", depth)
            check(value["unit"] in (0, 1, 2), f"unidad en {at}")
            return value
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind == "integer" else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if "id" in obj or "kind" in obj:
            obj.update(at=at, end=self.pos)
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
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind == "integer" else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    elif kind == "time":
        return scenarios.encode(kind, obj, depth)
    else:
        if kind in ("interval", "rate"):
            check(obj["unit"] in (0, 1, 2), "unidad de tiempo")
            kind = "interval"
        return society.encode(kind, obj, depth)
    return lead + b"".join(encode(codec, obj[k], depth+1) for k, codec in spec.items())


def tables(model):
    for family in FAMILIES:
        yield family, model[family]["levels"]
    yield "reason", model["hope"]["reasons"]
    yield "disable", model["hope"]["disable"]
    yield "rule", model["rules"]


def validate(model):
    idx = {key: society.index(rows) for key, rows in tables(model)}
    for family in FAMILIES:
        check(idx[family] or family == "safety", f"sin niveles de {family}")
        for row in idx[family].values():
            check(row["need"] in range(3), "necesidad de reposición")
            if family in ("warmth", "safety"):
                check(row["threshold"] != ZERO, "umbral nulo")
    nutrition = model["nutrition"]
    limits = []
    for row in nutrition["levels"]:
        check(row["immediate"] in range(3) and row["visibility"] in range(3), "enum de nutrición")
        limits.append(row["min_starvation"])
    check(limits[-1] == 0 and all(x > y for x, y in zip(limits, limits[1:])), "orden de hambre")
    check(len(nutrition["illness"]) == len(ENUMS["eFoodQuality"][1]), "calidades")
    check(all(0 <= x <= 1 for x in nutrition["illness"]), "probabilidad de enfermedad")
    for rule in model["rules"]:
        check(len(rule["allowed"]) == len(ENUMS["eAgentStatistic"][1]), "máscara de reposición")
        for item in rule["filters"]:
            check(item["kind"] in FILTERS, "filtro de estadística")
            keys = list(idx[FILTERS[item["kind"]]])
            lo, hi = item["min_level"], item["max_level"]
            check(lo in keys and hi in keys and keys.index(lo) <= keys.index(hi), "rango de niveles")
        for node in society.walk(rule["effects"]):
            if node["kind"] == "FrostpunkModifyCitizenStatisticsEffect":
                for key in ("warmth", "health", "nutrition"):
                    check(node[key] == ZERO or node[key] in idx[key], f"nivel de {key}")
            if node["kind"] == "IntegerComparisonExpression":
                check(node["comparison"] in range(6), "comparación")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))


def temperatures(data):
    # Posición del contador en las nueve versiones del perfil F1.
    start = 126
    q = Reader(data, start)
    rows = q.get("*+temperature")
    check(len(rows) == 6 and len(society.index(rows)) == 6, "tabla térmica de Environment")
    check(encode("*+temperature", rows) == data[start:q.pos], "intervalo térmico")
    return rows
