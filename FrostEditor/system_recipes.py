"""Los proyectos solo contienen IDs y valores. La app fija el recurso, el tipo y el desplazamiento."""
from collections import defaultdict
import base64
import hashlib
import json
import math
import re
import struct


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def limits(row):
    # Proteger tiempos, probabilidades y contadores de valores fuera de escala.
    if row['kind'] == 'bool':
        return 0, 1
    if row['kind'] == 'byte':
        return 0, 23
    if row['kind'] == 'ushort':
        return 1, 999
    lo, hi = sorted((row['before'],row['example']))
    if lo < 0:
        return min(-100,lo*4), max(100,hi*4)
    if row['kind']=='float' and hi <= 1 and any(x in row['field'].lower() for x in ('chance','percentage','threshold','progress')):
        return 0, 1
    return (0 if lo == 0 else min(1,lo/100) if row['kind']=='float' else 1), max(10,hi*10)


def compile_files(root, catalog, owner, values, reader):
    if not re.fullmatch('[a-z][a-z0-9_]{0,63}',owner) or not isinstance(values,dict) or not values:
        raise ValueError('Revisa el identificador del mod y los sistemas seleccionados.')
    rows = {r['id']:r for r in json.loads(catalog.read_bytes())}
    groups = defaultdict(list)
    families = defaultdict(set)
    for key, value in values.items():
        row = rows.get(key)
        if not row or type(value) not in (int,float) or not math.isfinite(value):
            raise ValueError('Ajuste de sistema inválido · '+key)
        low, high = limits(row)
        kind = row['kind']
        if not low <= value <= high or (kind!='float' and int(value)!=value):
            raise ValueError(f"{row['name']} · valor fuera del intervalo {low:g} – {high:g}")
        tag = row['targetFamily'], row['resourceId']
        groups[tag].append((row,value))
        families[tag[0]].add(int(tag[1],16))
    bases = {family:reader.read_base_members(root,family,ids) for family,ids in families.items()}
    files = {}
    for (family,rid), edits in sorted(groups.items()):
        source = bases[family][int(rid,16)]
        original = sha(source)
        changes = []
        end = 0
        for row,value in sorted(edits,key=lambda x:x[0]['offset']):
            fmt = '<'+{'float':'f','int':'i','ushort':'H','byte':'B','bool':'?'}[row['kind']]
            def pack(v):
                return struct.pack(fmt,v if fmt=='<f' else int(v))
            start = row['offset']
            old, new = pack(row['before']),pack(value)
            if original!=row['baseSha256'] or start<end or source[start:start+len(old)]!=old:
                raise ValueError('Versión o campo incompatible · '+row['name'])
            if new==old:
                raise ValueError('Retira el ajuste sin cambios · '+row['name'])
            end = start+len(new)
            changes.append([start,len(new),new.hex()])
        key = f'Config/{family}_{rid}.frostconfig.json'
        parsed = reader.validate_edits(changes,key)
        result = reader.splice(source, parsed, key)
        after = sha(result)
        if len(edits)==1 and value==row['example'] and after!=row['afterSha256']:
            raise ValueError('El ejemplo no coincide con el SDK · '+row['name'])
        target = dict(baseSha256=original,afterSha256=after,edits=changes)
        doc = dict(schema='FrostConfig/1',id=owner,targetFamily=family,resourceId=rid,
                   resourcePath=row['resourcePath'],targets={'1.6.1':target})
        reader.validate_document(doc,owner,key)
        files[key] = base64.b64encode(json.dumps(doc,sort_keys=True,separators=(',',':')).encode()).decode()
    return files
