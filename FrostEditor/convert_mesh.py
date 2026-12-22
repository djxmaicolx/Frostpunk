"""Adaptador local para Blender. No guarda escenas ni ejecuta scripts del activo."""
import bpy
import math
import struct
import sys
from pathlib import Path

source, output = map(Path, sys.argv[sys.argv.index('--')+1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
suffix = source.suffix.lower()
if suffix == '.obj':
    bpy.ops.wm.obj_import(filepath=str(source))
elif suffix == '.fbx':
    bpy.ops.import_scene.fbx(filepath=str(source), use_anim=False, use_image_search=False)
elif suffix in ('.glb', '.gltf'):
    bpy.ops.import_scene.gltf(filepath=str(source))
else:
    raise ValueError('Formato de malla no admitido')
count = 0
with output.open('xb') as stream:
    for entity in bpy.context.scene.objects:
        if entity.type != 'MESH':
            continue
        mesh = entity.data
        mesh.calc_loop_triangles()
        world = entity.matrix_world
        normals = world.to_3x3().inverted_safe().transposed()
        reverse = world.to_3x3().determinant() < 0
        layer = mesh.uv_layers.active
        count += len(mesh.loop_triangles)
        if count > 100000:
            raise ValueError('Máximo de 100 000 triángulos por archivo')
        for tri in mesh.loop_triangles:
            for i in reversed(tri.loops) if reverse else tri.loops:
                x,y,z = world @ mesh.vertices[mesh.loops[i].vertex_index].co
                a,b,c = (normals @ mesh.corner_normals[i].vector).normalized()
                u,v = layer.data[i].uv if layer else (0,0)
                data = x,z,-y,a,c,-b,u,1-v
                if not all(math.isfinite(f) and abs(f)<=10000 for f in data):
                    raise ValueError('Coordenadas fuera de rango')
                stream.write(struct.pack('<8f',*data))
if not count:
    raise ValueError('El activo no contiene triángulos')
print('FrostEditor',count)
