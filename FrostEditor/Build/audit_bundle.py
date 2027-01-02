"""Check bundle provenance against the reviewed program and data inventory."""
import hashlib
import json
from pathlib import Path
import re
import sys
import zipfile

SCHEMAS={
    'Readers/Layout.json':'56fe2a240464e3e7758cb37daec8ef3b9634f992b2f14b16f56b7f620f11145b',
    'Readers/BuildingLayout.json':'b72cf800b8796760571fdded857bc9574b8f4eb9ba00342bd9f83f1c971dbdc8',
    'Readers/ConfigLayout.json':'733079cccaa67b378180e8a674cc4a37d4dbdba3585c1722ae53cb8783aed9f7'
}
PINS={'FrameworkPins','Bank','BehaviorContract','BehaviorB8','BehaviorB5','BehaviorB4','BehaviorB2','BehaviorLegacy'}
PROGRAMS={'MacOS/FrostEditor','MacOS/Thumbnails','Resources/BehaviorLab','Resources/BehaviorCity.dylib'}
SOURCES={'.py','.js','.css','.html'}
def verified_sources():
    # The build must never update its own allowlist.
    rows=Path(__file__).with_name('AuditedSources.sha256').read_text().splitlines()
    return {name:sha for sha,name in (r.split('  ',1) for r in rows)}

def audit(app):
    contents=app/'Contents'
    expected=verified_sources()
    seen=set()
    own={}
    for path in contents.rglob('*'):
        key=path.relative_to(contents).as_posix()
        if path.is_symlink():raise ValueError('Unexpected link in bundle · '+key)
        if path.is_dir():continue
        raw=path.read_bytes()
        seen.add(key)
        def check(ok):
            if not ok:raise ValueError('Unapproved bundle member · '+key)
        check(not any(p in raw for p in (b'/Volumes/',b'FrostLibrary/',str(Path.home()).encode())))
        check(not zipfile.is_zipfile(path))
        if key in PROGRAMS:
            check(raw[:4]==bytes.fromhex('cffaedfe'))
            continue
        if key in ('Info.plist','_CodeSignature/CodeResources'):continue
        if key in ('Resources/LICENSE-Lua.txt','Resources/FrostEditor.icns','Resources/UIEnglish.plist','Resources/Authoring.plist'):
            check(hashlib.sha256(raw).hexdigest()==expected.get(key))
            continue
        check(key.startswith('Resources/'))
        name=key[len('Resources/'):]
        if name.startswith(('BlocksSDK/', 'Frostland/')) or name=='Systems.json':
            check(hashlib.sha256(raw).hexdigest()==expected.get(key))
        elif path.parent==contents/'Resources/Creator':
            own[path.name]=raw
        elif name in SCHEMAS:
            check(hashlib.sha256(raw).hexdigest()==SCHEMAS[name])
        elif path.suffix=='.json':
            check('/' not in name and path.stem in PINS)
            pins=json.loads(raw)
            check(isinstance(pins,dict) and pins and all(re.fullmatch(r'[\w./-]{1,140}',k)
                and re.fullmatch('[a-f0-9]{64}',v) for k,v in pins.items()))
        else:
            check(path.suffix in SOURCES and path.parent.name in {'Resources','Readers','Trees','Behaviors','Bank','Build'})
            check(not re.search(rb'[A-Za-z0-9+/]{384}|(?:\\x[0-9a-fA-F]{2}){96}',raw))
            raw.decode('utf-8')
            check(hashlib.sha256(raw).hexdigest()==expected.get(key))
    profile=b''.join(k.encode()+b'\0'+hashlib.sha256(v).digest() for k,v in sorted(own.items()))
    if len(own)!=36 or hashlib.sha256(profile).hexdigest()!='6db25be2115e4cb24c84d037ca00e2fdcad7f7e90e1e53fa7cd4b65c34d2e332':
        raise ValueError('Creator geometry, colors or tracks differ from their reviewed source.')
    required=PROGRAMS|set(expected)|{'Resources/'+name for name in SCHEMAS}|{'Resources/'+name+'.json' for name in PINS}
    if not required<=seen:raise ValueError('Missing reviewed files · '+str(sorted(required-seen)))
    print('Bundle ·',len(seen),'members · verified schemas and digests')
if __name__=='__main__':audit(Path(sys.argv[1]))
