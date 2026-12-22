"""Maqueta original. Ejecutar en Blender de fábrica en segundo plano."""
import bpy
import sys
import random
from pathlib import Path
from math import sin, cos, exp, pi, sqrt, hypot
from mathutils import Vector, noise

out=Path(sys.argv[sys.argv.index('--')+1]).resolve()
dest=out/'Paso del Acorazado.blend'
if not bpy.app.background or bpy.data.filepath or dest.exists():
    raise RuntimeError('Usa un destino nuevo y Blender en segundo plano.')
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene['id']='paso_del_acorazado'
scene['title']='Paso del Acorazado'
scene['description']='Dos cordilleras encauzan el viento. Al norte, un acorazado se ha detenido en la nieve. Sus orugas marcan la ruta hasta el generador.'
scene['info']='Bosques al pie de las laderas. Carbón al oeste y hierro al este.'
rng=random.Random(816)
noise.seed_set(816)
def group(name):
    g=bpy.data.collections.new(name)
    scene.collection.children.link(g)
    return g
land=group('01 · Cordilleras y huellas')
limits=group('02 · Construcción')
sites=group('03 · Ciudad y recursos')
art=group('04 · Referencias visuales')
def mesh(name,verts,faces,col,edges=()):
    m=bpy.data.meshes.new(name)
    m.from_pydata(verts,edges,faces)
    m.update()
    o=bpy.data.objects.new(name,m)
    col.objects.link(o)
    return o
def mat(name,rgb):
    m=bpy.data.materials.new(name)
    m.diffuse_color=(*rgb,1)
    m.use_nodes=True
    p=next(x for x in m.node_tree.nodes if x.type=='BSDF_PRINCIPLED')
    p.inputs['Base Color'].default_value=(*rgb,1)
    return m
snow=mat('Nieve fresca',(.76,.87,.96))
ice=mat('Hielo',(.25,.42,.55))
rock=mat('Gneis',(.065,.092,.13))
pine=mat('Abetos',(.014,.064,.071))
steel=mat('Acero',(.077,.085,.095))
copper=mat('Cobre',(.66,.21,.036))
track=mat('Nieve prensada',(.39,.55,.66))

def axis(y):
    return 17*sin(y/68)+7*sin(y/42)
def width(y,side):
    return 89+11*cos(y/49+side)+6*sin(y/19+side)+3*sin(y/11)-17*(abs(y)/384)**2
def smooth(t):
    t=min(1,max(0,t))
    return t*t*(3-2*t)
def height(x,y):
    side=1 if x>axis(y) else -1
    d=abs(x-axis(y))-width(y,side)
    if d<=0:
        u=abs(abs(x-13)-7.5)
        return (.075+.12*abs(sin(y*1.35)))*smooth((2.4-u)/1.3)*smooth((y-186)/6)
    fold=noise.fractal((x/43,y/58,2.4),.84,2.12,6)
    fine=abs(noise.noise((x/8,y/13,4)))
    shelf=18*smooth(d/14)+22*smooth((d-22+9*fold)/27)
    ridges=18*(1+sin(y/29+side*2+d/38))+18*abs(sin(d/26+fold))
    return max(0,min(99,shelf+smooth(d/26)*(ridges+17*fold+7*fine-4)))
n=515
verts=[(x,y,height(x,y)) for j in range(n) for y in [(j-257)*1.5] for i in range(n) for x in [(i-257)*1.5]]
terrain=mesh('Terrain',verts,[(k,k+1,k+n+1,k+n) for j in range(n-1) for i in range(n-1) for k in [j*n+i]],land)
for m in (snow,ice,rock,track):terrain.data.materials.append(m)
for p in terrain.data.polygons:
    p.material_index=3 if p.center.y>186 and 5<abs(p.center.x-13)<10 else (2 if p.normal.z<.51 else int(p.normal.z<.74))
    p.use_smooth=p.material_index!=2
def ring(name,coords,index):
    o=mesh(name,[(x,y,.2) for x,y in coords],[],limits,[(i,(i+1)%len(coords)) for i in range(len(coords))])
    o['ring']=index
    o.show_in_front=True
ys=list(range(-220,221,5))
ring('Corredor edificable',[(axis(y)+s*(width(y,s)-7),y) for s in (-1,1) for y in (ys if s<0 else ys[::-1])],0)
ring('Reserva del casco',[(-2,114),(28,114),(28,192),(-2,192)],1)
def points(kind,coords):
    o=mesh(kind,[(x,y,0) for x,y in coords],[],sites)
    o['kind']=kind
    o.show_in_front=True
