"""Package the SDK together with its matching validators."""
import hashlib
import json
import shutil
import zipfile

def map_choices(profile):
    # Match the weather and building options exposed by FrostMaps.
    # Keep binary offsets and scenario data out of the list.
    weather = {
        scene: [{'minute': minute, 'degrees': sorted(map(int, options))}
                for minute, _, options in city['campaign']['weather']]
        for scene, city in profile['cities'].items() if city['campaign']
    }
    buildings = sorted(row[3] for mesh, row in profile['assets'].items()
                       if row and row[2] == 'city' and mesh in profile['lots']
                       and row[1] in profile['cities'][row[0]]['areas'])
    choices = {'weather': weather, 'buildings': buildings}
    return json.dumps(choices, sort_keys=True, separators=(',', ':')).encode()

def bundle_blocks(src,res,framework):
    shutil.copyfile(src/'FrostHostBridge.py',res/'FrostHostBridge.py')
    catalog = src/'packages/frost-blocks-core'
    target = res/'BlocksSDK/Catalog'
    target.mkdir(parents=True)
    for template in [catalog/'catalog.json', *sorted(catalog.glob('ff_*.json'))]:
        shutil.copyfile(template, target/template.name)
    runtime=res/'BlocksSDK'
    (runtime/'sdk').mkdir(parents=True,exist_ok=True)
    # The release exporter has its own audited revision, independent of the standalone SDK.
    rel='FrostFramework/Developer/AppEntry'
    app=runtime/rel
    app.mkdir(parents=True)
    with zipfile.ZipFile(framework) as z:
        for name in ('integration.py', 'gameplay_resources.py', 'session_composer.py'):
            (app/name).write_bytes(z.read(rel+'/'+name))
        data=z.read(rel+'/GameplayProfile.json')
        (runtime/'MapChoices.json').write_bytes(map_choices(json.loads(z.read(rel+'/MapProfile.json'))))
    fingerprint=hashlib.sha256(json.dumps(json.loads(data),sort_keys=True,separators=(',',':')).encode()).hexdigest()
    if fingerprint!=json.loads((src/'packages/frost-blocks-core/catalog.json').read_bytes())['profile']:
        raise ValueError('Regenerate the block catalog with the current profile.')
    (app/'GameplayProfile.json').write_bytes(data)
