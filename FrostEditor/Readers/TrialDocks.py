"""Anclajes de descarga condicionados por el muelle construido en cada parcela."""
from contextlib import closing
from functools import lru_cache
import json
import math
from pathlib import Path
import sqlite3

import entities
import frost
import scenes
import spatial
import supplement
from TrialAreas import AREA, compose

BIND='FrostpunkPlacementAreaBindingComponentTemplate'
APPEARANCE='FrostpunkCompoundElementReplacerComponentTemplate'
check=frost.require


def generate(folder):
    folder=Path(folder)
    scene_id='0d8ed6c5'
    static=json.loads((folder/'TrialAreas.json').read_bytes())[scene_id]
    schema=dict(scenes.profile.schema())
    schema.update(json.loads(Path(__file__).with_name('BuildingLayout.json').read_bytes()))
    codec=entities.Codec(schema)
    patches=supplement.read()['templates']
    with closing(frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        catalog=scenes.templates(db)
        refs={r['key']:r for r in entities.inventory(db) if r['kind'] in (5,1281)}
        scene=scenes.read_scene(db.execute("select * from resource where pack='scenes' and id=?",
                                           (scene_id,)).fetchone(),codec,catalog)
    world=spatial.hierarchy(scene,catalog)
    by_file={r['id']:k for k,r in refs.items()}

    def named(label):
        key,=[k for k,r in refs.items() if r['label']==label]
        return key

    @lru_cache(maxsize=None)
    def body(key):
        row=refs[key]
        raw=patches.get(int(row['id'],16)) or frost.load(row)
        model=codec.decode_template(raw,row)
        b=model['body']
        check(codec.serialize(model)==raw and not b['Ignore parent rotation'] and
              not b['Ignore parent scale'],'Plantilla de muelle incompatible · '+row['id'])
        return b

    def component(key,kind):
        item,=[c for c in body(key)['Components'] if c['$type']==kind]
        return item

    def elements(key,accept):
        b=body(key)
        for group in [b,*b.get('Element groups',[])]:
            for e in group.get('Elements',[]):
                path=e['Template name']
                if not path:continue
                target=by_file.get(frost.key(path.replace(chr(92),'/').lower()+'.binarytemplate'))
                if target and accept(target):
                    check(not e['HiddenInGame'] and not e['Parent bone name'] and not e['Children'],
                          'Elemento de recarga condicionado · '+e['Name'])
                    yield target,spatial.rows(e['Location matrix'])

    station=named('ReloadingStation')
    area=component(station,AREA)
    check(area['Snap position'] and area['Snap rotation'] and area['Max bound entities']==1,
          'Anclaje de estación no compatible')
    for suffix in ('','Steam','Advanced'):
        required=component(named('ReloadingPostUniversal'+suffix),BIND)['Required placement tags']
        check(required==area['Placement tags'] and required,'Etiqueta de recarga distinta')
    docks=[named('DockProper_LVL'+str(n)) for n in (1,2,3)]
    result={}
    for anchor in static:
        source=anchor['source']
        if anchor['tags']!=component(docks[0],BIND)['Required placement tags']:continue
        parent=component(scene['items'][source]['template'],AREA)
        status=parent['Bound entity appearance status']
        check(anchor['id']==source and anchor['snapRotation'] and parent['Snap rotation'] and
              parent['Snap position'] and parent['Placement tags']==anchor['tags'] and status,
              'La parcela no fija la apariencia y orientación del muelle')
        result[source]={}
        previous=[]
        for level,dock in enumerate(docks,1):
            check(component(dock,BIND)['Required placement tags']==anchor['tags'],'Vínculo de muelle')
            root,=component(dock,APPEARANCE)['Variants']
            check(root['Source compound']==dock and
                  [(c['Status'],c['Negate']) for c in root['Conditions']]==[('(Always)',False)],
                  'Apariencia inicial de muelle')
            variant,=[v for v in root['Subvariants'] if not v['Subvariants'] and
                      [(c['Status'],c['Negate']) for c in v['Conditions']]==[(status,False)]]
            (box,basis),=elements(variant['Source compound'],lambda k:refs[k]['label'].startswith('SlotBox'))
            frame=compose(basis,world[source])
            slots=[]
            for _,local in elements(box,lambda k:k==station):
                matrix=compose(local,frame)
                dx,_,dz,_=matrix[0]
                x,y,z,_=matrix[3]
                check(math.hypot(dx,dz)>1e-6,'Eje local vertical de estación')
                slots.append(dict(source=source,tags=area['Placement tags'],mask=anchor['mask'],
                                  snapRotation=area['Snap rotation'],blocking=area['Block other buildings placement'],
                                  pos=[x,z],height=y,rotation=math.degrees(math.atan2(dz,dx))))
            check(len(slots)==level,'Capacidad de recarga del muelle')
            # Los elementos cambian de orden al mejorar el muelle. Conservar
            # la identidad de cada parcela coincidente, no el ordinal de la lista.
            for old in previous:
                match,=[s for s in slots if math.dist(old['pos'],s['pos'])<0.001]
                match['id']=old['id']
            added,=[s for s in slots if 'id' not in s]
            added['id']=source+'/reload/'+str(level)
            previous=sorted(slots,key=lambda s:s['id'])
            result[source][dock]=previous
    check(len(result)==4,'Número de parcelas de muelle')
    (folder/'TrialDocks.json').write_text(json.dumps(result,allow_nan=False,separators=(',',':'),sort_keys=True))
    print('Muelles',len(result),'anclajes de recarga por nivel',sum(len(q) for m in result.values() for q in m.values()),flush=True)
