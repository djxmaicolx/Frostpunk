"""Muestreo vertical de un terreno editable en Blender. Sin acceso al juego."""
import base64
import json
import math
import sys
import bpy
from mathutils.bvhtree import BVHTree


def export(scene):
    deps = bpy.context.evaluated_depsgraph_get()
    if 'Terrain' not in scene.objects or scene.objects['Terrain'].type!='MESH':
        raise ValueError('Nombra Terrain a la malla de terreno.')
    obj = scene.objects['Terrain'].evaluated_get(deps)
    mesh = obj.data
    world = [obj.matrix_world @ v.co for v in mesh.vertices]
    mesh.calc_loop_triangles()
    triangles = [tuple(f.vertices) for f in mesh.loop_triangles]
    if not world or not triangles or any(not -20 <= p.z <= 19.84375 for p in world):
        raise ValueError('El terreno debe estar entre −20 y 19,84375 m.')
    for i, j, k in triangles:
        if (world[j]-world[i]).cross(world[k]-world[i]).z <= 0:
            raise ValueError('El relieve necesita una única superficie orientada hacia arriba.')
    bvh = BVHTree.FromPolygons(world, triangles, all_triangles=True)

    def sample(x, y):
        p = bvh.ray_cast((x, y, 25), (0, 0, -1), 50)[0]
        if p is None:
            raise ValueError(f'Falta terreno en {x}, {y}')
        return p.z

    def points(o):
        data = o.evaluated_get(deps)
        return [[p.x, p.y] for p in (data.matrix_world @ v.co for v in data.data.vertices)]

    rings = sorted((o for o in scene.objects if 'ring' in o), key=lambda o: o['ring'])
    if [o['ring'] for o in rings] != list(range(len(rings))):
        raise ValueError('Los límites deben numerarse desde cero.')
    sites = {}
    for o in scene.objects:
        if 'kind' in o:
            kind = o['kind']
            if kind in sites:
                raise ValueError('Grupo duplicado · '+kind)
            sites[kind] = points(o)
            for x, y in sites[kind]:
                if abs(sample(x, y)) > 0.1:
                    raise ValueError(f'{kind} fuera del suelo plano · {x}, {y}')
    h = bytearray()
    for j in range(256):
        for i in range(256):
            x, y = (i-127.5)*500/255, (127.5-j)*500/255
            z = sample(x, y)
            if math.hypot(x, y) < 22 and abs(z) > 0.05:
                raise ValueError('Reserva 22 m de suelo plano para el generador.')
            h.append(round(128+z*6.4))
    print('Blender → FrostEditor', len(world), 'vértices, rango', min(h), max(h))
    return dict(schema='BlenderMap/1', heights=base64.b64encode(h).decode(),
                sites=sites, rings=[points(o) for o in rings],
                **{k: scene[k] for k in ('id', 'title', 'description', 'info')})


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--')+1:]
    if len(args)==2:
        bpy.ops.wm.open_mainfile(filepath=args[1], load_ui=False, use_scripts=False)
        for key in ('id', 'title', 'description', 'info'):
            if key not in bpy.context.scene:
                bpy.context.scene[key]=''
    data = export(bpy.context.scene)
    with open(args[0], 'x', encoding='utf8') as f:
        json.dump(data, f, ensure_ascii=False, allow_nan=False)
