"""FrostSerializer F4. Producción y extracción en orden de archivo."""
import agent_statistics
import scenarios
import society
from tables import check, string, u

ZERO = "0"*32
HEAD = dict(name="name", id="id", requirements="*requirement", display="name", description="name",
            tech_text="name", popup="name", icon="tile", visible="bool", hide_locked="bool")
PRODUCTS = {
    "FrostpunkResourceProduct": dict(resource="id", amount="int"),
    "FrostpunkGatherableResourceProduct": dict(amount="int", template="id", marker="id", collision="bool"),
    "FrostpunkFoodRationProduct": dict(amount="int", quality="int"),
    "FrostpunkAgentProduct": dict(social_class="id", statistics="id", min_radius="float",
                                 max_radius="float", marker="id")
}
TABLES = ("production","extraction")
QUALITY = agent_statistics.ENUMS["eFoodQuality"][1]
COMPONENTS = {
    "FrostpunkProductionComponentTemplate": dict(component="id", recipes="*id", drop_off="bool", delay="interval",
        force_replace="bool", start_empty="bool", evenly="bool", search="bool", switch="bool",
        queue="bool", progress="bool", confirm="bool"),
    "FrostpunkResourceExtractionComponentTemplate": dict(component="id", recipes="*id", drop_off="bool"),
    # Solo la cabecera de la fuente, hasta el enlace al recurso.
    "FrostpunkResourceSourceComponentTemplate": dict(component="id", resource="id")
}
SCHEMAS = {
    **COMPONENTS,
    "blueprints": dict(production="*+production", extraction="*+extraction"),
    "production": dict(**HEAD, products="*product", effects="*effect", cost="*amount", duration="interval",
                       processing="bool", upgrades="*id", upfront="bool", details="name"),
    "extraction": dict(**HEAD, rate="interval", batches="bool"),
    **{cls:dict(steps="int", **fields) for cls,fields in PRODUCTS.items()}
}


class Reader(scenarios.Reader):
    def get(self, kind, depth=0):
        at = self.pos
        if kind == "product":
            cls = self.string()
            check(cls in PRODUCTS, f"producto desconocido {cls!r} en {at}")
            return dict(self.get(cls,depth+1), kind=cls, at=at, end=self.pos)
        if kind not in SCHEMAS:
            return super().get(kind,depth)
        check(depth < 60, "profundidad")
        row = {}
        for field,codec in SCHEMAS[kind].items():
            try:
                row[field] = self.get(codec,depth+1)
            except ValueError as exc:
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if "id" in row:
            row.update(at=at,end=self.pos)
        return row


def encode(kind, row, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(row) <= society.LIMIT, "contador")
        return u(len(row)) + b"".join(encode(kind[1:],x,depth+1) for x in row)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:],row,depth+1)
    if kind == "product":
        cls = row["kind"]
        check(cls in PRODUCTS, "producto desconocido")
        return string(cls) + encode(cls,row,depth+1)
    if kind in SCHEMAS:
        return b"".join(encode(codec,row[k],depth+1) for k,codec in SCHEMAS[kind].items())
    return scenarios.encode(kind,row,depth)


def validate(model):
    check(all(model[k] for k in TABLES), "tabla vacía")
    society.index(x for k in TABLES for x in model[k])
    production = society.index(model["production"])
    for table in TABLES:
        for x in model[table]:
            check(x["name"], "nombre ausente")
            value = x["rate" if table == "extraction" else "duration"]
            check(value["unit"] == 2 and value["value"] > 0, "tasa o intervalo fuera del perfil")
    for x in production.values():
        check(x["products"], "receta sin productos")
        check(all(k in production and k != x["id"] for k in x["upgrades"]), "mejora sin destino")
        check(all(z["amount"] > 0 and z["resource"] != ZERO for z in x["cost"]), "coste")
        for p in x["products"]:
            check(p["kind"] in PRODUCTS and p["steps"] > 0, "producto o frecuencia")
            check(p.get("amount",1) > 0, "cantidad")
            check(p.get("quality",0) in range(len(QUALITY)), "calidad de comida")
            check(p.get("resource") != ZERO and p.get("template") != ZERO, "destino de producto")
            if "min_radius" in p:
                check(0 <= p["min_radius"] <= p["max_radius"], "radio de aparición")
    for n in society.walk(model):
        if n["kind"] == "FrostpunkCompositeRequirement":
            op = n["operator"]
            check(op in (0,1,2) and (op != 2 or len(n["children"]) == 1), "operador o aridad")
        elif n["kind"] == "FrostpunkTimedEffect":
            for k in ("delay","spread"):
                check(n[k]["unit"] in (0,1,2) and n[k]["value"] >= 0, "tiempo del efecto")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("blueprints")
    q.end()
    return validate(model)


def serialize(model):
    return encode("blueprints",validate(model))
