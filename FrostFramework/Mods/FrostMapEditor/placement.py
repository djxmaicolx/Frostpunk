"""El arrastre consulta una parcela sobre un documento temporal, sin abrir otra escena."""
import copy
from collections import deque
import live_objects
import integration as api
import structures
import model_instances


def add(p,key,x,z):
    api.require(type(key) is str and 0<len(key)<=64,'EDITOR_STRUCTURE')
    place=model_instances.place if key.startswith('ff_static_') else structures.place
    return place(p,key,x,z)


def target(view,cmd):
    api.require(type(cmd) is dict and set(cmd)=={'revision','key','ray'},'EDITOR_COMMAND')
    result=view.pick(dict(op='pick',revision=cmd['revision'],ray=cmd['ray']))
    api.require(result['ok'],result.get('error','EDITOR_PICK_OUTSIDE'))
    return result['pos']


def hover(view,cmd):
    # La misma validación, ajuste de anillos y orientación que al soltar.
    # No mutar la pila de deshacer, ni siquiera si ya contiene 64 acciones.
    x,z=target(view,cmd)
    p=copy.copy(view.session.project)
    design=dict(p.doc['design'],objects=list(p._objects))
    p.doc=dict(p.doc,design=design)
    p._history=deque(maxlen=1)
    add(p,cmd['key'],x,z)
    item=p._objects[-1]
    design.update(objects=[item],anchors={})
    row,=live_objects.poses(p,rendered=True)
    row['id']='preview'
    row.pop('guid')
    return dict(ok=True,pose=row,pos=item['pos'])
