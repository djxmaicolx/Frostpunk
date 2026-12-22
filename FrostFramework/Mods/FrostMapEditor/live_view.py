"""Intercambio local de poses, clics y altura de la escena actualmente abierta."""
import math
import os
from pathlib import Path
import tempfile

import frostendless
import frostmaps
import integration as api
import live_objects
from project_terrain import HALF, SIDE


def sample(field,x,z):
    scale,amplitude,cx,cz=field.frame
    u=(x-cx)*64/scale+SIDE/2
    v=(z-cz)*64/scale+SIDE/2
    if 0<=u<SIDE and 0<=v<SIDE:
        return HALF.unpack_from(field.data,144+2*(int(v)*SIDE+int(u)))[0]*amplitude
    return None


def intersect(field,ray):
    """Primera intersección del rayo de la cámara con la altura editada."""
    api.require(type(ray) is list and len(ray)==6 and
                all(frostmaps.number(n,-10000,10000) for n in ray),'EDITOR_RAY')
    x,y,z,a,b,c=ray
    api.require(.98<math.hypot(a,b,c)<1.02,'EDITOR_RAY')
    scale,amplitude,cx,cz=field.frame
    start,stop=0.,4096.
    for delta,direction,half in [(x-cx,a,32*scale),(z-cz,c,32*scale),(y,b,amplitude)]:
        if abs(direction)<1.e-7:
            api.require(abs(delta)<=half,'EDITOR_PICK_OUTSIDE')
            continue
        lo,hi=sorted(((-half-delta)/direction,(half-delta)/direction))
        start,stop=max(start,lo),min(stop,hi)
    step=scale/128
    t=start
    while t<=stop:
        h=sample(field,x+t*a,z+t*c)
        if h is not None and y+t*b<=h:
            return [round(x+t*a,2),round(z+t*c,2)]
        t+=step
    raise RuntimeError('EDITOR_PICK_OUTSIDE')


class View:
    def __init__(self,box,session):
        self.box=box
        self.session=session
        self.modified=False
        live_objects.prime(session.framework,session.project)

    def pick(self,cmd):
        status=self.session.dispatch({'op':'status','revision':cmd.get('revision')})
        if status['ok']:
            try:
                api.require(set(cmd)=={'op','revision','ray'},'EDITOR_RAY')
                self.session._bind()
                status['pos']=intersect(self.session.project._height,cmd['ray'])
            except RuntimeError:
                status.update(ok=False,error='EDITOR_PICK_OUTSIDE')
        return dict(status,op='pick')

    def stroke(self,cmd,*,preview=False):
        status=self.session.dispatch({'op':'status','revision':cmd.get('revision')})
        if not status['ok']:
            return dict(status,op='stroke')
        try:
            api.require(set(cmd)=={'op','revision','tool','radius','strength','rays'} and
                        type(cmd['rays']) is list and 1<=len(cmd['rays'])<=256,'EDITOR_RAY')
            self.session._bind()
            field=self.session.project._height
            points=[intersect(field,ray) for ray in cmd['rays']]
        except RuntimeError as err:
            return dict(status,op='stroke',ok=False,error=str(err).split(' ',1)[0])
        if preview:
            # La vista previa nunca consume una revisión ni toca la pila de deshacer.
            # El controlador atiende una sola orden a la vez. Revertir antes de
            # salir, incluido el caso de falta de espacio en la carpeta temporal.
            restore=field.stroke(cmd['tool'],points,cmd['radius'],cmd['strength'])
            try:
                self._write(field.data,'Preview.r16')
            finally:
                restore()
            return dict(ok=True,preview=True,revision=self.session.revision)
        return self.session.dispatch(dict(op='stroke',tool=cmd['tool'],revision=cmd['revision'],
                                     points=points,radius=cmd['radius'],strength=cmd['strength']))

    def publish(self,reply,refresh=False):
        if not reply.get('ok'):
            return
        op=reply['op']
        if op not in ('resource','structure','move','remove','generator','brush','stroke','list','reopen','undo'):
            return
        s=self.session
        # El primer listado y Reabrir también necesitan la altura del documento.
        s._bind()
        reply['poses']=live_objects.poses(s.project,rendered=True)
        if op in ('brush','stroke'):
            self.modified=True
        if not refresh and not (self.modified and op in ('brush','stroke','reopen','undo','list')):
            return
        # Dos resoluciones sin cabecera. La publicación atómica evita leer un
        # trazo a medias. Solo se conserva el último hasta que lo consume Liquid.
        self._write(s.project._height.data,'Height.r16')
        reply['height']=True

    def _write(self,raw,name):
        low=frostendless.downsample(raw,bytes(144+2*1024**2),2,4)
        with tempfile.NamedTemporaryFile(dir=self.box,delete=False) as out:
            out.write(memoryview(raw)[144:])
            out.write(memoryview(low)[144:])
        path=Path(out.name)
        try:
            os.replace(path,self.box/name)
        finally:
            path.unlink(missing_ok=True)
