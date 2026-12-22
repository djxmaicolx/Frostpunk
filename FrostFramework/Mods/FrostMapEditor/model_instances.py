"""Instancias de una pieza de la biblioteca de modelos del usuario."""
import uuid
import struct
import frostmaps
import frostmesh
import frostroles
from integration import require
from isolated_objects import DONOR


def bind(profile,rows):
    profile['editorModels']={item['asset']: item for item in rows}
    for item in rows:
        profile['dependencies'][item['template']]=['templates/graphics/'+item['label'],1,0,[]]


def merge(payload,rows,extras):
    if not rows:
        return
    for family,parts in extras.items():
        require(payload[family].keys().isdisjoint(parts),'EDITOR_MODEL_COLLISION')
        payload[family].update(parts)
    templates=payload['templates']
    templates[frostmesh.CATALOG]=frostmesh.catalog(templates[frostmesh.CATALOG],
                                                  [(r['template'],r['label']) for r in rows])


def place(project,key,x,z):
    row=project.profile.get('editorModels',{}).get(key)
    require(row and len(project._objects)<1500,'EDITOR_MODEL_REQUIRED')
    obj=dict(id=str(uuid.uuid4()).upper(),name=row['name'],asset=key,amount=1,enabled=True,
             pos=frostmaps.point([x,z]),elevation=0,rotation=0,scale=1,
             solid=False,footprint=[-.5,-.5,.5,.5])
    frostmaps.validate_object(obj)
    project._objects.append(obj)
    project._history.append(project._objects.pop)
    return obj['id']


def append(files,profile,base,objects,stats):
    city=profile['cities'][frostmaps.BUILDERS]
    scene=frostmaps.Scene(files['binaryscene'],city)
    donor=frostmaps.Scene(base['binaryscene'],city).items[DONOR]
    require(donor.kind==1 and len(donor.body)==238,'EDITOR_MODEL_DONOR')
    for o in objects:
        if not o['enabled']:
            continue
        model=profile.get('editorModels',{}).get(o['asset'])
        require(model and 'role' not in o and 'polar' not in o,'EDITOR_MODEL_REQUIRED')
        _,entity=scene.clone(donor,frostmaps.validate_object(o),scene.root,city['layer'])
        entity.template=model['template']
        struct.pack_into('<16f',entity.body,43,*frostroles.IDENTITY)
        entity.transform(*o['pos'],o['elevation'],o['rotation'],o['scale'])
        scene.templates.add(entity.template)
        stats['objects']+=1
    # El prerregistro de los modelos ocurre al entrar en el editor. Preservar
    # cualquier precarga adicional de roles en la última sección de la lista.
    key,at,end=city['reslist']
    res=files['reslist']
    pos=at+4
    for _ in range(struct.unpack_from('<I',res,at)[0]):
        pos=res.index(0,pos+1)+9
    scene.city=dict(city,reslist=[key,at,pos])
    updates={}
    frostmaps.preload(scene,profile,lambda _:res,updates,{})
    files['reslist']=updates.get('scenes',{}).get(int(key,16),res)
    files['binaryscene']=scene.encode()
