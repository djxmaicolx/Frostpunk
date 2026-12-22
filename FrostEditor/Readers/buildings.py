"""FrostSerializer F4. Buildings y componentes de construcción del perfil macOS."""
import economy
import scenarios
import society
from tables import check, string, u

ZERO = scenarios.ZERO
BUILDING = "FrostpunkBuildingComponentTemplate"
ECONOMICS = "FrostpunkBuildingEconomicsComponentTemplate"
GENERATOR = "FrostpunkGeneratorConstructionComponentTemplate"
HEATER = "FrostpunkHeaterComponentTemplate"
COMPONENTS = dict(building=BUILDING, economics=ECONOMICS, generator=GENERATOR, heater=HEATER)
REQUIREMENTS = dict(scenarios.REQUIREMENTS)
REQUIREMENTS["FrostpunkBuildingOfCategoryRequirement"] = dict(
    error="id", error_text="name", category="id", comparison="int", count="int", active="bool", constructed="bool")
# Las tablas de Scenarios se reutilizan sin ampliar globalmente los formatos admitidos allí.
TABLES = dict(tabs="*+tab", links="*link", entries="*entry", tags="*+tag",
              limit="int", message="id", categories="*+tab", debug="*id", stress="*+stress",
              appearances="*+transport", incoming="*id", outgoing="*id", settings="options_buildings")
SCHEMAS = {
    "buildings": TABLES,
    "tab": dict(name="name", id="id", display="name"),
    "link": dict(first="id", second="id", connectors="*id"),
    "entry": dict(name="name", tab="id", template="id", enabled="bool"),
    "tag": dict(name="name", id="id"),
    "stress": dict(name="name", id="id", minimum="float", statuses="*name"),
    "transport": dict(name="name", id="id", status="name", requirements="*requirement"),
    "options_buildings": dict(radius="float", inscribed="bool", icons="name", invalid="name", locked="name",
                              tiles="pair", snap="float", minimum="float", automatic="bool", marker="id",
                              color="hdr", tree="id"),
    BUILDING: dict(scenarios.TEMPLATES[BUILDING], build_point="?point", remove_point="?point",
                   convert_point="?point", conversions="*id", params="*description_param"),
    "description_param": dict(text="name", requirements="*requirement"),
    ECONOMICS: dict(scenarios.TEMPLATES[ECONOMICS], upkeep="*float_amount"),
    "float_amount": dict(resource="id", amount="float"),
    GENERATOR: dict(id="id", step="id", duration="interval", finished="id", last="id", construction="name",
                    finish="name", display_duration="bool", icon="tile", color="hdr", description="name"),
    HEATER: dict(id="id", global_heat="bool", levels="*heat_level", rate="interval", light="name",
                 ui="*ui_change", scale="float", intensity="float"),
    "heat_level": dict(name="name", heat="int", radius="float", requirements="*requirement", upkeep="*float_amount"),
    "ui_change": dict(requirements="*requirement", add="float", multiplier="float"),
    **REQUIREMENTS
}
ROWS = {"tab", "link", "entry", "tag", "stress", "transport"}


class Reader(economy.Reader):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "requirement":
            cls = self.string()
            check(cls in REQUIREMENTS, f"requisito desconocido {cls!r} en {at}")
            return dict(self.get(cls, depth+1), kind=cls, at=at, end=self.pos)
        if kind not in SCHEMAS:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        row = {}
        for field, codec in SCHEMAS[kind].items():
            try:
                row[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in ROWS:
            row.update(at=at, end=self.pos)
        return row


def encode(kind, row, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(row) <= society.LIMIT, "contador")
        return u(len(row)) + b"".join(encode(kind[1:], x, depth+1) for x in row)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], row, depth+1)
    if kind == "requirement":
        cls = row["kind"]
        check(cls in REQUIREMENTS, "requisito desconocido")
        return string(cls) + encode(cls, row, depth+1)
    if kind in SCHEMAS:
        return b"".join(encode(codec, row[field], depth+1) for field, codec in SCHEMAS[kind].items())
    return economy.encode(kind, row, depth)


def validate(model):
    check(model["tabs"] and model["entries"], "catálogo vacío")
    indexes = {k: society.index(model[k]) for k in ("tabs", "tags", "categories", "stress", "appearances")}
    check(set(model["debug"]) <= indexes["tabs"].keys(), "pestaña de depuración")
    seen = set()
    for x in model["entries"]:
        check(x["name"] and x["tab"] in indexes["tabs"], "pestaña o nombre de construcción")
        check(x["template"] != ZERO and x["template"] not in seen, "plantilla nula o repetida")
        seen.add(x["template"])
    for x in model["links"]:
        check(ZERO not in (x["first"], x["second"]), "extremo de conector")
    for field in ("incoming", "outgoing"):
        check(set(model[field]) <= indexes["appearances"].keys(), "apariencia de transporte")
    values = [x["minimum"] for x in model["stress"]]
    check(values and values == sorted(set(values)) and 0 <= values[0] <= values[-1] <= 1, "umbrales de estrés")
    cfg = model["settings"]
    check(model["limit"] > 0 and min(cfg["tiles"].values()) > 0, "límite o iconos")
    check(cfg["radius"] > 0 and cfg["snap"] >= 0 and cfg["minimum"] > 0, "geometría o tiempo")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("buildings")
    q.end()
    return validate(model)


def serialize(model):
    return encode("buildings", validate(model))


def component(data, cls):
    check(cls in COMPONENTS.values(), "componente desconocido")
    lead = string(cls)
    check(data.count(lead) == 1, f"componente ausente o ambiguo {cls}")
    at = data.index(lead)
    q = Reader(data, at+len(lead))
    row = q.get(cls)
    check(lead + encode(cls, row) == data[at:q.pos], "intervalo de componente")
    return dict(row, at=at, end=q.pos)
