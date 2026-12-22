"""Escena original para el banco de Blender. Ejecutar solo en una sesión de fábrica."""
import math
import random
import sys
from pathlib import Path
import bpy
from mathutils import Vector, noise
from math import sin, cos, pi, hypot, atan2, exp

out = Path(sys.argv[sys.argv.index('--')+1]).resolve()
dest = out / 'Las Tres Agujas.blend'
if not bpy.app.background or bpy.data.filepath or dest.exists():
    raise RuntimeError('Usa Blender en segundo plano, sin proyecto abierto y con destino nuevo.')
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene['id'] = 'las_tres_agujas'
scene['title'] = 'Las Tres Agujas'
scene['description'] = 'Tres agujas de roca dividen la cuenca. Entre ellas se abren tres pasos hacia los bosques y las vetas del glaciar.'
scene['info'] = 'Carbón al norte, hierro al sureste y madera al suroeste.'
rng = random.Random(127)
noise.seed_set(127)


def collection(name):
    col = bpy.data.collections.new(name)
    scene.collection.children.link(col)
    return col


def mesh(name, verts, faces, group, edges=()):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, edges, faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    group.objects.link(obj)
    return obj


def material(name, rgb):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    shader = next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    shader.inputs['Base Color'].default_value = (*rgb, 1)
    shader.inputs['Roughness'].default_value = 0.88
    return m


def xy(t, r, w=0):
    return r*cos(t)-w*sin(t), r*sin(t)+w*cos(t)


def radius(t):
    return 165-35*sin(3*t)+6*sin(5*t-1)+4*cos(11*t)+2*sin(17*t)


def smooth(v):
    v = min(1, max(0, v))
    return v*v*(3-2*v)


arms = [pi/2, -pi/6, 7*pi/6]
peaks = [(*xy(t+pi/3, r), a, b, t+pi/3) for t, r, a, b in zip(arms, (90, 92, 88), (22, 17, 24), (15, 21, 14))]


def height(x, y):
    t = atan2(y, x)
    u = hypot(x, y)-radius(t)
    h = 0
    if u > 0:
        n = noise.fractal((x/27, y/27, 0.71), 0.9, 2.1, 5)
        ridge = abs(noise.noise((x/13, y/13, 1.8)))
        h = smooth(u/19)*(11+4.8*n+5*ridge+2.6*cos(u/6+n*4))
    for j, (px, py, a, b, angle) in enumerate(peaks):
        dx, dy = x-px, y-py
        s, v = xy(-angle, dx, dy)
        q = hypot(s/a, v/b)
        if q < 1:
            edge = q+0.07*sin(5*atan2(v, s)+j)*q
            h = max(h, smooth((1-q)/0.28)*(19-12*edge+3*noise.noise((x/6, y/6, 1))))
    return min(19.8, max(0, h))


land = collection('01 · Relieve editable')
limits = collection('02 · Perímetro y exclusiones')
resources = collection('03 · Recursos por vértice')
guides = collection('04 · Maqueta de referencia · no se exporta')
coords = [(i-127.5)*500/255 for i in range(-1, 257)]
n = len(coords)
verts = [(x, y, height(x, y)) for y in coords for x in coords]
faces = [(k, k+1, k+n+1, k+n) for j in range(n-1) for i in range(n-1) for k in [j*n+i]]
terrain = mesh('Terrain', verts, faces, land)
snow = material('Nieve azul', (0.73, 0.84, 0.93))
ice = material('Hielo fracturado', (0.31, 0.5, 0.65))
stone = material('Pizarra', (0.079, 0.13, 0.19))
pine = material('Pino', (0.025, 0.115, 0.125))
bronze = material('Centro', (0.7, 0.19, 0.035))
for m in (snow, ice, stone):
    terrain.data.materials.append(m)
for p in terrain.data.polygons:
    p.material_index = 2 if p.normal.z < 0.64 else int(p.normal.z < 0.86)
    p.use_smooth = p.material_index != 2


def ring(name, pts, index):
    count = len(pts)
    o = mesh(name, [(x, y, 0.25) for x, y in pts], [], limits, [(i, (i+1) % count) for i in range(count)])
    o['ring'] = index
    o.show_in_front = True


angles = [-2*pi*j/120 for j in range(120)]
ring('Área de construcción', [xy(t, radius(t)-6) for t in angles], 0)
for i, (x, y, a, b, t) in enumerate(peaks, 1):
    pts = []
    for j in range(24):
        dx, dy = xy(t, (a+4)*cos(pi*j/12), (b+4)*sin(pi*j/12))
        pts.append((x+dx, y+dy))
    ring('Aguja '+str(i), pts, i)


