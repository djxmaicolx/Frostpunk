"""Árbol de recetas del perfil macOS. El escritor sólo devuelve bytes en memoria."""
import hashlib
import math
from pathlib import Path
import struct
import sys

import recipe_reader as r
import recipe_roundtrip as w

PREFIXES = {r.PREFIX_HASH, "2f149e47745cbb0d176c8cc5d369db4d297bad3a60aa4e150a24aa034fd2e97e"}
EDITOR = r.spec("HierarchyViewLoc|LayoutViewLoc|LayoutElementSnapValue|LayoutMarginSnapValue", "v v i i")
SOUND = r.spec("Event id|Sound entry raw|Sound", "u x16 n")
# «Editor cell text» (flags 0x6000) no ocupa bytes en las columnas observadas.
COLUMN = r.spec(
    "Name|Text|Localized|Visible|Width|Header horizonstal alignment|"
    "Cell horizonstal alignment|Header font|Header font size|Cell font|Cell font size",
    "n n b b i u u n i n i")
EXTRA = {
    "UITextInputRecipe": r.DERIVED["UITextRecipe"] + r.spec(
        "Max input length|Can select text|Unselectable by tap|Limit to width", "u b b b"),
    "UICanvasRecipe": r.spec(
        "Virtual size|Show test|Line width|Line smoothness|Point width|Point smoothness", "v b f f f f"),
    "UIRoundedRectRecipe": r.spec("Corner texture|Corner radius", "n f"),
    "UITableRecipe": r.spec(
        "Selection mode|Header visible|Header clickable|Scrollable|Table background color|"
        "Transparent table background|Child as custom content|Child as custom column|Columns|"
        "Column separator width|Table left padding|Table right padding|Child as custom header|"
        "Header top padding|Header bottom padding|Header background color|Transparent header background|"
        "Header font|Header font size|Header color|Child as custom row|Min row height|Max row height|"
        "Row background color|Highlighted row background color|Selected row background color|"
        "Even row background color|Highlighted even row background color|Selected even row background color|"
        "Transparent row background|Child as custom cell|Cell font|Highlighted cell font|Selected cell font|"
        "Cell font size|Cell color|Highlighted cell color|Selected cell color|Cell line breaking|"
        "Child as custom empty element|Empty element size equal to table size",
        "u b b b c b n n columns f f f n f f c b n u c n f f c c c c c c b n n n n u c c c b n b")
}
DERIVED = r.DERIVED | EXTRA


class Cursor(r.Cursor):
    def floats(self, n):
        # Un NaN señalizador puede cambiar al convertirse en float de Python.
        start = self.pos
        values = super().floats(n)
        return [{"bits_le": self.data[start+4*i:start+4*i+4].hex()} if isinstance(v, str) else v
                for i, v in enumerate(values)]

    def field(self, kind):
        if kind == "columns":
            return [self.column() for _ in range(self.count())]
        return super().field(kind)

    def column(self):
        start = self.pos
        if not self.boolean():
            self.fail("columna nula")
        props = self.fields(COLUMN)
        return dict(offset=start, end=self.pos, properties=props)

    def node(self, depth=0):
        if depth > r.MAX_DEPTH + 1:
            self.fail("profundidad")
        start = self.pos
        cls = "UIScreenRecipe" if not depth else self.name()
        if depth and cls not in DERIVED:
            self.fail(f"clase de receta desconocida {cls!r}")
        name = self.name()
        props = self.fields(r.BASE_PREFIX)
        presets = [r.preset(self, start) for _ in range(self.count())]
        children = [self.node(depth+1) for _ in range(self.count())]
        tail = self.pos
        more, events, sounds, animations = r.base_tail(self)
        props.update(more)
        derived = self.pos
        node = dict(offset=start, class_name=cls, name=name, properties=props, presets=presets,
                    children=children, events=events, sounds=sounds, animations=animations,
                    tail_offset=tail, derived_offset=derived)
        if depth:
            props.update(self.fields(DERIVED[cls]))
        else:
            for axis in ("horizontal", "vertical"):
                node[axis] = [self.field("i") for _ in range(self.count())]
        node["end"] = self.pos
        return node


