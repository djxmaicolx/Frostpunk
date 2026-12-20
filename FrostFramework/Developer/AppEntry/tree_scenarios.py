"""FrostSerializer F4. Scenarios y opciones personalizadas en el perfil de F1."""
import struct

import tree_society as society
from tree_tables import check, string, u

# Orden de RegisterProperties. Los campos con + llevan un byte de presencia.
HEAD = dict(name="name", id="id")
UI = dict(display="name", description="name")
SIMPLE = "FrostpunkScenarioSimpleWeatherTimeline"
COMPOSITE = "FrostpunkScenarioCompositeWeatherTimeline"
TABLES = dict(scenarios="*+scenario", events="*+events", populations="*+population",
              resources="*+resources", capacities="*+capacities", weather="*timeline",
              technologies="*+technologies", laws="*+laws", unlocks="*+unlocks",
              buildings="*+buildings", cities="*+city", worlds="*+world",
              randomization="*+randomization", labels="*+labels", appearances="*+appearance",
              acts="*+acts", overrides="*+overrides", parameters="*+parameter", debug="*+debug")
SCHEMAS = {
    "config": dict(story="id", **TABLES, default_population="id", default_city="id", default_world="id"),
    "scenario": dict(**HEAD, enabled="bool", main="bool", required="*id", warning="*id",
                     progress="*id", ironman="*id", tags="*name", dlc="id", preload="*id",
                     fps="?float", appearance="id", acts="id", overrides="id", intro="id",
                     events="*id", unlocks="*id", motivation="bool", last="bool", weather="*id",
                     snow="bool", technologies="*id", resources="*id", capacities="*id",
                     buildings="*id", populations="*id", laws="*id", labels="id", cities="*id",
                     zoom="?int", max_ring="?int", min_ring="?int", worlds="*id", time="time",
                     **UI, picture="tile", stability="bool", seen="id", bought="id"),
    "time": dict(hour="byte", minute="byte"),
    "events": dict(**HEAD, directories="*id"),
    "population": dict(**HEAD, default_class="id", statistics="id", distribution="*group", **UI),
    "group": dict(count="int", families="int", social_class="id"),
    "amount": dict(resource="id", amount="int"),
    "resources": dict(**HEAD, amounts="*amount", **UI),
    "capacities": dict(**HEAD, amounts="*amount"),
    SIMPLE: dict(**HEAD, **UI, changes="*change"),
    COMPOSITE: dict(**HEAD, **UI, components="**id", loop="bool"),
    "change": dict(day="short", time="time", weather="id", marker="name"),
    "technologies": dict(**HEAD, starting="*id", tech_set="id", **UI),
    "laws": dict(**HEAD, starting="*id", locked="*id"),
    "unlocks": dict(**HEAD, starting="*id"),
    "buildings": dict(**HEAD, locked="*id"),
    "city": dict(**HEAD, scene="name", variations="*city_variant", **UI),
    "city_variant": dict(**HEAD, weight="float", max_artifacts="?int", **UI),
    "world": dict(**HEAD, scene="name", variations="*world_variant", **UI, far="bool"),
    "world_variant": dict(**HEAD, tables="*id", dynamic="*dynamic", **UI),
    "dynamic": dict(**HEAD, scene="name", variations="*name", tables="*id"),
    "randomization": dict(**HEAD, templates="*id", resources="*amount", bonus="*amount",
                          survivors="*survivors", requirements="*requirement"),
    "survivors": dict(count="int", social_class="id"),
    "labels": dict(**HEAD, labels="*id"),
    "appearance": dict(**HEAD, statuses="*name"),
    "acts": dict(**HEAD, acts="*+act", start="bool"),
    "act": dict(**HEAD, weather="*id"),
    "overrides": dict(**HEAD, entries="*+override"),
    "override": dict(template="id", components="*component", sets="*id"),
    "parameter": dict(**HEAD, values="*value", **UI),
    "value": dict(**HEAD, default="bool", **UI),
    "debug": dict(**HEAD, day="int", time="time", hope="float", discontent="float",
                  technologies="*id", laws="*id", policies="*id", events="*id",
                  health="*+level", nutrition="*+level", warmth="*+level", resources="*amount", agents="*agent"),
    "agent": dict(count="int", social_class="id", statistics="id"),
    "slider": dict(name="name", levels="*difficulty", visible="*id", invisible="*id"),
    "difficulty": dict(difficulty="*id", description="name"),
    "level": dict(count="int", level="id"),
    "custom": dict(time="time", categories="*slider_group", normal="options", endless="options"),
    "slider_group": dict(name="name", sliders="*slider"),
    "choice": dict(setup="id", variations="*id"),
    "options": dict(cities="*choice", worlds="*choice", populations="*id", resources="*id",
                    weather="*id", technologies="*id", parameters="*id")
}
# Solo las variantes presentes en Component overrides de F1.
COMPONENTS = {
    "ExpeditionSending": dict(types="*id", limit="int", shared="?int", contact="bool",
                              multiple="bool", behaviour="int", rally="id", requirements="*requirement",
                              icon="tile", text="name", show_transport="bool"),
    "ResourceGathering": dict(sources="*id", rates="*rate", base_range="float", precedence="int",
                              restrict="bool", split="bool", display_range="bool", show_resources="bool"),
    "Workplace": dict(workers="int", shifts="empty", default_rigors="bool", delay="interval",
                      statuses="*name", multipliers="empty", employment="*+employment"),
    "Abilities": dict(abilities="*id"),
    "BuildingEconomics": dict(construction="*amount", activation="*amount", repair="*amount", upkeep="empty",
                              refund="?float", turn_off="bool"),
    "PlaceForAgent": dict(points="*+point", shelter="int", destroy_empty="bool", never_assigned="bool",
                          never_timeout="interval", timeout_enabled="bool", timeout="interval",
                          automaton="bool", work_labels="*id", home_labels="*id", story_labels="*id",
                          ignore_distance="bool"),
    "Building": dict(categories="*id", temperature_type="int", temperature="id", automatic="bool",
                     length="?int", width="?float", instant="bool", always_valid="bool", free="bool",
                     streets="bool", center="bool", rotation="bool", side="int", max_ring="?int",
                     min_ring="?int", construction="*requirement", conversion="*requirement",
                     deconstruction="*requirement", show="*requirement", build_time="interval",
                     build_point="null", constructible="bool", deconstructible="bool", last="bool",
                     rotatable="bool", blocking="bool", remove_time="interval", remove_point="null",
                     convert_point="null", conversions="empty", display="name", names="*name",
                     description="name", tech="name", popup="name", stay="name", icon="pair",
                     sfx="id", interior="tile", selection="name", title="name", areas="bool",
                     params="empty", height="bool", compound="bool", bending="?float")
}
SCHEMAS.update({
    "schedule": dict(start="time", end="time", closes_empty="bool"),
    "rate": dict(resource="id", rate="interval", batch="int"),
    "employment": dict(group="id", requirements="*requirement", shutdown="bool"),
    "space": dict(id="id", minimum="int", maximum="int", conditions="label_group"),
    "point": dict(id="id", statuses="*name", activity="id", effects="*id", conditions="int",
                  min_radius="float", max_radius="float", closed="bool", override_temperature="bool",
                  hope="float", reason="id", spaces="*+space", clear="bool", heat="bool", active="bool",
                  transfer="bool", existence="*requirement", activation="*requirement", update="bool",
                  schedule="?schedule", show="bool", inside="bool", tag="id", description="name", disabled="name")
})
REQUIREMENTS = dict(society.POLY["requirement"])
for key, extra in {
    "ActiveModifier": dict(modifier="id"), "Technology": dict(technology="id"),
    "Building": dict(building="id", comparison="int", count="int", active="bool", constructed="bool")
}.items():
    REQUIREMENTS["Frostpunk"+key+"Requirement"] = dict(error="id", error_text="name", **extra)
