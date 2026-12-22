"""Parcelas de obra de una escena de ciudad. Lee únicamente la instalación seleccionada."""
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

AREA = 'FrostpunkPlacementAreaComponentTemplate'


def compose(local,parent):
    return [spatial.transform(row,parent) for row in local]


def collect():
    """Mantener la raíz de la entidad para aplicar traslados y cambios de variante."""
    check=frost.require
    with closing(frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        rows=[group['binaryscene'] for key,group in scenes.inventory(db).items() if key.startswith('citymaps/')]
        catalog=scenes.templates(db)
        refs={v['key']:v for v in entities.inventory(db) if v['kind'] in (5,1281)}
    by_file={r['id']:key for key,r in refs.items()}
    templates=supplement.read()['templates']
    schema=dict(scenes.profile.schema())
    schema.update(json.loads(Path(__file__).with_name('BuildingLayout.json').read_bytes()))
    codec=entities.Codec(schema)
    groups=codec.parse(frost.ARCHIVE.unpack('common',frost.key('componentsets.bin')),
                       'ComponentSetContainer')['Component sets']
    sets={g['GUID']:g['Components'] for g in groups}
    areas={}
    children={}
    for guid,r in refs.items():
        raw=templates.get(int(r['id'],16)) or frost.load(r)
        model=codec.decode_template(raw,r)
        body=model['body']
        parts=list(body.get('Components',[]))
        for key in body.get('Component sets',[]):
            parts.extend(sets[key])
        for comp in parts:
            if comp['$type']!=AREA or not comp['Placement tags'] or not comp['Snap position']:continue
            check(guid not in areas and comp['Max bound entities']==1,'Capacidad de parcela sin perfil')
            check(not body['Ignore parent rotation'] and not body['Ignore parent scale'],'Base de parcela sin perfil')
            check(codec.serialize(model)==raw,'Relectura de parcela · '+r['id'])
            areas[guid]=dict(tags=comp['Placement tags'],snapRotation=comp['Snap rotation'],
                             blocking=comp['Block other buildings placement'])
        links=[]
        for group in [body,*body.get('Element groups',[])]:
            for element in group.get('Elements',[]):
                path=element['Template name']
                if not path:continue
                target=by_file.get(frost.key(path.replace(chr(92),'/').lower()+'.binarytemplate'))
                if target:links.append((element,target))
        if links:children[guid]=links
    # Visitar únicamente las ramas que conducen a una parcela. Las áreas de
    # pilas sin ajuste de posición no son destinos de construcción.
    reach=set(areas)
    while True:
        ancestors={k for k,edges in children.items() if any(t in reach for _,t in edges)}
        if ancestors<=reach:break
        reach.update(ancestors)

    @lru_cache(maxsize=None)
    def slots(key,trail=()):
        check(key not in trail,'Referencia circular de parcelas')
        result=[]
        if key in areas:
            result.append(('',areas[key],spatial.IDENTITY))
        for element,target in children.get(key,()):
            if target not in reach:continue
            check(not element['Parent bone name'] and not element['Children'],'Anclaje de parcela sin perfil')
            if element['HiddenInGame']:continue
            parent=spatial.rows(element['Location matrix'])
            for suffix,data,basis in slots(target,trail+(key,)):
                matrix=compose(basis,parent)
                result.append(('/'+str(element['$at'])+suffix,data,matrix))
        return result

    result={}
    for row in rows:
        scene=scenes.read_scene(row,codec,catalog)
        world=spatial.hierarchy(scene,catalog)
        layers={v['Id']:v for v,*_ in scenes.corpus.objects(scene['scene']) if v['$type']=='EntityLayer'}
        blockers=[g for g in scenes.placement(scene)['graphs'] if g['name'].startswith('PLACEMENT_BLOCK_BOUNDS_CustomMesh_')]
        locations=[]
        for root,item in scene['items'].items():
            layer=layers[item['layer']]
            if not layer['Enabled in game'] or not layer['Visible in game']:continue
            check(not any(c['$type']==AREA for c in item['body'].get('Additional components',[])),
                  'Parcela adicional sin perfil')
            if item['template'] not in reach:continue
            for suffix,data,basis in slots(item['template']):
                matrix=compose(basis,world[root])
                x,y,z,_=matrix[3]
                dx,_,dz,_=matrix[0]
                check(math.hypot(dx,dz)>1e-6,'Eje local vertical de parcela')
                # Placed transforma +X en (cos θ, sen θ) en el plano XZ.
                angle=math.degrees(math.atan2(dz,dx))
                locations.append(dict(id=root+suffix,source=root,mask=layer['Scene variation mask'],
                                      pos=[x,z],height=y,rotation=angle,**data))
                # AreaUnblock selecciona ambas entidades por nombre. Conservar también
                # el GUID de la malla de esta misma escena para localizar su contorno.
                name=item['name']
                if not suffix and name.startswith('BridgeSlot_'):
                    target='PLACEMENT_BLOCK_BOUNDS_CustomMesh_'+name[len('BridgeSlot_'):]
                    matches=[g for g in blockers if g['name']==target]
                    check(len(matches)==1 and len(matches[0]['cycles'])==1,'Zona de puente ambigua · '+name)
                    locations[-1]['bridge']=dict(slot=name,bounds=target,zone=matches[0]['guid'])
        check(len({q['id'] for q in locations})==len(locations),'Parcela duplicada')
        result[row['id']]=locations
    check(len(result)==len(rows)==14,'Inventario incompleto de parcelas')
    return result


def generate(folder):
    result=collect()
    (Path(folder)/'TrialAreas.json').write_text(json.dumps(result,allow_nan=False,separators=(',',':'),sort_keys=True))
    print('Parcelas',len(result),'escenas',sum(map(len,result.values())),'destinos',flush=True)
