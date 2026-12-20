"""FrostSerializer F4. Economía y niveles de vapor en orden de archivo."""
import tree_scenarios as scenarios
import tree_society as society
from tree_tables import check, u

SPECIAL = ("coal", "food_rations", "raw_food", "steel", "wood", "steam_core",
           "wooden_materials", "steam_tools", "steel_plates")
DEPOT = "FrostpunkUndesignatedResourceDepotComponentTemplate"
SCHEMAS = {
    "economy": dict(steam="*+steam_level", generator="generator", goods="*+good",
                    special="special", settings="settings"),
    "steam_level": dict(name="name", id="id", requirements="*requirement", cost="*amount",
                        stress="float", minimum="float", inclusive="bool", heat="int", upkeep="float",
                        target="name", highest="name", display="name", description="name",
                        upkeep_text="name", color="hdr", display_requirements="*requirement"),
    "generator": dict(maximum="float", color="hdr", off_error="id"),
    "hdr": dict(packed="bytes4", intensity="float"),
    "good": dict(name="name", id="id", initial="int", cap="int", show="*requirement",
                 display="name", text_icon="wide", color="hdr", tech_text="name", popup="name",
                 low_text="name", out_text="name", icon="tile", precision="?int", shortage="int",
                 low="int", high="int", notify_out="bool", shortage_time="interval",
                 low_time="interval", high_time="interval", analytics="name", earned="name", spent="name"),
    "special": dict.fromkeys(SPECIAL, "id"),
    "settings": dict(upkeep_period="float", cancel_refund="float", dismantle_refund="float",
                     salvage_refund="float", history="interval", average="interval", almost_full="float"),
    DEPOT: dict(component="id", designations="*amount")
}


class Reader(scenarios.Reader):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "bytes4":
            return self.take(4).hex()
        if kind == "wide":
            for _ in range(4097):
                if self.take(2) == b"\0\0":
                    return self.data[at:self.pos-2].decode("utf-16le")
            raise ValueError(f"UniString demasiado larga en {at}")
        if kind not in SCHEMAS:
            return super().get(kind, depth)
        check(depth < 60, "profundidad")
        row = {}
        for field, codec in SCHEMAS[kind].items():
            try:
                row[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if "id" in row:
            row.update(at=at, end=self.pos)
        return row


def encode(kind, row, depth=0):
    check(depth < 60, "profundidad")
    if kind == "bytes4":
        data = bytes.fromhex(row)
        check(len(data) == 4, "color")
        return data
    if kind == "wide":
        data = row.encode("utf-16le")
        check("\0" not in row and len(data) <= 8192, "UniString")
        return data + b"\0\0"
    if kind.startswith("*"):
        check(len(row) <= society.LIMIT, "contador")
        return u(len(row)) + b"".join(encode(kind[1:], x, depth+1) for x in row)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], row, depth+1)
    if kind in SCHEMAS:
        return b"".join(encode(codec, row[field], depth+1) for field, codec in SCHEMAS[kind].items())
    return scenarios.encode(kind, row, depth)


def validate(model):
    goods = society.index(model["goods"])
    check(goods and model["steam"], "tabla vacía")
    society.index(model["goods"] + model["steam"])
    links = [model["special"][k] for k in SPECIAL if model["special"][k] != scenarios.ZERO]
    check(len(set(links)) == len(links) and set(links) <= goods.keys(), "recurso especial")
    settings = model["settings"]
    check(0 < settings["almost_full"] <= 1, "umbral de capacidad")
    check(model["generator"]["maximum"] > 0, "máximo de vapor")
    intervals = [settings["history"], settings["average"]]
    for g in goods.values():
        check(g["name"] and g["initial"] >= 0 and g["cap"] > 0, "recurso o capacidad")
        check(g["precision"] is None or g["precision"] >= 0, "precisión")
        intervals.extend(g[k] for k in ("shortage_time", "low_time", "high_time"))
    for t in intervals:
        check(t["unit"] in (0, 1, 2) and t["value"] >= 0, "intervalo")
    for s in model["steam"]:
        check(s["name"] and s["upkeep"] >= 0, "nivel de vapor")
        for cost in s["cost"]:
            check(cost["resource"] in goods and cost["amount"] > 0, "coste de activación")
    for n in society.walk(model):
        if "operator" in n:
            op = n["operator"]
            check(op in (0, 1, 2) and (op != 2 or len(n["children"]) == 1), "operador o aridad")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("economy")
    q.end()
    return validate(model)


def serialize(model):
    return encode("economy", validate(model))
