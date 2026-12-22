"""Escenas de ciudad de F4. Las transformaciones se ensayan exclusivamente en memoria."""
import argparse
from contextlib import closing
import json
import math
from pathlib import Path
import sqlite3
import struct
import sys

sys.path.insert(0,str(Path(__file__).resolve().parent))
import spatial
from spatial import scenes, check


def editable(model, catalog):
    def resource(item):
        if item['name'].startswith('RES_'):
            return True
        return (item['kind']==1281
                and catalog[item['template']]['label'].startswith('RES_'))
    parents = {item['parent'] for item in model['items'].values()}
    return {guid for guid,item in model['items'].items() if item['parent']==model['scene']['GUID']
            and resource(item) and guid not in parents}


def preview(row, model, codec, catalog):
    world = spatial.hierarchy(model,catalog)
    allowed = editable(model,catalog)
    layers = {o['Id']:o['Name'] for o,*_ in scenes.corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
    points = [[g,item['name'],item['layer'],*world[g][3][:3],int(g in allowed)]
              for g,item in model['items'].items()]
    placement=scenes.placement(model,True)
    graphs=sorted(placement['graphs'],key=lambda g:g['name']!='PLACEMENT_BOUNDS')
    def reference(g):
        layer=model['items'][g]['layer']
        return dict(id=g,layer=layer,title=layers.get(layer,''))
    info=dict(root=model['scene']['GUID'],terrain=reference(next(g for g,i in model['items'].items() if i['name']=='SNOW_TERRAIN')),
              mask=reference(placement['masks'][0]),zones=[reference(g['guid']) for g in graphs for ring in g['local']])
    loops = [[[p['guid'] for p in ring] for ring in graph['local']]
             for graph in graphs]
    layers_by_id={o['Id']:o for o,*_ in scenes.corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
    resources={}
    for guid in allowed:
        item=model['items'][guid]
        layer=layers_by_id[item['layer']]
        check(layer['Enabled in game'] and layer['Visible in game'],item['name'])
        resources[guid]=dict(template=catalog[item['template']]['label'],entity=item['kind'],
                             mask=layer['Scene variation mask'],local=False)
    return dict(resources=resources,variants=model['scene']['Scene variations'] or ['default'],name=model['name'],sha=row['sha'],layers=layers,info=info,points=points,loops=loops)


def trial(doc,row,model,codec,catalog):
    check(set(doc)=={'schema','scene','sha','moves'} and doc['schema']=='FrostMap/1'
          and doc['sha']==row['sha'] and doc['scene']==row['id'],'Identidad de escena')
    allowed = editable(model,catalog)
    moves = doc['moves']
    check(type(moves) is dict and moves and moves.keys()<=allowed,'Selección no editable')
    originals = scenes.frost.load(row)
    for guid,change in moves.items():
        check(type(change) is dict and set(change)=={'before','after'},'Movimiento')
        xyz = model['items'][guid]['body']['Local location matrix'][1][1]
        before,after = change['before'],change['after']
        check(type(before) is list and type(after) is list and len(after)==2 and
              all(type(x) in (float,int) and math.isfinite(x) for x in before+after)
              and before==[xyz[0],xyz[2]] and before!=after,'Posición original')
        check(all(abs(x)<=10000 and struct.unpack('<f',struct.pack('<f',x))[0]==x for x in after),
              'Fuera de rango o pérdida de precisión')
        xyz[0],xyz[2]=after
    result = scenes.encode(model,codec)
    check(len(result)==len(originals) and result!=originals,'Tamaño inesperado')
    rebuilt = scenes.decode(result,codec,catalog)
    for guid,change in moves.items():
        xyz = rebuilt['items'][guid]['body']['Local location matrix'][1][1]
        check([xyz[0],xyz[2]]==change['after'],'Relectura de posición')
        xyz[0],xyz[2]=change['before']
    check(scenes.encode(rebuilt,codec)==originals,'Restauración distinta')
    return dict(scene=row['id'],moves=len(moves),sha=scenes.frost.digest(result),restored=True)


def unique(pairs):
    check(len(pairs)==len(dict(pairs)),'Clave repetida')
    return dict(pairs)


def run(doc=None):
    codec = scenes.entities.Codec(scenes.profile.schema())
    result = {}
    with closing(scenes.frost.db_open()) as f1:
        f1.row_factory=sqlite3.Row
        catalog=scenes.templates(f1)
        for key,group in scenes.inventory(f1).items():
            row=group['binaryscene']
            if not key.startswith('citymaps/') or (doc is not None and doc.get('scene')!=row['id']):
                continue
            model=scenes.read_scene(row,codec,catalog)
            if doc is not None:
                if doc.get('schema')=='FrostDesign/1':
                    import design_trial
                    check(set(doc)=={'scene','sha','schema','design','moves'} and doc['sha']==row['sha'],'Identidad del diseño')
                    design=doc['design']
                    if doc['moves']:
                        trial(dict(scene=row['id'],sha=row['sha'],schema='FrostMap/1',moves=doc['moves']),row,model,codec,catalog)
                        model=scenes.read_scene(row,codec,catalog)
                    geometry=design_trial.layout(design,row,model,codec,catalog,preview(row,model,codec,catalog))
                    rules=design.get('rules')
                    setup=design_trial.conditions(rules) if rules and rules['scenario']!='custom' else None
                    return dict(scene=row['id'],moves=len(doc['moves']),restored=True,geometry=geometry,setup=setup)
                return trial(doc,row,model,codec,catalog)
            result[row['id']]=preview(row,model,codec,catalog)
    check(doc is None and len(result)==14,'Perfil de ciudad desconocido')
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',type=Path)
    path=parser.parse_args().check
    doc=None
    if path:
        check(path.stat().st_size<=1048576,'Archivo demasiado grande')
        doc=json.loads(path.read_bytes(),object_pairs_hook=unique)
        check(type(doc) is dict,'Proyecto no válido')
    print(json.dumps(run(doc),allow_nan=False,separators=(',',':')))
