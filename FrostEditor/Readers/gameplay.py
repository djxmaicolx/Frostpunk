from collections import Counter, defaultdict

from dataclasses import dataclass

import struct

from catalog import archive, read_one

import buildings

import construction

import stocks

import blueprints

import economy

from tables import check, string

GATHER = "FrostpunkResourceGatheringComponentTemplate"

BLUEPRINTS = "configs/frostpunkblueprintsconfig.bin"

FLOAT_GROUPS = {"upkeep", "gathering"}

@dataclass(frozen=True)
class Block:
    path: str
    kind: str
    start: int
    end: int

    def read(self, raw):
        if self.path == BLUEPRINTS:
            return blueprints.parse(raw)
        lead = string(self.kind)
        check(raw.startswith(lead, self.start), "Clase de componente distinta")
        reader = buildings.Reader(raw, self.start + len(lead))
        row = reader.get(self.kind)
        check(reader.pos == self.end, "Longitud de componente distinta")
        return row

    def encode(self, row):
        if self.path == BLUEPRINTS:
            return blueprints.serialize(row)
        return string(self.kind) + buildings.encode(self.kind, row)

def field(row, route):
    for key in route[:-1]:
        row = row[key]
    return row, route[-1]

class Gameplay:
    def __init__(self, resources):
        version = construction.CURRENT
        check(version == stocks.CURRENT == "1.6.1", "Perfil de juego desconocido")
        sources = construction.resources()[version]
        inputs = stocks.resources()[version]
        _, idx, report = construction.decode(version, sources)
        _, _, stock, _ = stocks.decode(version, inputs)
        common = archive.read_index(resources / "common.idx")
        templates = archive.read_index(resources / "templates.idx")
        for key in ("buildings", "scenarios", "economy"):
            read_one(common, sources[key]["resolved"], sources[key]["sha"])
        recipes = read_one(common, BLUEPRINTS, inputs["blueprints"]["sha"])
        self.originals = {BLUEPRINTS: recipes}
        self.bindings = {}
        self.profile = {"FrostBuildings": {}, "FrostEconomy": {}}
        goods = {k: v["name"].lower().replace(" ", "_") for k, v in idx["goods"].items()}
        names = Counter(idx["templates"][k]["name"] for k in idx["entries"])

        decoded = {}

        def bind(target, block, group, resource, *route):
            if block not in decoded:
                decoded[block] = block.read(self.originals[block.path])
            obj, key = field(decoded[block], route)
            ident = (target["id"], group, resource)
            check(ident not in self.bindings and obj[key] > 0, "Campo ambiguo o no positivo")
            self.bindings[ident] = (block, route)
            target.setdefault(group, {})[resource] = obj[key]

        for guid, entry in idx["entries"].items():
            t = idx["templates"][guid]
            name = t["name"]
            if names[name] > 1:
                name += "@" + t["member"]
            check(name not in self.profile["FrostBuildings"], "Nombre de edificio ambiguo")
            path = t["path"]
            raw = read_one(templates, path, t["sha"])
            check(raw[:16].hex() == guid, "GUID de plantilla distinto")
            self.originals[path] = raw
            b = self.profile["FrostBuildings"][name] = dict(id=guid, enabled=entry["enabled"])
            e = dict(id=guid)
            c = t["components"]
            # Las sustituciones pertenecen a Scenarios, no a estas plantillas.
            for scenario in idx["scenarios"].values():
                changes = report["overrides"].get(scenario["overrides"], {}).get(guid)
                if changes:
                    b.setdefault("overrides", {})[scenario["name"]] = ",".join(sorted(changes))
            if "generator" not in c:
                component = c["building"]
                block = Block(path, buildings.BUILDING, component["at"], component["end"])
                bind(b, block, "construction", "hours", "build_time", "value")
            costs = c["economics"]
            block = Block(path, buildings.ECONOMICS, costs["at"], costs["end"])
            for group, target in (("construction", b), ("upkeep", e)):
                for n, item in enumerate(costs[group]):
                    bind(target, block, group, goods[item["resource"]], group, n, "amount")
            for table, kind, vector, group, tail in (
                ("depots", economy.DEPOT, "designations", "capacity", ("amount",)),
                ("gathering", GATHER, "rates", "gathering", ("rate", "value")),
            ):
                part = stock[table].get(guid)
                if part:
                    check(part["sha"] == t["sha"], "Perfil económico distinto")
                    block = Block(path, kind, part["at"], part["end"])
                    for n, item in enumerate(block.read(raw)[vector]):
                        bind(e, block, group, goods[item["resource"]], vector, n, *tail)
            if len(e) > 1:
                self.profile["FrostEconomy"][name] = e

        block = Block(BLUEPRINTS, "blueprints", 0, len(recipes))
        for n, row in enumerate(block.read(recipes)["production"]):
            e = dict(id=row["id"])
            for j, item in enumerate(row["cost"]):
                bind(e, block, "consumption", goods[item["resource"]], "production", n, "cost", j, "amount")
            for j, item in enumerate(row["products"]):
                if item["kind"] == "FrostpunkFoodRationProduct":
                    resource = "food_rations"
                elif item["kind"] == "FrostpunkResourceProduct":
                    resource = goods[item["resource"]]
                else:
                    continue
                bind(e, block, "production", resource, "production", n, "products", j, "amount")
                e.setdefault("steps", {})[resource] = item["steps"]
            if len(e) > 1:
                name = "recipe/" + row["name"]
                check(name not in self.profile["FrostEconomy"], "Nombre de receta ambiguo")
                self.profile["FrostEconomy"][name] = e

    def compile(self, changes):
        """Recalcular desde los originales. Ningún destino ni offset procede de Lua."""
        grouped, seen = defaultdict(list), set()
        for guid, group, resource, before, after in changes:
            ident = (guid, group, resource)
            check(ident in self.bindings and ident not in seen, "Campo desconocido o duplicado")
            seen.add(ident)
            block, route = self.bindings[ident]
            check(type(after) in (float, int) and 0 < after <= 16777215, "Cantidad fuera de rango")
            if group in FLOAT_GROUPS or resource == "hours":
                after = struct.unpack("<f", struct.pack("<f", after))[0]
                check(after >= 2**-126, "Intervalo no representable")
            else:
                check(int(after) == after, "Cantidad fraccionaria")
                after = int(after)
            grouped[block].append((route, before, after))

        candidates = {}
        ends = {}
        for block in sorted(grouped, key=lambda x: (x.path, x.start)):
            raw = self.originals[block.path]
            check(ends.get(block.path, 0) <= block.start < block.end <= len(raw), "Solapamiento")
            ends[block.path] = block.end
            row = block.read(raw)
            check(block.encode(row) == raw[block.start:block.end], "Reconstrucción base distinta")
            undo = []
            for route, before, after in grouped[block]:
                obj, key = field(row, route)
                check(obj[key] == before, "Valor de partida distinto")
                undo.append((route, obj[key], after))
                obj[key] = after
            encoded = block.encode(row)
            check(len(encoded) == block.end - block.start, "Cambio de longitud")
            out = candidates.get(block.path, raw)
            out = out[:block.start] + encoded + out[block.end:]
            # Releer y deshacer los únicos campos autorizados debe recuperar cada byte.
            trial = block.read(out)
            for route, before, after in undo:
                obj, key = field(trial, route)
                check(obj[key] == after, "Valor de salida distinto")
                obj[key] = before
            check(block.encode(trial) == raw[block.start:block.end], "Cambio colateral")
            candidates[block.path] = out
        return candidates

