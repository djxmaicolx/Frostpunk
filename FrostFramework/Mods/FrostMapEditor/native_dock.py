"""Reutilizar MAIN_BUTTONS y el ANIM de ConstructionPanel fuera de una ciudad."""
from copy import deepcopy
from integration import require
from recipe_reader import value

BUTTONS = (
    ('HAMMER', 'CONSTRUCTION_BUTTON', 97, (100,101,*range(106,114)), 'Construcción', 'B'),
    ('GOODS', 'ECONOMY_BUTTON', 176, (177,179,180,*range(186,194)), 'Recursos', 'G'),
)


def dock(b, root, main, clock, plan, categories):
    hud = [main['screen'], *main['recipes']]
    time = [clock['screen'], *clock['recipes']]
    require(hud[95]['name']=='MAIN_BUTTONS' and hud[96]['name']=='line_bottom', 'EDITOR_DOCK')
    owner = b.clone(main, hud[95], root, 'FFME_DOCK')
    b.set(owner, Position=(0, 596, 0, 6), Size=(1280,124), **{'Anchor bottom': True})
    for preset in b.owned[owner['offset']]:
        if preset['name']=='MAIN_BUTTONS_HIDE':
            preset['properties']['Position']['value'][1] += 100
    line = b.clone(main,hud[96],owner)
    b.set(line, Position=(115, 35, 0, 1))
    plan['dock'] = [key for key, *_ in BUTTONS]
    plan['goods'] = categories.index('Recursos') if 'Recursos' in categories else None

    def label(key, title, x, y, w, size, gold=False):
        item = b.clone(clock,time[10 if gold else 9],owner,key)
        b.set(item, Position=(x,y,0,16), Size=(w,20), Hidden=False, Disabled=0, Text=title,
              Localized=False, Color=value(time[10 if gold else 9], 'Color'),
              Transparent=False, **{'Anchor by':0, 'Upper case':False, 'Font size':size,
              'Focusable with mouse':False, 'Horizontal alignment':2,'Vertical alignment':2})

    for x,(key,name,index,images,title,shortcut) in zip((510,770),BUTTONS):
        require(hud[index]['name']==name, 'EDITOR_DOCK_SOURCE')
        item = b.clone(main,hud[index],owner,'FFME_'+key)
        b.set(item, Position=(x,59,0,8), Scale=(1,1), Size=(60,60), Hidden=False,
              Disabled=0, Tooltip=None, Transparent=False, **{'Bi-state':True,
              'Focusable with mouse':True,'Displayed shortcut':0})
        # Los avisos de investigación terminada y enfriamiento no existen en edición.
        # Mantener los sonidos y estados gráficos del botón, sin el aviso de campaña.
        item['events'] = {}
        item['animations'] = []
        for j in images:
            require(hud[j]['parent_offset']==hud[index]['offset'], 'EDITOR_DOCK_OWNER')
            b.clone(main,hud[j],item)
        label('TITLE_'+key,title+'  ['+shortcut+']',x,106,99,11)
    label('MODE','EDITOR DE MAPAS',640,50,184,15,True)
    label('FFME_TOTAL','',640,73,186,12)


def construction(b,root,panel):
    nodes=[panel['screen'],*panel['recipes']]
    original=nodes[3]
    require(original['name']=='ANIM' and set(original['events'])=={'OnShow','OnHide'},
            'EDITOR_BUILD_ANIM')
    bar=b.clone(panel,original,root,'FFME_BUILD')
    b.set(bar, Position=(8,552,0,4), Size=(1264,168), Transparent=True, **{'Anchor bottom':True})
    b.runtime_visibility(bar)
    # La animación nativa aplica ANIMSTEP a cada hijo. Mover también las fichas
    # de edición la distancia original CPANEL_SLIDEIN → CPANEL_SLIDEOUT.
    slide=[p for p in panel['presets'] if p['owner_offset']==nodes[2]['offset']
           and p['name'].startswith('CPANEL_SLIDE')]
    dy=abs(value(slide[0],'Position')[1]-value(slide[1],'Position')[1])
    require(dy==92,'EDITOR_BUILD_MOTION')
    source=next(p for p in b.owned[bar['offset']] if p['name']=='SHOW')
    for i,offset in enumerate((dy,dy*.28,0)):
        p=deepcopy(source)
        p.update(offset=next(b.ids),name='ANIMSTEP_'+str(i),active_properties=['Position','Color'])
        p['properties']['Position']['value'][1]+=offset
        fade=next(x for x in panel['presets'] if x['owner_offset']==nodes[6]['offset'] and x['name']==p['name'])
        p['properties']['Color']['value']=value(fade,'Color')
        b.target['presets'].append(p)
        b.owned[bar['offset']].append(p)
    for i in (6,7,9,12,15,18,19):
        node=b.clone(panel,nodes[i],bar,deep=True)
        if i in (9,18,19):
            x,y=value(node,'Position')[:2]
            b.set(node, Position=(x+140, y-14 if i!=18 else y))
    return bar
