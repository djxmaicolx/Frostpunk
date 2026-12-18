#!/usr/bin/env python3
"""Read-only, sequential UI BinaryTemplate reader for the R1 corpus.

Scope: type 10, magic 0x2cd912ff, known EntityTemplate prefix. The prefix
and the 16-byte sound entry links are kept opaque; the observed UI layout
is decoded with bounded reads. Not a writer or a general engine serializer.
"""
import argparse, csv, hashlib, json, math, struct, zipfile
from pathlib import Path

MAGIC=0x2CD912FF
PREFIX_HASH="fc3c04518850a51901ffd394a5d1f05e7dab7c0ff855e47c4ef155eda57c61c0"
MAX_COUNT=100000
MAX_DEPTH=100
class DecodeError(ValueError): pass

class Cursor:
    def __init__(self,data):
        self.data=data
        self.pos=0
    def fail(self,msg):
        raise DecodeError(f"{msg} at 0x{self.pos:x}")
    def take(self,n):
        if n<0 or n>len(self.data)-self.pos:
            self.fail(f"truncated read ({n} bytes)")
        s=self.pos
        self.pos+=n
        return self.data[s:self.pos]
    def u8(self):
        return self.take(1)[0]
    def boolean(self):
        v=self.u8()
        if v>1: self.fail(f"unsupported boolean {v}")
        return bool(v)
    def u32(self):
        return struct.unpack("<I",self.take(4))[0]
    def count(self):
        n=self.u32()
        if n>MAX_COUNT or n>len(self.data)-self.pos:
            self.fail(f"invalid or unsupported collection count {n}")
        return n
    def cstring(self):
        e=self.data.find(b"\0",self.pos,min(len(self.data),self.pos+4097))
        if e<0:self.fail("unterminated or oversized string")
        return self.take(e-self.pos+1)[:-1].decode("utf-8","surrogateescape")
    def name(self):
        return self.cstring() if self.boolean() else None
    def floats(self,n):
        data=self.take(4*n)
        vals=struct.unpack("<"+"f"*n,data)
        return [v if math.isfinite(v) else str(v) for v in vals]
    def field(self,kind):
        if kind=="n": return self.name()
        if kind=="b": return self.boolean()
        if kind=="u": return self.u32()
        if kind=="i": return struct.unpack("<i",self.take(4))[0]
        if kind=="f": return self.floats(1)[0]
        if kind=="v": return self.floats(4)
        if kind=="v2": return self.floats(2)
        if kind=="c": return self.take(8).hex()
        if kind=="x16": return self.take(16).hex()
        if kind=="e1": return self.u8()
        self.fail(f"unknown codec {kind}")
    def fields(self,spec):
        result={}
        for name,kind in spec:
            p=self.pos
            value=self.field(kind)
            result[name]={"offset":p,"end":self.pos,"value":value}
        return result

def spec(names,kinds):
    a=names.split("|") if names else []
    b=kinds.split()
    if len(a)!=len(b):raise RuntimeError("internal schema mismatch")
    return list(zip(a,b))

