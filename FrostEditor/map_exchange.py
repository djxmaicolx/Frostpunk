"""Intercambio manual de revisiones con el lector original de FrostMapEditor."""
from pathlib import Path
import json


def transfer(action, root, code, target, scratch):
    import integration as api
    import frostterrain
    from Build.project import Project
    from Build.canvas import PROFILES
    profile=api.read_json(code/'MapProfile.json')
    scene=scratch/'Scene.frostdesign.json'
    terrain=scratch/'Scene.frostterrain'
    meta=scratch/'Info.json'
    if action=='read-map':
        project=Project.open(target,profile)
        scene.write_bytes(json.dumps(project.doc,ensure_ascii=False,allow_nan=False).encode())
        if project.terrain:
            terrain.write_bytes(project.terrain)
        info=dict(id=project.ident,name=project.name,blank=project.blank,variant=project.variant,
                  terrain=bool(project.terrain),endless=project.endless,
                  layers=sorted(PROFILES[project.scene][0]) if project.blank else [])
        meta.write_text(json.dumps(info,ensure_ascii=False))
    else:
        info=api.read_json(meta)
        project=Project(profile,api.read_json(scene),blank=info['blank'],name=info['name'],
                        ident=info['id'],variant=info.get('variant') or None,
                        terrain=terrain.read_bytes() if info['terrain'] else None,endless=info.get('endless'))
    if project.terrain:
        frostterrain.apply(root,{},terrain,api.sha(project.terrain),scene=project.scene)
    if action=='write-map':
        project.save(target)
    print('FrostMapProject/1 ·',len(project.doc['design']['objects']),'objetos ·',project.scene)
