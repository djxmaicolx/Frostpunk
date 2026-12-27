"""Compare GUIDs, layers and sites with local binary scenes and templates."""
from collections import Counter
from contextlib import closing
import json
import math
import os
from pathlib import Path
import sys

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Readers'))
import scenes
import spatial
from frost import db_open, load, require


def audit(folder):
    maps={row['id']:row for row in json.loads((folder/'Maps.json').read_bytes())}
    areas=json.loads((folder/'TrialAreas.json').read_bytes())
    slots={'CoalMineSlot':'Veta de carbón','SteellMineSlot':'Mineral de hierro',
           'WallDrillSlot':'Madera subterránea','WallDrillSlotRefugees':'Madera subterránea'}
    codec=scenes.entities.Codec(scenes.profile.schema())
    with closing(db_open()) as db:
        catalog=scenes.templates(db)
        rows={r['key']:r for r in scenes.entities.inventory(db)}
        cities=[group['binaryscene'] for key,group in scenes.inventory(db).items() if key.startswith('citymaps/')]
    require(set(maps)==set(areas)=={c['id'] for c in cities},'Faltan escenas')
    total=Counter()
    cache={}
    for row in cities:
        key=row['id']
        scene=scenes.read_scene(row,codec,catalog)
        city=maps[key]
        variants=scene['scene']['Scene variations'] or ['default']
        require(city['sha']==row['sha'] and variants==city['variants'],key)
        world=spatial.hierarchy(scene,catalog)
        layers={v['Id']:v for v,*_ in scenes.corpus.objects(scene['scene']) if v['$type']=='EntityLayer'}
        markers={m['id']:m for m in city['points']}
        coords={a['id']:a for a in areas[key] if a['source'] in markers}
        require(len(markers)==len(city['points']),key+' · GUID repetido')
        expected=set()
        observed=set()
        for root,item in scene['items'].items():
            layer=layers[item['layer']]
            if not layer['Enabled in game'] or not layer['Visible in game']:continue
            ref=catalog[item['template']]
            if item['name'].startswith('RES_') or item['kind']==1281 and ref['label'].startswith('RES_'):
                observed.add(root)
                marker=markers[root]
                require(marker['pos']==world[root][3][:3:2] and marker['mask']==layer['Scene variation mask'],root)
            if item['kind'] not in (5,1281):continue
            if item['template'] not in cache:
                record=rows[item['template']]
                raw=load(record)
                model=codec.decode_template(raw,record)
                require(codec.serialize(model)==raw,record['id'])
                body=model['body']
                cache[item['template']]=[e for group in [body,*body['Element groups']] for e in group['Elements']
                    if not e['HiddenInGame'] and e['Template name'].split('/')[-1] in slots]
            for element in cache[item['template']]:
                kind=slots[element['Template name'].split('/')[-1]]
                uid=root+'/'+str(element['$at'])
                expected.add(uid)
                a=coords[uid]
                # Apply the translation in each site's original frame without using
                # viewer coordinates or the TrialAreas collector.
                v=element['Location matrix'][1][1]
                pos=[math.fsum(v[i]*world[root][i][j] for i in range(4)) for j in (0,1,2)]
                require(a['source']==root and a['mask']==layer['Scene variation mask'] and
                        a['pos']==pos[::2] and a['height']==pos[1] and markers[root]['kind']==kind,uid)
        require(observed==set(markers) and expected==set(coords),key+' · Inventario dispar')
        total.update(maps=1,variants=len(variants),points=len(observed),sites=len(expected))
        print(key,city['titles'].get('campaign',city['titles'].get('Endurance')),len(observed),len(expected))
    require(total==dict(maps=14,variants=61,points=4978,sites=192),str(total))
    print('SITES_NATIVE_OK',dict(total))


if __name__=='__main__':
    audit(Path(os.environ['FROSTEDITOR_RESOURCES']))