BASE_PREFIX=spec("Position|Rotation|Size|Scale|Dock|Color|Color mode|Blend mode|Anchor|Anchor by|Aspect awareness|Aspect scaling|Anchor left|Anchor top|Anchor right|Anchor bottom|Anchor no resize","v v v v u c u u v u u u b b b b b")
BASE_TAIL=spec("Disabled|Hidden|Ignore layout|FreezedLayout|Modal|Selection frame|Outline|Prefab|Tooltip|Tooltip localized|Displayed shortcut|User Tag|Class name|UIElement visibility|UIElement visibility max quality level|Lock rotation|Transparent|Focusable with mouse|Focusable with gamepad|Clickable with gamepad|Clip children|Clip children (Stencil)|Auto layout","u b b b u v u n n b i n n u u b b b b b b b b")
EVENT_NAMES=["OnShow","OnHide","OnEnable","OnSelect","OnUnselect","OnHighlight","OnSHighlight","OnPress","OnUnPress","OnFocus","OnDisable","OnDSelect","OnDUnselect","OnDHighlight","OnDSHighlight","OnDPress","OnDUnPress","OnDFocus"]
PICTURE=spec("Texture|Texture reference size|Trilinear texture filtering|Clamp U|Clamp V|Tile index X|Tile index Y|Tile count X|Tile count Y|Mapping scale X|Mapping scale Y|Mapping offset X|Mapping offset Y|CornerColor0|CornerColor1|CornerColor2|CornerColor3|Render gathering channel|Mip map offset|Mask mode|Alpha test threshold|Replace color with blur|Blur softness|Blur saturation|Use scene blur|Blur refraction power","n v2 b b b u u u u f f f f c c c c i i u f b f f b f")
DERIVED={
    "UIElementRecipe":[],
    "UITextRecipe":spec("Font|Font size|Text|Horizontal alignment|Vertical alignment|Bottom color|Character spacing|Line spacing|New line spacing|Upper case|Localized|Auto property|Wrap text|Line breaking|Adjust width|Adjust height|Outline width|Outline sharpness|Outline color|Shadow position|Shadow color|Shadow outline sharpness|Debug box|Do not replace","n u n u u c f f f b b n b b b b f f c v c f b b"),
    "UIPictureRecipe":PICTURE,
    "UIButtonRecipe":PICTURE+spec("Bi-state","b"),
    "UILayoutRecipe":spec("Layout Type|Orientation|Alignment|Cell alignment|Wrap|Use content size|Ignore hidden children in layout|Custom horizontal offset|Custom vertical offset|Left|Right|Top|Bottom|Horizontal|Vertical","u u u u b b b f f f f f f f f"),
    "UITemplateViewRecipe":spec("Use legacy rendering|Mask mode|Use inverse mask|Full screen mode|Template name|Local position|Local rotation|Local scale|Start immediately|Camera bone name|Shader preset|Ortho projection|Use FOV|FOV|No FOV scale|Z-near|Z-far|Scene parameters template","b b b b n v v v b n n b b f f f f n"),
    "UIExternRecipe":spec("Recipe template|Sub recipe name|Use recipe size|Load template in editor|Create children in editor","n n b b b"),
    "UIScrollPaneRecipe":spec("Axes|Inertia|Elastic overflow limit|Elastic overflow resistance|Elastic overflow contraction rate|Enable clicking while scrolling|Reset offset on show","u f f f f b b"),
}
PRESET_BASE=spec("Hidden|Position|Size|Scale|Rotation|Color","b v v v v c")
PRESET_DERIVED={
    "UIElementPreset":[],
    "UITextPreset":spec("Text|Localized|Bottom color|Outline width|Outline color|Shadow color|Shadow position|Shadow outline sharpness|Outline sharpness","n b c f c c v f f"),
    "UIPicturePreset":spec("Texture|Tile index X|Tile index Y|Tile count X|Tile count Y","n u u u u"),
}
APPLY_PRESET=spec("Preset name|Time|Interpolation","n f e1")

def animation_body(q):
    flags=q.fields(spec("Loop|Block mouse input","b b"))
    entries=[q.fields(APPLY_PRESET) for _ in range(q.count())]
    return {"flags":flags,"presets":entries}

def event(q):
    start=q.pos
    length=q.u8()
    if not length:return None
    cls=q.take(length).decode("ascii","strict")
    if cls=="UIEventRecipeAnimation":
        body=animation_body(q)
    elif cls=="UIEventRecipePreset":
        body=q.fields(spec("Preset name|Time","n f"))
    else:q.fail(f"unsupported event class {cls!r}")
    return {"offset":start,"end":q.pos,"class_name":cls,"body":body}

