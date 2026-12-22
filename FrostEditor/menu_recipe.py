"""Composición privada de la receta del menú. No escribe en el juego."""
from copy import deepcopy
from hashlib import sha256
from itertools import count
import re
import ui

BASE='28b359783464c4c41cb8a2bb0baea47ad0a281ab8d156da46decaf00d277464a'

def require(ok):
    if not ok:
        raise ValueError('Diseño o plantilla de menú incompatible.')

def layout(tree):
    node,=[n for n in ui.walk(tree['screen']) if n['name']=='MENU_LAYOUT']
    return node

def caption(node):
    text,=[n for n in ui.walk(node) if n['name'] in ('MENU_OPTION_TEXT','MENU_OPTION_MAIN_TEXT')]
    return text

def assign(node,key,value):
    for item in [node,*node['presets']]:
        if key in item['properties']:
            item['properties'][key]['value']=value

def compose(raw,plan):
    require(sha256(raw).hexdigest()==BASE)
    tree=ui.parse(raw)
    require(ui.serialize(tree)==raw and plan['schema']=='FrostMenu/1')
    box=layout(tree)
    items=deepcopy(plan['items'])
    # Trasladar el botón enlazado por el controlador. Nunca duplicar su identificador.
    taken=set()
    for item in items:
        target=item.get('target')
        if not target: continue
        require(target in ('SCENARIO_BUTTON','ENDLESS_BUTTON','DLC_BUTTON','SETTINGS_BUTTON')
                and re.fullmatch('FE_[A-F0-9]{12}',item['id']) and target not in taken)
        original,=[i for i in items if i['id']==target]
        require(not original['visible'])
        taken.add(target)
    items=[dict(i,id=i.get('target') or i['id']) for i in items if i['id'] not in taken]
    source={n['name']:n for n in box['children']}
    keys=set(source)-{'DOTS_UNDERLINE'}
    require(len(keys)==10 and 10<=len(items)<=20)
    ids=[item['id'] for item in items]
    require(keys<=set(ids) and len(ids)==len(set(ids)))
    def number(key,lo,hi):
        v=plan[key]
        require(type(v) is int and lo<=v<=hi)
        return v
    x,y=number('x',220,1060),number('y',140,580)
    scale=number('scale',45,125)/100
    gap=number('gap',0,20)
    assign(box,'Position',[x,y,0,1])
    assign(box,'Scale',[scale,scale,1,0])
    assign(box,'Vertical',gap)
    counter=count(-1,-1)
    def duplicate(key):
        node=deepcopy(source[key])
        for child in ui.walk(node):
            child['offset']=next(counter)
            for preset in child['presets']:
                preset.update(offset=next(counter),owner_offset=child['offset'])
        return node
    # FrostMenu/1 representa la vista sin partida. El motor alterna estos
    # controles y vuelve a aplicar Hidden al resaltar y pulsar cada botón.
    story=('NEWGAME_BUTTON','CONTINUE_BUTTON')
    visibility={i['id']:i['visible'] for i in items}
    default_story=visibility[story[0]] and not visibility[story[1]]
    children=[]
    shown=0
    for item in items:
        key=item['id']
        custom=key not in keys
        require(not custom or re.fullmatch('FE_[A-F0-9]{12}',key))
        node=duplicate('LOADGAME_BUTTON') if custom else source[key]
        node['name']=key
        visible=item['visible']
        require(type(visible) is bool)
        if visible:
            if shown:
                children.append(duplicate('DOTS_UNDERLINE'))
            shown+=1
        if key in story:
            if not default_story:
                node['properties']['Hidden']['value']=not visible
        else:
            assign(node,'Hidden',not visible)
        text=item['text']
        require(isinstance(text,str) and len(text)<=56 and not any(ord(ch)<32 for ch in text))
        require(not custom or text.strip())
        if text.strip():
            label=caption(node)
            assign(label,'Text',text.strip())
            assign(label,'Localized',False)
        children.append(node)
    require(shown>0)
    box['children']=children
    assign(box,'Size',[350,max(370,shown*32+(shown-1)*(8+gap*2)),0,0])
    result=ui.serialize(tree)
    check=ui.parse(result)
    require(ui.serialize(check)==result and check['guid']==tree['guid'])
    require([n['name'] for n in layout(check)['children'] if n['name']!='DOTS_UNDERLINE']==ids)
    return result
