#!/usr/bin/env python3
"""Corpus-scoped serializer. Rebuilds the decoded tree; opaque prefix retained.
No writes to game. CLI audits the closure ZIP and writes a JSON report only.
"""
import argparse, collections, copy, hashlib, json, struct
from pathlib import Path
import recipe_reader as r

def u(n): return struct.pack('<I',n)
def i(n): return struct.pack('<i',n)
def b(n):
    if n not in (0,1): raise ValueError('invalid boolean')
    return bytes([int(n)])
def c(s):
    v=s.encode('utf-8','surrogateescape')
    if b'\0' in v or len(v)>4096: raise ValueError('invalid string')
    return v+b'\0'
def name(s): return b(0) if s is None else b(1)+c(s)
def field(k,d):
    v=d['value']
    if k=='n': return name(v)
    if k=='b': return b(v)
    if k=='u': return u(v)
    if k=='i': return i(v)
    if k=='e1': return bytes([v])
    if k in ('c','x16'):
        raw=bytes.fromhex(v)
        if len(raw)!={'c':8,'x16':16}[k]: raise ValueError('bad opaque length')
        return raw
    if k in ('f','v','v2'):
        vs=[v] if k=='f' else v
        if len(vs)!={'f':1,'v':4,'v2':2}[k]:raise ValueError('bad vector length')
        if any(isinstance(x,str) for x in vs): raise ValueError('nonfinite float requires raw-bit codec')
        return struct.pack('<'+'f'*len(vs),*vs)
    raise ValueError(k)
def fields(spec,props):return b''.join(field(k,props[n]) for n,k in spec)
def seq(xs,fn):return u(len(xs))+b''.join(fn(x) for x in xs)
def anim(x):return fields(r.spec('Loop|Block mouse input','b b'),x['flags'])+seq(x['presets'],lambda p:fields(r.APPLY_PRESET,p))
def event(x):
    if x is None:return b'\0'
    cls=x['class_name']; raw=cls.encode('ascii')
    if cls=='UIEventRecipeAnimation': body=anim(x['body'])
    elif cls=='UIEventRecipePreset': body=fields(r.spec('Preset name|Time','n f'),x['body'])
    else: raise ValueError(cls)
    return bytes([len(raw)])+raw+body

def serialize(p):
    children=collections.defaultdict(list); presets=collections.defaultdict(list)
    for x in p['recipes']:children[x['parent_offset']].append(x)
    for x in p['presets']:presets[x['owner_offset']].append(x)
    seen=set(); seenp=set()
    def preset(x):
        if x['offset'] in seenp:raise ValueError('duplicate preset identity')
        seenp.add(x['offset']); cls=x['class_name']; props=x['properties']
        return b'\1'+c(cls)+name(x['name'])+fields(r.PRESET_BASE,props)+seq(x['active_properties'],name)+fields(r.PRESET_DERIVED[cls],props)
    def recipe(x,inline=False,depth=0):
        if depth>r.MAX_DEPTH:raise ValueError('depth')
        if x['offset'] in seen:raise ValueError('duplicate recipe identity')
        seen.add(x['offset']);cls=x['class_name']; props=x['properties']; off=x['offset']
        out=(b'' if inline else b'\1'+c(cls))+name(x['name'])+fields(r.BASE_PREFIX,props)
        out+=seq(presets[off],preset)+seq(children[None if inline else off],lambda n:recipe(n,depth=depth+1))
        out+=fields(r.BASE_TAIL,props)+b''.join(event(x['events'].get(n)) for n in r.EVENT_NAMES)
        out+=seq(x['sounds'],lambda s:fields(r.spec('Event id|Sound entry raw|Sound','u x16 n'),s))
        out+=seq(x['animations'],lambda a:name(a['name'])+anim(a))
        if inline:out+=seq(x['horizontal_guidelines'],i)+seq(x['vertical_guidelines'],i)
        else:out+=fields(r.DERIVED[cls],props)
        return out
    out=bytes.fromhex(p['guid_raw'])+u(10)+u(r.MAGIC)+bytes.fromhex(p['entity_prefix_raw'])+fields(r.spec('HierarchyViewLoc|LayoutViewLoc|LayoutElementSnapValue|LayoutMarginSnapValue','v v i i'),p['editor_properties'])+b'\1'+recipe(p['screen'],True)
    if len(seen)!=len(p['recipes'])+1 or len(seenp)!=len(p['presets']):raise ValueError('orphan object')
    return out

