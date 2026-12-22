"""Muestreo de la superficie evaluada y generación de las capas propias de la ciudad."""
import bpy
import json
import struct
import sys
import numpy as np
from pathlib import Path
from mathutils.bvhtree import BVHTree

out=Path(sys.argv[sys.argv.index('--')+1])
scene=bpy.context.scene
deps=bpy.context.evaluated_depsgraph_get()
obj=scene.objects['Terrain'].evaluated_get(deps)
world=[obj.matrix_world@v.co for v in obj.data.vertices]
obj.data.calc_loop_triangles()
faces=[tuple(f.vertices) for f in obj.data.loop_triangles]
if any((world[b]-world[a]).cross(world[c]-world[a]).z<=0 for a,b,c in faces):
    raise ValueError('Superficie invertida')
bvh=BVHTree.FromPolygons(world,faces,all_triangles=True)
def sample(x,y):
    # Los rayos sobre vértices compartidos pueden caer justo entre dos caras.
    p=bvh.ray_cast((x,y,128),(0,0,-1),140)[0]
    if p is None:
        p=bvh.ray_cast((x+.0002,y+.0001,128),(0,0,-1),140)[0]
    if p is None or not -.001<=p.z<=100:
        raise ValueError(f'Altura fuera de rango en {x}, {y}, {p}')
    return max(0,p.z)
def coords(ob):
    o=ob.evaluated_get(deps)
    return [[v.x,v.y] for v in (o.matrix_world@v.co for v in o.data.vertices)]
sites={}
rings={}
for o in scene.objects:
    if 'kind' in o:
        if o['kind'] in sites:raise ValueError(o.name)
        sites[o['kind']]=coords(o)
        for x,y in sites[o['kind']]:
            if sample(x,y)>.05:raise ValueError((o.name,x,y))
    if 'ring' in o:
        if o['ring'] in rings:raise ValueError(o.name)
        rings[o['ring']]=coords(o)
doc={k:scene[k] for k in ('id','title','info','description')}
doc.update(sites=sites,rings=[rings[i] for i in range(len(rings))])
(out/'layout.json').write_text(json.dumps(doc,ensure_ascii=False,allow_nan=False))
axis=np.linspace(-384,384,513)
h=np.array([[sample(x,y) for x in axis] for y in axis])
print('Relieve',h.shape,h.min(),h.max(),{k:len(v) for k,v in sites.items()})
def image(name,n,fmt,body,levels=1):
    header=struct.pack('<4I',n,n,fmt,levels)
    sizes=[n>>i for i in reversed(range(levels))]
    stride={21:4,111:2,0x35545844:1}[fmt]
    for s in sizes:header+=struct.pack('<HHI',s,s,stride*s*s)
    if len(body)!=sum(s*s*stride for s in sizes):raise ValueError(name)
    (out/(name+'.texture')).write_bytes(header.ljust(144,b'\0')+body)
def resize(n):
    u=(np.arange(n)+.5)*512/n
    i=u.astype(int)
    f=u-i
    t=h[:,i]*(1-f)+h[:,i+1]*f
    return (t[i]*(1-f[:,None])+t[i+1]*f[:,None]).astype('f')
for low in (False,True):
    tag='_low' if low else ''
    n=1024 if low else 4096
    image('hm'+tag,n,111,(resize(n)/100).astype('<f2').tobytes())
    n=1024 if low else 2048
    z=resize(n)
    slope=np.hypot(*np.gradient(z,768/n))
    layer=np.where(slope>.92,3,np.where(slope>.47,1,0)).astype('u1')
    image('materiallayer'+tag,n,21,np.repeat(layer,4,axis=1).tobytes())
    image('materialblend'+tag,n,0x35545844,bytes.fromhex('ff0000000000000000f8000000000000')*(n*n//16))
    levels=1 if low else 12
    image('complementarypbr'+tag,n,21,bytes([0,128,172,128])*sum((n>>i)**2 for i in range(levels)),levels)
image('density',64,21,bytes([255,255,255,255])*4096)
image('softness',64,21,bytes(4*4096))
# Fotograma de la cámara del proyecto para la ficha de Infinito.
scene.render.resolution_x=1440
scene.render.resolution_y=810
scene.render.filepath=str(out/'cover.png')
scene.cycles.samples=4
scene.camera.data.ortho_scale=670
bpy.ops.render.render(write_still=True)
img=bpy.data.images.load(str(out/'cover.png'))
pixels=np.empty(1440*810*4,dtype=np.float32)
img.pixels.foreach_get(pixels)
rgb=pixels.reshape(810,1440,4)[::-1,:,[2,1,0,3]].copy()
rgb[:,:,:3]=np.where(rgb[:,:,:3]<=.0031308,12.92*rgb[:,:,:3],1.055*rgb[:,:,:3]**(1/2.4)-.055)
(out/'cover.texture').write_bytes(struct.pack('<4I2HI',1440,810,21,1,1440,810,1440*810*4).ljust(144,b'\0')+np.clip(rgb*255+.5,0,255).astype('u1').tobytes())
