"""Cubierta local Y arriba, compartida entre el compilador y las vistas del editor."""
import json
import math
import struct

VERTEX = struct.Struct('<8f')

COLOR, NORMAL = 0xc69b, 0xe400


def settings(data):
    def unique(items):
        if len(dict(items)) != len(items):
            raise ValueError('SNOW_DUPLICATE')
        return dict(items)
    if len(data) > 256:
        raise ValueError('SNOW_SIZE')
    s = json.loads(data.decode('utf8'), object_pairs_hook=unique)
    if (type(s) is not dict or set(s) != {'depth','slope'} or
            any(type(n) is not int for n in s.values()) or
            not 1 <= s['depth'] <= 15 or not 15 <= s['slope'] <= 65):
        raise ValueError('SNOW_SETTINGS')
    return s


def surface(mesh, threshold):


    if not 0 < len(mesh) <= 9600000 or len(mesh) % 96:
        raise ValueError('SNOW_SOURCE')
    x0 = z0 = math.inf
    x1 = z1 = -math.inf
    for x,y,z,a,b,c,u,v in VERTEX.iter_unpack(mesh):
        if not (abs(x)<=10000 and abs(y)<=10000 and abs(z)<=10000 and .999<=a*a+b*b+c*c<=1.001):
            raise ValueError('SNOW_VERTEX')
        x0,x1,z0,z1 = min(x0,x),max(x1,x),min(z0,z),max(z1,z)
    dx,dz = x1-x0,z1-z0
    span = max(dx,dz)
    if min(dx,dz) < 1e-5:
        raise ValueError('SNOW_EMPTY')
    step = max(span/320, math.sqrt(dx*dz/26000))
    nx,nz = round(dx/step),round(dz/step)
    x0 += (dx-nx*step)/2
    z0 += (dz-nz*step)/2
    top = {}
    budget = 4000000
    for t in struct.iter_unpack('<24f',mesh):
        ax,ay,az = t[:3]
        bx,by,bz = t[8:11]
        cx,cy,cz = t[16:19]
        ux,uy,uz = bx-ax,by-ay,bz-az
        vx,vy,vz = cx-ax,cy-ay,cz-az
        det = ux*vz-uz*vx
        if abs(det) < step*step*1e-10:
            continue
        up = abs(det)/math.hypot(det,uy*vz-uz*vy,ux*vy-uy*vx)
        if t[4]+t[12]+t[20] <= 0:
            up = 0
        left = math.ceil((min(ax,bx,cx)-x0)/step-1e-7)
        right = math.floor((max(ax,bx,cx)-x0)/step+1e-7)
        start = math.ceil((min(az,bz,cz)-z0)/step-1e-7)
        end = math.floor((max(az,bz,cz)-z0)/step+1e-7)
        if left > right or start > end:
            continue
        budget -= (right-left+1)*(end-start+1)
        if budget < 0:
            raise ValueError('SNOW_COMPLEXITY')
        for j in range(start,end+1):
            z = z0+j*step-az
            for i in range(left,right+1):
                x = x0+i*step-ax
                u,v = (x*vz-z*vx)/det,(z*ux-x*uz)/det
                if min(u,v,1-u-v) >= -1e-7:
                    sample = (ay+uy*u+vy*v,up)
                    if sample > top.get((i,j),(-math.inf,0)):
                        top[i,j] = sample

    def retains(i,j,n):
        loss = .055*(1+.65*math.sin(i*.23+j*.09)+.35*math.cos(j*.41-i*.16))
        return n >= threshold+loss*(1-threshold)
    return x0,z0,span,step,{k:h for k,(h,n) in top.items() if retains(*k,n)}


