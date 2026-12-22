"""Escenarios de prueba anexos y suplementos privados de solo lectura para Liquid."""
from pathlib import Path
import tempfile
import frostmesh
import gameplay_resources as gp
import tree_scenarios as scenarios
import integration as api
from integration import require, sha
from frost_ids import murmur2

BUILDERS = '0ceac2f7219f89964a45446bc21662c6'
CITY = '6b434518798f488b48477466830e7bff'
DLC = '28790aa5a5c85f8f3046e8a0434f0d46'
SLOTS = 2
ROLES = 256


def slot(number):
    require(type(number) is int and 0 <= number < SLOTS, 'PLAY_SLOT_LIMIT')
    doc = 'play'+str(number)
    route = 'CityMaps/BUILDERS/ME_'+sha(('FFME/1/'+doc).encode())[:8]
    return dict(route=route, scenario=sha((route+BUILDERS).encode())[:32],
                city=sha((route+CITY).encode())[:32], document=doc)


def roles(document):
    for i in range(ROLES):
        guid = sha(f'FFME/1/{document}/role/{i}'.encode())[:32]
        yield guid,'ff_role_'+guid[:24]


def register(fw,profile,payload):
    import preview
    key=profile['scenarios']
    config=int(key,16)
    raw=gp.members(fw,profile,{key:[]})['common'][config]
    model=scenarios.parse(raw)
    require(scenarios.serialize(model)==raw and len(model['cities'])==30 and
            len(model['scenarios'])==14,'PLAY_SCENARIOS')
    source,=[c for c in model['cities'] if c['id']==CITY]
    scenario,=[s for s in model['scenarios'] if s['id']==BUILDERS]
    require(source['scene']==preview.ORIGIN.decode() and source['variations']==[] and
            scenario['name']=='BUILDERS' and scenario['dlc']==DLC and
            scenario['cities']==[CITY], 'PLAY_BUILDERS_PROFILE')
    slots=[slot(i) for i in range(SLOTS)]
    entries=[]
    kinds={}
    for s in slots:
        route=s['route']
        name=route.rsplit('/',1)[1]
        require(all(bytes.fromhex(s[k]) not in raw for k in ('scenario','city'))
                and name.encode() not in raw,'PLAY_CITY_COLLISION')
        model['cities'].append(dict(source,id=s['city'], name=name,scene=route))
        model['scenarios'].append(dict(scenario,id=s['scenario'],name='FFME_'+name,
                                       enabled=False,main=False,cities=[s['city']]))
        label='ff_terrain_'+sha(('Editor/1/'+s['document']).encode())[:20]
        guid=sha(('graphics/'+label).encode())[:32]
        entries.append((guid,label))
        kinds[guid]=22
        for guid,label in roles(s['document']):
            entries.append((guid,label))
            kinds[guid]=1281
    result=scenarios.serialize(model)
    check=scenarios.parse(result)
    require(scenarios.serialize(check)==result,'PLAY_SCENARIOS')
    for s in reversed(slots):
        annex=check['scenarios'].pop()
        city=check['cities'].pop()
        require(not annex['enabled'] and annex['id']==s['scenario'] and annex['cities']==[city['id']]
                and city['id']==s['city'] and city['scene']==s['route'],'PLAY_CITY_ROUNDTRIP')
    require(scenarios.serialize(check)==raw and config not in payload.get('common',{}),
            'PLAY_ORIGINAL_CHANGED')
    payload.setdefault('common',{})[config]=result
    parts=payload['templates']
    parts[frostmesh.CATALOG]=frostmesh.catalog(parts[frostmesh.CATALOG],entries,kinds)
    return slots


def rebind(files,extras,document,placed):
    """Los roles creados después del arranque usan plazas privadas ya declaradas."""
    templates=extras.get('templates',{})
    original={k:v for k,v in templates.items() if k!=frostmesh.CATALOG}
    require(len(original)<=ROLES,'PLAY_ROLE_LIMIT')
    out={}
    for (key,body),(guid,label) in zip(sorted(original.items()),roles(document)):
        old=body[:16]
        oldlabel='ff_role_'+old.hex()[:24]
        require(key==murmur2(('graphics/'+oldlabel+'.binarytemplate').encode()) and
                old in files['binaryscene'] and oldlabel.encode() in files['reslist'],'PLAY_ROLE_TEMPLATE')
        new=bytes.fromhex(guid)
        files['binaryscene']=files['binaryscene'].replace(old,new)
        files['reslist']=files['reslist'].replace(oldlabel.encode(),label.encode())
        for item in placed:
            if item['template']==old.hex():
                item['template']=guid
        dest=murmur2(('graphics/'+label+'.binarytemplate').encode())
        require(dest not in out,'PLAY_ROLE_COLLISION')
        out[dest]=body.replace(old,new)
    return {'templates':out}


def publish(box,fw,project,scratch,number):
    import playable
    payload,report=playable.prepare(fw,project,scratch,number)
    require(set(payload)=={'scenes','templates','textures-s3'},'PLAY_KEYS')
    hashes={}
    with tempfile.TemporaryDirectory(dir=box,prefix='.preparing-') as name:
        for family,items in payload.items():
            idx=api.read_verified(api.resources(fw)/(family+'.idx'))[0]
            occupied={row[0] for row in gp.ENTRY.iter_unpack(idx[11:])}
            for previous in [api.repository(fw)/(family+'_001.idx')]+[
                    box/('Play'+str(i))/(family+'.idx') for i in range(number)]:
                if previous.exists():
                    data=previous.read_bytes()
                    occupied.update(row[0] for row in gp.ENTRY.iter_unpack(data[11:]))
            require(occupied.isdisjoint(items),'PLAY_MEMBER_COLLISION')
            pair=gp.pack(items,limit=gp.slot_limit(family+'_001.dat'))
            for ext,raw in zip(('dat','idx'),pair):
                path=Path(name)/(family+'.'+ext)
                with path.open('xb') as f:
                    f.write(raw)
                path.chmod(0o600)
                hashes[path.name]=sha(raw)
        target=box/('Play'+str(number))
        require(not target.exists() and not target.is_symlink(),'PLAY_SLOT_USED')
        Path(name).rename(target)
    return dict(slot=number,hashes=hashes,testedObjects=len(report['placed']),
                savedDigest=report['saved_sha256'],warnings=report['warnings'])