points('Generator',[(0,0)])
points('Ship',[(13,153)])
points('Spawn',[(0,-118)])
points('Coal',[(-44,-19),(-46,5),(-36,29),(-19,56),(-44,66)])
points('Wood',[(37,18),(43,42),(25,60),(7,79),(32,87)])
points('Steel',[(31,-31),(11,-53),(-17,-62),(-42,-53),(44,-58)])
points('CoalMine',[(-61,-99),(-44,108)])
points('IronMine',[(54,-105),(57,122)])
points('Drill',[(-50,-170),(44,-178)])
trees=[]
for cx,cy,r in [(-55,158,17),(51,165,14),(-54,-135,17),(27,-145,16),(-14,-190,13),(64,-5,12),(-24,199,12)]:
    for j in range(50):
        a=j*2.3999632
        x,y=cx+r*sqrt(j/50)*cos(a),cy+1.23*r*sqrt(j/50)*sin(a)
        if abs(x-axis(y))<width(y,1 if x>axis(y) else -1)-10 and (y<105 or x< -5 or x>31):
            trees.append((x,y))
points('Trees',trees)

def solid(name,parts,material):
    v,f=[],[]
    for x,y,z,r,w,h,top,count in parts:
        k=len(v)
        for t,scale in [(0,1),(h,top)]:
            v.extend((x+scale*r*cos(2*pi*j/count),y+scale*w*sin(2*pi*j/count),z+t) for j in range(count))
        for j in range(count):
            a,b=k+j,k+(j+1)%count
            f.append((a,b,b+count,a+count))
        f.append(tuple(range(k+count,k+2*count)))
    mesh(name,v,f,art).data.materials.append(material)
solid('Abetos',[(x,y,h*i*1.25,h*(1.55-i*.3),h*(1.55-i*.3),3.7*h,.01,7) for x,y in trees for h in [rng.uniform(.8,1.48)] for i in range(3)],pine)
solid('Torre central',[(0,0,0,8,8,2,.95,24),(0,0,2,6,6,7,.55,24),(0,0,9,4,4,9,.85,24)],steel)
solid('Anillos',[(0,0,z,r,r,1,1,24) for z,r in [(2,7),(9,5),(16,4)]],copper)
solid('Acorazado · gálibo',[(13,153,2,11,34,8,.95,12),(13,148,10,7,17,5,.9,8)]+[(13+s*9,y,0,4,10,6,.96,8) for s in [-1,1] for y in [132,153,174]],steel)
solid('Chimeneas',[(13+s*3,154,15,1.9,1.9,6,.86,12) for s in [-1,1]],copper)
scene.world=bpy.data.worlds.new('Amanecer')
scene.world.color=(.31,.45,.69)
bpy.ops.object.light_add(type='SUN')
sun=bpy.context.object
sun.rotation_euler=Vector((.76,.7,-.85)).to_track_quat('-Z','Y').to_euler()
sun.data.energy=4.8
sun.data.angle=.09
sun.data.color=(1,.84,.64)
bpy.ops.object.camera_add(location=(82,-450,392))
cam=bpy.context.object
cam.rotation_euler=(Vector((0,20,0))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'
cam.data.ortho_scale=490
cam.data.clip_end=2500
scene.camera=cam
scene.render.engine='CYCLES'
scene.cycles.samples=6
scene.cycles.max_bounces=2
scene.cycles.use_denoising=True
scene.render.resolution_x=1500
scene.render.resolution_y=1180
scene.render.resolution_percentage=100
scene.render.filepath='//Vista.png'
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        s=area.spaces.active
        s.clip_end=3000
        s.region_3d.view_distance=390
        s.region_3d.view_rotation=cam.rotation_euler.to_quaternion()
        s.region_3d.view_perspective='ORTHO'
        s.shading.color_type='MATERIAL'
        s.overlay.show_floor=s.overlay.show_axis_x=s.overlay.show_axis_y=False
        s.overlay.show_extras=False
bpy.ops.object.select_all(action='DESELECT')
bpy.context.view_layer.objects.active=terrain
bpy.ops.wm.save_as_mainfile(filepath=str(dest),compress=True)
bpy.ops.render.render(write_still=True)
