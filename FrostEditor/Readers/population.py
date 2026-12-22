"""FrostSerializer F4. Esquemas de FrostpunkPopulationConfig en orden de archivo."""
import society
from tables import check, u

HEAD = dict(name="name", id="id")
ZERO = "0"*32
TABLES = dict(classes="class", employment="employment", losses="loss", statistics="stats",
              portraits="portrait", groups="group")
LOSS_LINKS = ("citizen_loss", "automaton_loss", "system_loss", "dismantle_loss")
TIMES = ("work", "rest", "last_meal", "meal_spread", "discontent_duration")
ENUMS = {
    "eCitizenGender": (0x101767060, ("Male", "Female")),
    "eAgentType": (0x101764a20, ("Citizen", "Automaton")),
    "eCustomLossReason": (0x101772f60, ("Escaped", "Exiled"))
}
# Los índices de creation y gender_labels siguen eCitizenGender. allowed sigue eAgentType.
SCHEMAS = {
    "population": dict(classes="*+class", employment="*+employment", losses="*+loss",
                       citizen_loss="id", automaton_loss="id", system_loss="id", dismantle_loss="id",
                       refund="*amount", hide_body_label="id", gender_labels="**id", statistics="*+stats",
                       prohibited="*wide", any_icon="tile", any_name="name", default_icon="tile",
                       portraits="*+portrait", groups="*+group", overrides="empty",
                       slave_name="name", rename="*requirement"),
    "class": dict(**HEAD, surnames="*wide", creation="*creation", label="id", other_labels="*id",
                  surnames_file="name", family="bool", child="bool", display="name", text_icon="wide",
                  singular="name", description="name", icon="tile", analytics="name"),
    "creation": dict(template="id", names="*wide", names_file="name", variants="*name", groups="*id"),
    "employment": dict(**HEAD, label="id", display="name", efficiency="name", icon="tile"),
    "loss": dict(**HEAD, allowed="*bool", death="bool", force="bool", reason="int", corpse="bool",
                 notification="name", descriptions="*description"),
    "description": dict(text="name", requirement="short_requirement"),
    "amount": dict(resource="id", amount="int"),
    "stats": dict(**HEAD, male_probability="float", families_per_citizen="float",
                  labels="*initial_label", custom_names="*person", temperature="float", safety="float",
                  work="interval", rest="interval", last_meal="interval", meal_spread="interval",
                  health="id", min_hope="?float", max_hope="?float", average_discontent="bool",
                  discontent_duration="interval"),
    "person": dict(first="wide", last="wide"),
    "initial_label": dict(label="id", probability="float"),
    "portrait": dict(**HEAD, tiles="*tile"),
    "group": dict(**HEAD, sets="*id", requirements="*requirement")
}
MAX_NAMES = 2048
MAX_UNITS = 256
SHORT = {"FrostpunkPolicyRequirement", "FrostpunkSociotechRequirement"}


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "*wide":
            return [self.get("wide", depth+1) for _ in self.count(MAX_NAMES)]
        if kind == "wide":
            # La alineación es relativa al inicio del texto, incluso en posiciones impares.
            for _ in range(MAX_UNITS+1):
                if self.take(2) == b"\0\0":
                    return self.data[at:self.pos-2].decode("utf-16le")
            raise ValueError(f"texto UTF-16 demasiado largo en {at}")
        if kind == "short_requirement":
            cls = self.take(self.take(1)[0]).decode("ascii")
            check(cls in SHORT, f"requisito de descripción desconocido {cls!r}")
            fields = society.schema("requirement", cls)
            obj = {k: self.get(codec, depth+1) for k, codec in fields.items()}
            return dict(obj, kind=cls, at=at, end=self.pos)
        if kind not in SCHEMAS:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        obj = {}
        for field, codec in SCHEMAS[kind].items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if "id" in obj:
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(obj) <= (MAX_NAMES if kind == "*wide" else society.LIMIT), "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], obj, depth+1)
    if kind == "wide":
        data = obj.encode("utf-16le")
        check("\0" not in obj and len(data) <= MAX_UNITS*2, "texto UTF-16 inválido")
        return data + b"\0\0"
    if kind == "short_requirement":
        cls = obj["kind"]
        check(cls in SHORT, "requisito de descripción desconocido")
        fields = society.schema("requirement", cls)
        return bytes([len(cls)]) + cls.encode("ascii") + b"".join(
            encode(codec, obj[k], depth+1) for k, codec in fields.items())
    if kind in SCHEMAS:
        return b"".join(encode(codec, obj[k], depth+1) for k, codec in SCHEMAS[kind].items())
    return society.encode(kind, obj, depth)


def validate(model):
    idx = {k: society.index(model[k]) for k in TABLES}
    for key in LOSS_LINKS:
        check(model[key] in idx["losses"], f"tipo de pérdida {key}")
    check(len(model["gender_labels"]) == 2, "etiquetas por género")
    for row in model["classes"]:
        check(len(row["creation"]) == 2, "creación por género")
        for spec in row["creation"]:
            check(spec["template"] != ZERO, "plantilla nula")
            check(set(spec["groups"]) <= idx["groups"].keys(), "grupo de retratos")
    for row in model["groups"]:
        check(set(row["sets"]) <= idx["portraits"].keys(), "conjunto de retratos")
        check(all(x["kind"] == "FrostpunkScenarioRequirement" for x in row["requirements"]),
              "requisito de grupo fuera del perfil")
    check(all(x["kind"] == "FrostpunkSociotechRequirement" for x in model["rename"]),
          "requisito de cambio de nombre")
    for row in model["losses"]:
        check(len(row["allowed"]) == 2, "tipos de agente")
        check(row["reason"] in (-1, 0, 1), "motivo de pérdida")
    for row in model["statistics"]:
        check(0 <= row["male_probability"] <= 1, "probabilidad de género")
        for x in row["labels"]:
            check(0 <= x["probability"] <= 1, "probabilidad de etiqueta")
        for k in TIMES:
            check(row[k]["unit"] in (0, 1, 2), "unidad de tiempo")
        if row["min_hope"] is not None and row["max_hope"] is not None:
            check(row["min_hope"] <= row["max_hope"], "intervalo de esperanza")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("population")
    q.end()
    return validate(model)


def serialize(model):
    return encode("population", validate(model))
