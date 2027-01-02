"""Pin the verified macOS contract without executing code from the ZIP."""
from pathlib import Path
import hashlib,json,zipfile

def bundle(archive, res):
    with zipfile.ZipFile(archive) as z:
        prefix='FrostFramework/'
        package=json.loads(z.read(prefix+'Tools/Package.json'))
        if package['release']!='0.6':
            raise ValueError('Expected a FrostFramework 0.6 contract.')
        pins={}
        manifest=z.read(prefix+'Developer/AppEntry/Manifest.json')
        current=hashlib.sha256(manifest).hexdigest()
        if current!=package['files']['Developer/AppEntry/Manifest.json']['sha256']:
            raise ValueError('Manifest mismatch')
        profiles = json.loads(Path(__file__).with_name('FrameworkPins.json').read_bytes())
        if current != profiles['shared'] or current != profiles['installed']:
            raise ValueError('Unsupported macOS AppEntry manifest')
        (res/'FrameworkPins.json').write_text(json.dumps(profiles))
        for name,record in package['files'].items():
            if name.startswith('Developer/AppEntry/') and name.endswith('.py'):
                raw=z.read(prefix+name)
                pins[name]=hashlib.sha256(raw).hexdigest()
                if pins[name]!=record['sha256']:
                    raise ValueError('Release module mismatch · '+name)
                if name=='Developer/AppEntry/mods.py':
                    (res/'behavior_contract.py').write_bytes(raw)
        b5=Path(__file__).with_name('BehaviorB5.json').read_bytes()
        if hashlib.sha256(b5).hexdigest()!='befa43e310f8a63f5346c1946a91e985fad5e625f9e2b82e8b6af393bf88fc0c':
            raise ValueError('Build 5 profile mismatch.')
        (res/'BehaviorB5.json').write_bytes(b5)
        name='Developer/AppEntry/BuildingTypes.json'
        pins[name]=hashlib.sha256(z.read(prefix+name)).hexdigest()
        if pins[name]!=package['files'][name]['sha256']:raise ValueError('Build 7 profile mismatch.')
        b4=Path(__file__).with_name('BehaviorB4.json').read_bytes()
        if hashlib.sha256(b4).hexdigest()!='23f7b3637ceb22311540b4595c42ca18fbcc66b56bf9ef73f66f031aef90ffad':
            raise ValueError('Build 4 sheet profile mismatch.')
        (res/'BehaviorB4.json').write_bytes(b4)
        b2=Path(__file__).with_name('BehaviorB2.json').read_bytes()
        if hashlib.sha256(b2).hexdigest()!='177d350bef3becc68c72ba645fa7e49d8608e9eb26740302c30f6b44aa26ce6f':
            raise ValueError('Build 2 construction profile mismatch.')
        (res/'BehaviorB2.json').write_bytes(b2)
        legacy=json.loads(Path(__file__).with_name('BehaviorLegacy.json').read_bytes())
        if hashlib.sha256(json.dumps(legacy,sort_keys=True).encode()).hexdigest()!='c24289425d854540070e7fb7e7d029064df7cd38ddbdd8da6448d5e5f854d778':
            raise ValueError('Legacy profile mismatch.')
        if ('Developer/AppEntry/frostbuilding.py' not in pins or
                not legacy.keys() <= pins.keys() or
                any(pins['Developer/AppEntry/'+name]==legacy['Developer/AppEntry/'+name]
                    for name in ('mods.py','gameplay_resources.py','frostupdates.py'))):
            raise ValueError('Missing experimental building profile in the framework archive.')
        if package.get('build',1)<7 or 'Developer/AppEntry/Native/BuildingSheet.h' not in package['files']:
            raise ValueError('Expected the build 7 construction profile or later.')
        (res/'BehaviorContract.json').write_text(json.dumps(pins,sort_keys=True))
        (res/'BehaviorLegacy.json').write_text(json.dumps(legacy,sort_keys=True))

def bundle_types(archive,res):
    """Compare building profiles and pin the standalone test modules."""
    bank=res/'Bank'
    # The bundled test modules have already been checked against AuditedSources.
    with zipfile.ZipFile(archive) as z:
        pkg=json.loads(z.read('FrostFramework/Tools/Package.json'))
        if pkg['release']!='0.6' or pkg['build']<8:raise ValueError('Unsupported build 8 profile')
        pins={}
        development={}
        for name,record in pkg['files'].items():
            if not name.startswith('Developer/AppEntry/'):continue
            base=Path(name).name
            if name.endswith('.py') or base=='BuildingTypes.json':pins[name]=record['sha256']
            if base in ('MapProfile.json','TreeProfile.json','EndlessProfile.json') or (base.startswith('Gameplay') and base.endswith('.json')):
                development[base]=record['sha256']
            elif name not in pins:continue
            raw=z.read('FrostFramework/'+name)
            if hashlib.sha256(raw).hexdigest()!=record['sha256']:raise ValueError('Current profile mismatch · '+name)
            if base=='BuildingTypes.json':prior=json.loads(raw)
    source = Path(__file__).resolve().parents[2] / 'FrostFramework/Developer/AppEntry/BuildingTypes.json'
    raw = source.read_bytes()
    if hashlib.sha256(raw).hexdigest() != pins['Developer/AppEntry/BuildingTypes.json']:
        raise ValueError('Building types must match the public framework ZIP')
    obj=json.loads(raw)
    changed=phases=0
    for key,item in obj['types'].items():
        old=prior['types'][key]
        if item['panel']!=old['panel']:
            old['panel']=item['panel']
            changed+=1
        if item['phase']:
            old['generator']=item['generator']
            phases+=1
    if obj!=prior or phases!=12:
        raise ValueError('The editor building profile differs from build 8')
    development['BuildingTypes.json']=hashlib.sha256(raw).hexdigest()
    for name in ('mods.py','gameplay_resources.py','frostbuilding.py','frostcity.py'):
        raw=(bank/name).read_bytes()
        development[name]=hashlib.sha256(raw).hexdigest()
    (res/'BehaviorB8.json').write_text(json.dumps(pins,sort_keys=True))
    (res/'Bank.json').write_text(json.dumps(development,sort_keys=True))
