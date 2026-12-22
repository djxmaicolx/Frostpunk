"""Coordenadas locales del árbol declarado. Los controles que se crean al jugar no figuran aquí."""
from math import sin,cos,radians
import json,struct

def transform(p,parent):
    a,b,c,d,tx,ty=parent
    x,y=p['Position'][:2]
    w,h=p['Size'][:2]
    sx,sy=p['Scale'][:2]
    ax,ay=p['Anchor'][:2] if p['Anchor by'] else (w/2,h/2)
    z=radians(p['Rotation'][2])
    u,v=cos(z),sin(z)
    m,n,q,r=(a*u+c*v)*sx,(b*u+d*v)*sx,(c*u-a*v)*sy,(d*u-b*v)*sy
    return (m,n,q,r,tx+a*x+c*y-m*ax-q*ay,ty+b*x+d*y-n*ax-r*ay)

def compile_drawing(nodes,routes,folder):
    for name,route in routes.items():
        draw=[]
        deferred=[]
        def visit(uid,parent,clips,instance=None):
            node=nodes[uid]
            p=instance if instance is not None else node['attributes']
            if p['Disabled'] or p['Hidden'] and uid!=route['root']:return
            if 'link' in node:
                visit(node['link'],parent,clips,node['instance'])
                return
            m=transform(p,parent)
            w,h=p['Size'][:2]
            if p.get('Texture') and w>0 and h>0:
                if p['Replace color with blur'] or p['Blend mode']!=1 or p['Dock'] or p['Mask mode']:
                    deferred.append(uid)
                else:
                    texture=p['Texture'].replace(chr(92),'/').split('/')[-1].lower().removesuffix('.dds')
                    tile=[p['Tile '+k] for k in ('index X','index Y','count X','count Y')]
                    red,green,blue,alpha,scale=struct.unpack('<4Bf',bytes.fromhex(p['Color']))
                    draw.append(dict(id=uid,name=node['name'],matrix=m,size=[w,h],texture=texture,tile=tile,
                                     rgba=[red*scale/255,green*scale/255,blue*scale/255,alpha/255],clips=clips))
            if node['kind'] in ('Text','TemplateView','Table') or p.get('Auto layout'):deferred.append(uid)
            if p['Clip children'] or p['Clip children (Stencil)']:
                clips=clips+[[*m,w,h]]
            for child in node['children']:visit(child,m,clips)
        visit(route['root'],(1,0,0,1,0,0),[])
        path=folder/('Layers-'+name+'.json')
        path.write_text(json.dumps(dict(draw=draw,deferred=deferred),separators=(',',':'),allow_nan=False))

if __name__=='__main__':
    from pathlib import Path
    import sys
    out=Path(sys.argv[1])
    folder=out/'PanelArt'
    compile_drawing(json.loads((folder/'Tree.json').read_bytes())['nodes'],json.loads((out/'NativeRoutes.json').read_bytes()),folder)
