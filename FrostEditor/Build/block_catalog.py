"""Create the shared SDK field catalog without executing Lua."""
from pathlib import Path
import argparse, hashlib, json, re, zipfile

HERE = Path(__file__).resolve().parents[1]
OUT = HERE/'packages/frost-blocks-core'
def generate(archive, sdk):
    with zipfile.ZipFile(archive) as z:
        profile = json.loads(z.read('FrostFramework/Developer/AppEntry/GameplayProfile.json'))
    fingerprint = hashlib.sha256(json.dumps(profile, sort_keys=True, separators=(',',':'), allow_nan=False).encode()).hexdigest()
    reference = json.loads((sdk.parent/'examples/Gameplay.json').read_bytes())
    if reference['profile'] != fingerprint:
        raise ValueError('The profile differs from the SDK examples')
    table = json.loads(re.sub(r'\[(".*?")\]=',r'\1:',(sdk/'Profile.lua').read_text()[7:]))
    groups = {}
    seen = set()
    for module in ('FrostBuildings','FrostEconomy'):
        for name, record in table[module].items():
            for group, values in record.items():
                if not isinstance(values, dict): continue
                for resource, value in values.items():
                    key = f"{record['id']}.{group}.{resource}"
                    row = profile['fields'].get(key)
                    if row is None: continue
                    if row[3] != value or row[2] not in ('<i','<f'): raise ValueError(key)
                    seen.add(key)
                    groups.setdefault(group,{}).setdefault(name,{})[resource] = dict(key=key, base=value, integer=row[2]=='<i', module=module)
    if seen != set(profile['fields']): raise ValueError(set(profile['fields'])-seen)
    hud = OUT/'catalog.json'
    data = dict(profile=fingerprint,groups=groups,selector=next(iter(table['FrostUI'])),hud=json.loads(hud.read_bytes())["hud"])
    (OUT/'catalog.json').write_text(json.dumps(data, sort_keys=True, indent=2)+'\n')
    print(len(seen), fingerprint, list(groups))

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('archive',type=Path)
    parser.add_argument('sdk',type=Path)
    args = parser.parse_args()
    generate(args.archive,args.sdk)