def startup_profile(gameplay, resources):
    """Derivar posiciones del serializador. Ninguna posición se acepta desde un mod."""
    import hashlib
    profile = {"members": {}, "fields": {}, "indices": {}}
    indices = {}
    for family in ("common", "templates"):
        indices[family] = archive.read_index(resources/(family+".idx"))
        profile["indices"][family] = hashlib.sha256((resources/(family+".idx")).read_bytes()).hexdigest()
    occupied = set()
    for ident, (block, route) in gameplay.bindings.items():
        path = block.path
        raw = gameplay.originals[path]
        key = f"{archive.murmur2(path.encode()):08x}"
        family = "common" if path == BLUEPRINTS else "templates"
        digest = hashlib.sha256(raw).hexdigest()
        if key not in profile["members"]:
            dat, index = indices[family]
            (size, expanded, offset, flag), = index[int(key,16)]
            with dat.open("rb") as stream:
                stream.seek(offset)
                stored = stream.read(size)
            check(len(stored) == size and expanded == len(raw) and flag == 1, "Perfil comprimido distinto")
            profile["members"][key] = [family, digest, hashlib.sha256(stored).hexdigest()]
        check(profile["members"][key][:2] == [family,digest], "Colisión de miembro")
        row = block.read(raw)
        obj, field_name = field(row, route)
        original = obj[field_name]
        fmt = "<f" if ident[1] in FLOAT_GROUPS or ident[2] == "hours" else "<i"
        # Dos valores cuyas representaciones difieren en los cuatro bytes.
        variants = []
        for bits in (b"\x01\x02\x03\x3f", b"\x04\x05\x06\x40"):
            obj[field_name] = struct.unpack(fmt, bits)[0]
            variants.append(block.encode(row))
        start, end = block.start, block.end
        delta = [i for i, (a, b) in enumerate(zip(*variants)) if a != b]
        check(len(delta) == 4 and delta[-1]-delta[0] == 3, "Campo sin intervalo único")
        offset = start + delta[0]
        check(not any((key, i) in occupied for i in range(offset, offset+4)), "Campos solapados")
        occupied.update((key, i) for i in range(offset, offset+4))
        check(raw[offset:offset+4] == struct.pack(fmt, original), "Base inesperada")
        check(variants[0] == raw[start:offset] + b"\x01\x02\x03\x3f" + raw[offset+4:end],
              "Cambio fuera del escalar")
        profile["fields"][".".join(ident)] = [key, offset, fmt, original]
    return profile
