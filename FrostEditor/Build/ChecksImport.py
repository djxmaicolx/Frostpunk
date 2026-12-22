"""Genera geometría propia para contrastar la entrada de los cuatro formatos."""
import bpy
import sys
from pathlib import Path
root=Path(sys.argv[-1])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_cube_add(size=2)
bpy.ops.wm.obj_export(filepath=str(root/'cube.obj'))
bpy.ops.export_scene.fbx(filepath=str(root/'cube.fbx'))
bpy.ops.export_scene.gltf(filepath=str(root/'cube.glb'),export_format='GLB')
bpy.ops.export_scene.gltf(filepath=str(root/'cube.gltf'),export_format='GLTF_SEPARATE')