def sites(name, pts):
    o = mesh(name, [(x, y, 0) for x, y in pts], [], resources)
    o['kind'] = name
    o.show_in_front = True


forests = []
for j in range(443):
    k = j % 6
    t = arms[k//2]
    dist = (114, 132, 112, 137, 132, 111)[k]
    r = 22*math.sqrt((j//6+0.45)/74)
    a = 2.39996323*(j//6)+k
    forests.append(xy(t, dist+1.23*r*cos(a)+rng.uniform(-1, 1),
                      (1 if k % 2 else -1)*31+0.84*r*sin(a)+rng.uniform(-1, 1)))
sites('Árboles', forests)
for t, kind, deposit in zip(arms, ('Carbón', 'Acero', 'Madera'),
                            ('Veta de carbón', 'Mineral de hierro', 'Madera subterránea')):
    sites(kind, [xy(t, u, v) for u, v in [(49,-24),(49,0),(49,24),(72,-13),(72,13)]])
    sites(deposit, [xy(t, 171, -16), xy(t, 171, 16)])
sites('Acero extra', [xy(arms[0], 91, 11)])
sites('Restos', [xy(t, u, v) for t in arms for u, v in [(88,-10),(105,0),(120,0),(139,0)]])

# La maqueta de pinos y la baliza solo sirven para encuadrar la cuenca.
vtx, polys = [], []


def cone(x, y, z, r, h, sides=7, top=0.01):
    k = len(vtx)
    for dz, rad in [(0, r), (h, top)]:
        vtx.extend((x+rad*cos(2*pi*j/sides), y+rad*sin(2*pi*j/sides), z+dz) for j in range(sides))
    for j in range(sides):
        a, b = k+j, k+(j+1) % sides
        polys.append((a, b, b+sides, a+sides))
    polys.append(tuple(range(k+sides, k+2*sides)))


for x, y in forests:
    scale = rng.uniform(0.65, 1.22)
    for i in range(3):
        cone(x, y, scale*(0.6+i*1.6), scale*(1.9-0.4*i), 3.8*scale)
trees = mesh('Bosques · vista de referencia', vtx, polys, guides)
trees.data.materials.append(pine)
vtx, polys = [], []
for z, r, h, top in [(0, 7, 1, 7), (1, 5, 5, 3), (6, 4, 2, 4), (8, 2.5, 6, 3)]:
    cone(0, 0, z, r, h, 24, top)
mesh('Generador · origen', vtx, polys, guides).data.materials.append(bronze)
scene.world = bpy.data.worlds.new('Luz polar')
scene.world.color = (0.32, 0.44, 0.64)
bpy.ops.object.light_add(type='SUN', location=(-150, -120, 180))
sun = bpy.context.object
sun.rotation_euler = Vector((1, 0.43, -0.53)).to_track_quat('-Z', 'Y').to_euler()
sun.data.energy = 4
sun.data.angle = 0.07
sun.data.color = (1, 0.87, 0.71)
bpy.ops.object.camera_add(location=(40, -390, 540))
cam = bpy.context.object
cam.rotation_euler = (Vector((0, 18, 0))-cam.location).to_track_quat('-Z', 'Y').to_euler()
cam.data.type = 'ORTHO'
cam.data.ortho_scale = 504
cam.data.clip_end = 2000
scene.camera = cam
scene.render.engine = 'CYCLES'
scene.cycles.samples = 5
scene.cycles.max_bounces = 2
scene.cycles.use_denoising = True
scene.render.resolution_x = 1400
scene.render.resolution_y = 1120
scene.render.resolution_percentage = 100
scene.render.film_transparent = True
scene.render.filepath = '//Vista.png'
for area in bpy.context.screen.areas:
    if area.type == 'VIEW_3D':
        s = area.spaces.active
        s.clip_end = 3000
        s.region_3d.view_distance = 405
        s.region_3d.view_rotation = cam.rotation_euler.to_quaternion()
        s.region_3d.view_perspective = 'ORTHO'
        s.shading.color_type = 'MATERIAL'
        s.overlay.show_floor = s.overlay.show_axis_x = s.overlay.show_axis_y = False
        s.overlay.show_extras = False
bpy.ops.object.select_all(action='DESELECT')
bpy.context.view_layer.objects.active = terrain
bpy.ops.wm.save_as_mainfile(filepath=str(dest), compress=True)
bpy.ops.render.render(write_still=True)
