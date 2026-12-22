"""Completar en la compilación los modelos sin donante directo de la escena."""
from contextlib import closing
from pathlib import Path
import sqlite3
import sys

from integration import require
from structures import HOUSE


def bind(profile):
    """La Casa de FrostRoles es sintética. Leer sus piezas de ambas plantillas F4."""
    original = sys.path[:]
    try:
        sys.path.insert(0,str(Path(__file__).resolve().parents[3]/'FrostLibrary/Tools/FrostDecompiler/F7'))
        from map_export import scenes, spatial
        import campaigns
    finally:
        sys.path[:] = original
    roles = profile['roles']
    codec = scenes.entities.Codec(scenes.profile.schema())
    with closing(scenes.frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        refs = {r['key']:r for r in spatial.graphics.inventory(db)}
    paths = {r['name']:r for r in refs.values()}
    for key in (roles['house'], roles['autumnHouse']):
        ref = refs[key]
        require(ref['sha']==profile['members'][ref['id']][1], 'EDITOR_HOUSE_PROFILE')
        shapes = [[g['key'],[round(x,6) for v in m for x in v]]
                  for g,m in campaigns.parts(ref,paths,codec)]
        main = roles['meshes'][HOUSE]
        shapes.sort(key=lambda pair: pair[0]!=main)
        require(len(shapes)==5 and shapes[0][0]==main and
                roles['visuals'].get(HOUSE,shapes)==shapes,'EDITOR_HOUSE_PARTS')
        roles['visuals'][HOUSE]=shapes