def base_tail(q):
    props=q.fields(BASE_TAIL)
    events={}
    for name in EVENT_NAMES:
        value=event(q)
        if value is not None:events[name]=value
    sounds=[q.fields(spec("Event id|Sound entry raw|Sound","u x16 n")) for _ in range(q.count())]
    animations=[]
    for _ in range(q.count()):
        name=q.name()
        animations.append({"name":name,**animation_body(q)})
    return props,events,sounds,animations

def preset(q,owner):
    start=q.pos
    if not q.boolean():q.fail("null preset outside observed schema")
    cls=q.cstring()
    if cls not in PRESET_DERIVED:q.fail(f"unsupported preset class {cls!r}")
    name=q.name()
    props=q.fields(PRESET_BASE)
    active=[q.name() for _ in range(q.count())]
    props.update(q.fields(PRESET_DERIVED[cls]))
    return {"offset":start,"end":q.pos,"class_name":cls,"name":name,
            "owner_offset":owner,"active_properties":active,"properties":props}

def recipe(q,nodes,presets,parent=None,path="",depth=0,inline=False):
    if depth>MAX_DEPTH:q.fail("maximum recipe depth exceeded")
    start=q.pos
    if inline:cls="UIScreenRecipe"
    else:
        if not q.boolean():q.fail("null child outside observed schema")
        cls=q.cstring()
        if cls not in DERIVED:q.fail(f"unsupported recipe class {cls!r}")
    name=q.name()
    this_path=path if inline else (path+"/" if path else "")+(name or "(unnamed)")
    props=q.fields(BASE_PREFIX)
    preset_count=q.count()
    obj={"offset":start,"class_name":cls,"name":name,"parent_offset":parent,
         "depth":depth,"path":this_path,"properties":props,"preset_count":preset_count}
    if not inline:nodes.append(obj)
    for _ in range(preset_count):
        pr=preset(q,start)
        if inline:q.fail("nonempty screen preset list outside observed schema")
        presets.append(pr)
    child_count=q.count()
    obj["child_count"]=child_count
    for _ in range(child_count):
        recipe(q,nodes,presets,None if inline else start,this_path,depth+(0 if inline else 1))
    obj["tail_offset"]=q.pos
    tail,events,sounds,animations=base_tail(q)
    props.update(tail)
    obj.update(events=events,sounds=sounds,animations=animations,derived_offset=q.pos)
    if inline:
        obj["horizontal_guidelines"]=[struct.unpack("<i",q.take(4))[0] for _ in range(q.count())]
        obj["vertical_guidelines"]=[struct.unpack("<i",q.take(4))[0] for _ in range(q.count())]
    else:props.update(q.fields(DERIVED[cls]))
    obj["end"]=q.pos
    return obj

def parse(data):
    q=Cursor(data)
    guid=q.take(16).hex()
    if q.u32()!=10:q.fail("unsupported template type")
    if q.u32()!=MAGIC:q.fail("unsupported serialization magic")
    prefix=q.take(78)
    if hashlib.sha256(prefix).hexdigest()!=PREFIX_HASH:
        q.fail("unknown EntityTemplate prefix; no schema extrapolation")
    editor=q.fields(spec("HierarchyViewLoc|LayoutViewLoc|LayoutElementSnapValue|LayoutMarginSnapValue","v v i i"))
    if not q.boolean():q.fail("missing UIScreenRecipe outside observed schema")
    nodes=[];presets=[]
    screen=recipe(q,nodes,presets,inline=True)
    if q.pos!=len(data):q.fail(f"unconsumed bytes ({len(data)-q.pos})")
    return {"classification":"CORPUS_SCOPED_SEQUENTIAL_UI_READER",
            "guid_raw":guid,"bytes":len(data),"consumed":q.pos,
            "entity_prefix_raw":prefix.hex(),"editor_properties":editor,
            "screen":screen,"recipes":nodes,"presets":presets}

def value(node,key):
    return node["properties"][key]["value"]


DERIVED['UITextInputRecipe']=DERIVED['UITextRecipe']+spec('Max input length|Can select text|Unselectable by tap|Limit to width','i b b b')
