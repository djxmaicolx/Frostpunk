"""FrostSerializer F4. Esquema de Environment en orden de archivo."""
import agent_statistics as agent
import society
from tables import check, u

ZERO = agent.ZERO
SCENES = ("Common", "City")
TABLES = dict(temperatures="temperature", weathers="weather", visuals="visual", zooms="zoom")
LEGACY = dict(fse="id", layer="name", cameras="*camera", wind="vector", strength="float", zoom="id")
SETTINGS = dict(fse="id", layer="name", scene="int", cameras="*camera", wind="vector", strength="float", zoom="id")
SCHEMAS = {
    "environment": dict(change_time="time", advance="interval", effect_flag="id", damage_flag="id",
                        icons="name", grid="pair", coverage="float", loss="id", pause_speed="float",
                        full_height="float", zero_height="float", default="id", celsius="float", step="float",
                        temperatures="*+temperature", panel="interval", up_text="*name", down_text="*name",
                        storm_panel="interval", storm_text="name", storm_today="name", down_icons="*tile",
                        up_icons="*tile", storm_icon="tile", show="interval", blink="interval", notify="interval",
                        requirements="*requirement", cooling="*camera", warming="*camera", weathers="*+weather",
                        visuals="*+visual", zooms="*+zoom", water="name"),
    "weather": dict(**agent.HEAD, earliest="interval", weight="float", storm="bool", statuses="*name",
                    reset_speed="bool", growth="float", intensity="float", radius="float", amount="uint",
                    offset="int", period="interval", death_min="interval", illness_min="interval",
                    death="float", illness="float", end_illness="float", upkeep="*upkeep", ambient="id",
                    element="name", tooltip="name", display="name", description="name", icon="pair",
                    notification="name", requirements="*requirement", visual="id", legacy="legacy"),
    "legacy": LEGACY,
    "upkeep": dict(resource="id", multiplier="float"),
    "visual": dict(**agent.HEAD, **SETTINGS, mask="float", fade="float", cities="*city_visual"),
    "city_visual": dict(allowed="*id", **SETTINGS),
    "camera": dict(template="id", position="vector", rotation="vector", keep_rotation="bool",
                   aspect="bool", spawn="?float", speed="?float", display="name"),
    "zoom": dict(**agent.HEAD, parameters="*parameter"),
    "parameter": dict(time_of_day="id", altitude="name", effect="camera")
}


class Reader(agent.Reader):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "uint":
            return int.from_bytes(self.take(4), "little")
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
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], obj, depth+1)
    if kind == "uint":
        check(type(obj) is int and 0 <= obj < 2**32, "entero sin signo")
        return u(obj)
    if kind in SCHEMAS:
        return b"".join(encode(codec, obj[k], depth+1) for k, codec in SCHEMAS[kind].items())
    return agent.encode(kind, obj, depth)


def settings(model):
    for visual in model["visuals"]:
        yield visual
        yield from visual["cities"]


def cameras(model):
    yield from model["cooling"]
    yield from model["warming"]
    for row in settings(model):
        yield from row["cameras"]
    for weather in model["weathers"]:
        yield from weather["legacy"]["cameras"]
    for zoom in model["zooms"]:
        for item in zoom["parameters"]:
            yield item["effect"]


def validate(model):
    idx = {key: society.index(model[key]) for key in TABLES}
    check(model["default"] in idx["temperatures"], "nivel térmico por defecto")
    check(model["step"] > 0 and 0 <= model["coverage"] <= 1, "escala o cobertura")
    for row in settings(model):
        check(row["scene"] in range(len(SCENES)), "escena de efectos")
        check(row["zoom"] == ZERO or row["zoom"] in idx["zooms"], "zoom de visual")
    for row in model["weathers"]:
        check(row["visual"] in idx["visuals"] or (not idx["visuals"] and row["visual"] == ZERO),
              "conjunto visual de clima")
        zoom = row["legacy"]["zoom"]
        check(zoom == ZERO or zoom in idx["zooms"], "zoom heredado")
        check(all(0 <= row[k] <= 1 for k in ("death","illness","end_illness")), "probabilidad exterior")
    for node in society.walk(model):
        if node["kind"] == "FrostpunkCompositeRequirement":
            op = node["operator"]
            check(op in (0, 1, 2) and (op != 2 or len(node["children"]) == 1), "operador o aridad")
        else:
            check(node["kind"] == "FrostpunkUnlockRequirement", "requisito fuera de perfil")
    return model


def degrees(model, offset):
    # El desplazamiento del clima es relativo al nivel por defecto. No se satura.
    return model["celsius"] + model["step"]*offset


def parse(data):
    q = Reader(data)
    model = q.get("environment")
    q.end()
    return validate(model)


def serialize(model):
    return encode("environment", validate(model))