def generate(mesh, recipe):
    options = settings(recipe)
    angle = math.radians(options['slope'])
    x0,z0,span,step,top = surface(mesh, math.cos(angle))
    depth = span*options['depth']/1000
    rise = step*math.tan(angle)
    faces,edges = [],set()


    for i,j in sorted(top):
        a,b,c,d = (i,j),(i,j+1),(i+1,j+1),(i+1,j)
        if c not in top:
            continue
        for p,q,r in ((a,b,c),(c,d,a)):
            if q not in top or math.hypot(top[p]-top[q],top[r]-top[q]) > rise+step*1e-5:
                continue
            faces.append((p,q,r))
            for u,v in ((p,q),(q,r),(r,p)):
                if (v,u) in edges:
                    edges.remove((v,u))
                else:
                    edges.add((u,v))
    if not faces:
        raise ValueError('SNOW_EMPTY')
    if len(faces)+2*len(edges) > 100000:
        raise ValueError('SNOW_COMPLEXITY')


    border = {u for u,v in edges}
    points = {}
    for (i,j),h in top.items():
        neighbors = [(i-1,j),(i+1,j),(i,j-1),(i,j+1)]
        near = [top[k] for k in neighbors if k in top and abs(top[k]-h) <= rise]
        smooth = (sum(near)+4*h)/(len(near)+4)
        bank = .25 if (i,j) in border else .75 if any(k in border for k in neighbors) else 1
        drift = .9+.09*math.sin(i*.19+j*.08)+.06*math.cos(j*.33-i*.05)+.035*math.sin(i*.7+j*.41)
        y = max(h+.16*depth,smooth+depth*bank*drift)
        points[i,j] = (x0+i*step,y,z0+j*step)


    adjacent = {}
    for a,b in sorted(edges):
        adjacent.setdefault(a,[]).append(b)
        adjacent.setdefault(b,[]).append(a)
    for _ in range(3):
        moved = {}
        for k,neighbors in adjacent.items():
            if len(neighbors) != 2:
                continue
            a,b = neighbors
            x,y,z = points[k]
            dst = tuple(.4*v+.3*(points[a][i]+points[b][i]) for i,v in enumerate((x,y,z)))
            if math.hypot(dst[0]-x0-k[0]*step,dst[2]-z0-k[1]*step) <= .48*step:
                moved[k] = dst
        points.update(moved)
    sums = {}
    for a,b,c in faces:
        x,y,z = points[a]
        u,v,w = points[b]
        l,m,n = points[c]
        dx,dz = ((v-y)*(n-z)-(w-z)*(m-y))/step**2, ((u-x)*(m-y)-(v-y)*(l-x))/step**2
        area = ((w-z)*(l-x)-(u-x)*(n-z))/step**2
        if area <= 0:
            raise ValueError('SNOW_FOLD')
        for k in (a,b,c):
            s = sums.setdefault(k,[0,0,0])
            s[0] += dx
            s[1] += area
            s[2] += dz
    def vertex(k, normal, bottom=False):
        x,y,z = points[k]
        if bottom:
            y = min(top[k],y-.25*depth)-min(step*.24,depth*.3)
        if abs(y)>10000:
            raise ValueError('SNOW_BOUNDS')
        length = math.hypot(*normal)
        return VERTEX.pack(x,y,z,*(f/length for f in normal),(x-x0)/span,(z-z0)/span)
    verts = {k:vertex(k,n) for k,n in sums.items()}
    raw = bytearray()
    for a,b,c in faces:
        raw.extend(verts[a]+verts[b]+verts[c])

    for a,b in sorted(edges):
        n = (points[a][2]-points[b][2],0,points[b][0]-points[a][0])
        p,q = vertex(a,n),vertex(b,n)
        r,s = vertex(a,n,True),vertex(b,n,True)
        raw.extend(q+p+r+q+r+s)
    if len({raw_slice for raw_slice, in struct.iter_unpack('<32s',raw)}) > 65535:
        raise ValueError('SNOW_PART_LIMIT')
    return bytes(raw)


def compose(mesh, recipe, *, composer=None, owner=None, asset=None):
    """Generar la cubierta de nieve de forma determinista y reclamar su unidad atómica en SessionComposer."""
    opts = settings(recipe)
    if composer is not None and owner and asset:
        composer.claim('world:snow', f'{owner.lower()}/{asset}', owner)
    return generate(mesh, recipe), opts


if __name__ == '__main__':
    from pathlib import Path
    import sys
    folder = Path(sys.argv[1])
    try:
        cap = generate((folder/'input.mesh').read_bytes(),(folder/'snow.json').read_bytes())
        with (folder/'snow.mesh').open('xb') as f:
            f.write(cap)
        print(COLOR,NORMAL)
    except ValueError as exc:
        sys.exit(str(exc))