def parse(data):
    q = Cursor(data)
    guid = q.take(16).hex()
    if q.u32() != 10 or q.u32() != r.MAGIC:
        q.fail("cabecera UI")
    prefix = q.take(78)
    if hashlib.sha256(prefix).hexdigest() not in PREFIXES:
        q.fail("prefijo de entidad desconocido")
    editor = q.fields(EDITOR)
    if not q.boolean():
        q.fail("falta la pantalla")
    screen = q.node()
    if q.pos != len(data):
        q.fail("sobran bytes")
    return dict(guid=guid, prefix=prefix.hex(), editor=editor, screen=screen)


def has_bits(value):
    if isinstance(value, list):
        return any(has_bits(v) for v in value)
    return isinstance(value, dict) and "bits_le" in value


def float32(v):
    if isinstance(v, dict):
        raw = bytes.fromhex(v["bits_le"])
        if len(raw) != 4 or math.isfinite(struct.unpack("<f", raw)[0]):
            raise ValueError("patrón no finito inválido")
        return raw
    if not math.isfinite(v):
        raise ValueError("faltan bits del flotante")
    return struct.pack("<f", v)


def field(kind, item):
    v = item["value"]
    if kind == "columns":
        return w.seq(v, lambda x: b"\1" + fields(COLUMN, x["properties"]))
    if kind == "f":
        return float32(v)
    if kind in ("v", "v2"):
        if len(v) != (4 if kind == "v" else 2):
            raise ValueError("dimensión")
        return b"".join(map(float32, v))
    return w.field(kind, item)


def fields(spec, props):
    return b"".join(field(k, props[key]) for key, k in spec)


def serialize(tree):
    seen = set()

    def unique(x):
        if x["offset"] in seen:
            raise ValueError("identidad repetida")
        seen.add(x["offset"])

    def preset(x, owner):
        unique(x)
        if x["owner_offset"] != owner:
            raise ValueError("propietario de preset incorrecto")
        cls, props = x["class_name"], x["properties"]
        return (w.name(cls) + w.name(x["name"]) + fields(r.PRESET_BASE, props)
                + w.seq(x["active_properties"], w.name) + fields(r.PRESET_DERIVED[cls], props))

    def node(x, depth=0):
        unique(x)
        cls, props = x["class_name"], x["properties"]
        if depth > r.MAX_DEPTH + 1 or (cls not in DERIVED if depth else cls != "UIScreenRecipe"):
            raise ValueError("clase o profundidad")
        if x["events"].keys() - set(r.EVENT_NAMES):
            raise ValueError("evento desconocido")
        data = (w.name(cls) if depth else b"") + w.name(x["name"]) + fields(r.BASE_PREFIX, props)
        data += w.seq(x["presets"], lambda p: preset(p, x["offset"]))
        data += w.seq(x["children"], lambda child: node(child, depth+1))
        data += fields(r.BASE_TAIL, props) + b"".join(w.event(x["events"].get(k)) for k in r.EVENT_NAMES)
        data += w.seq(x["sounds"], lambda s: fields(SOUND, s))
        data += w.seq(x["animations"], lambda a: w.name(a["name"]) + w.anim(a))
        if depth:
            return data + fields(DERIVED[cls], props)
        return data + w.seq(x["horizontal"], w.i) + w.seq(x["vertical"], w.i)

    guid, prefix = bytes.fromhex(tree["guid"]), bytes.fromhex(tree["prefix"])
    if len(guid) != 16 or hashlib.sha256(prefix).hexdigest() not in PREFIXES:
        raise ValueError("cabecera o prefijo incorrecto")
    return guid + w.u(10) + w.u(r.MAGIC) + prefix + fields(EDITOR, tree["editor"]) + b"\1" + node(tree["screen"])


def walk(node):
    yield node
    for child in node["children"]:
        yield from walk(child)