TEMPLATES = {"Frostpunk"+key+"ComponentTemplate": dict(id="id", **spec)
             for key, spec in COMPONENTS.items()}
SCHEMAS.update(TEMPLATES)
SCHEMAS.update(REQUIREMENTS)
POLY = {"timeline": {SIMPLE, COMPOSITE}, "component": TEMPLATES, "requirement": REQUIREMENTS}
SMALL = {"byte": "<B", "short": "<H"}


def clock(obj):
    check(0 <= obj["hour"] < 24 and 0 <= obj["minute"] < 60, "hora fuera de rango")


class Reader(society.Decoder):
    def get(self, kind, depth=0):
        at = self.pos
        if kind in SMALL:
            fmt = SMALL[kind]
            return struct.unpack(fmt, self.take(struct.calcsize(fmt)))[0]
        if kind in POLY:
            cls = self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            return dict(self.get(cls, depth+1), kind=cls, at=at)
        if kind not in SCHEMAS:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        obj = {}
        for field, codec in SCHEMAS[kind].items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind == "time":
            clock(obj)
        if "id" in obj or kind in REQUIREMENTS:
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    def child(codec, value):
        return encode(codec, value, depth+1)

    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(child(kind[1:], x) for x in obj)
    if kind.startswith("+"):
        return b"\1" + child(kind[1:], obj)
    if kind.startswith("?"):
        return b"\0" if obj is None else b"\1" + child(kind[1:], obj)
    if kind == "time":
        clock(obj)
    if kind in SMALL:
        return struct.pack(SMALL[kind], obj)
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        return string(cls) + child(cls, obj)
    if kind in SCHEMAS:
        return b"".join(child(codec, obj[k]) for k, codec in SCHEMAS[kind].items())
    return society.encode(kind, obj, depth)


ZERO = "0"*32
LINKS = ("events", "unlocks", "weather", "technologies", "resources", "capacities",
         "buildings", "populations", "laws", "cities", "worlds")
OPTIONAL = dict(appearance="appearances", acts="acts", overrides="overrides", labels="labels")


def targets(row):
    for table in LINKS:
        for key in row[table]:
            yield table, key
    for field, table in OPTIONAL.items():
        if row[field] != ZERO:
            yield table, row[field]


def indexes(model):
    return {table: society.index(model[table]) for table in TABLES}


def validate(model):
    idx = indexes(model)
    for field, table in (("story", "scenarios"), ("default_population", "populations"),
                         ("default_city", "cities"), ("default_world", "worlds")):
        check(model[field] in idx[table], field)
    for row in model["scenarios"]:
        check(row["name"], "escenario sin nombre")
        for table, key in targets(row):
            # Algunas fuentes históricas declaran enlaces a tablas aún incompletas.
            check(key != ZERO, f"referencia nula en {table}")
    for item in model["weather"]:
        for group in item.get("components", []):
            for key in group:
                check(key in idx["weather"], "componente de clima")
    for group in model["acts"]:
        for act in group["acts"]:
            for key in act["weather"]:
                check(key in idx["weather"], "clima de acto")
    for world in model["worlds"]:
        for variant in world["variations"]:
            for group in [variant, *variant["dynamic"]]:
                for key in group["tables"]:
                    check(key in idx["randomization"], "tabla del mapa")
    return model


def parse(data, custom=False):
    q = Reader(data)
    model = q.get("custom" if custom else "config")
    q.end()
    return model if custom else validate(model)


def serialize(model, custom=False):
    return encode("custom", model) if custom else encode("config", validate(model))
