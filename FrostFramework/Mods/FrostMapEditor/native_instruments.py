"""Aplicar las recetas de ciudad a la pantalla privada del editor.

Conservar las capas, los estados y las tintas de los originales. Las entradas
permanecen en la raíz para que su identidad sobreviva al cambio de página.
"""
from copy import deepcopy
from functools import lru_cache
import hashlib
from pathlib import Path
import sqlite3
import sys
from contextlib import closing

import ui
from integration import require
from recipe_reader import value

CITY = (
    ('b30fcbf7', '7f68fef983d099301a4d3f9cd16eb1413584967da06f67d94e15e69ac4b1246f'),
    ('b3c346e9', '8db09c9972e8134336f51fd6e77ea5df56908d79a020edb7a4238259c714dac8'),
)
ROOT = Path(__file__).resolve().parents[3]


@lru_cache(maxsize=1)
def selection():
    # SelectionPanel contiene tablas además de controles simples. Decodificar
    # la receta completa con el lector ampliado y aplanar los nodos del SDK.
    sys.path.append(str(ROOT / 'Development/Source/Archive'))
    try:
        from frostarchive_offline import Archive
    finally:
        sys.path.pop()
    directory = ROOT/'FrostLibrary/Corpus/F1'
    archive = Archive(directory)
    uri = (directory/'FrostKnowledge.sqlite').as_uri()+'?mode=ro&immutable=1'
    result = []
    with closing(sqlite3.connect(uri, uri=True)) as db:
        db.row_factory = sqlite3.Row
        for key, digest in CITY:
            raw = archive.read(db.execute("SELECT * FROM resource WHERE pack='templates' AND id=?", (key,)).fetchone())
            require(hashlib.sha256(raw).hexdigest()==digest, 'EDITOR_CITY_SOURCE')
            tree = ui.parse(raw)
            require(ui.serialize(tree)==raw, 'EDITOR_CITY_RECIPE')
            nodes = list(ui.walk(tree['screen']))
            presets = []
            nodes[0]['path']=''
            for node in nodes:
                for child in node.pop('children'):
                    child['parent_offset'] = node['offset']
                    child['path']=node['path']+'/'+(child['name'] or '(unnamed)')
                presets.extend(node.pop('presets'))
            result.append(dict(screen=nodes[0], recipes=nodes[1:], presets=presets))
    return result


def instruments(b, root, clock, panels):
    resources, settings, scenarios, weather, temperature = panels
    window, controls = selection()
    tables = (resources, settings, scenarios, weather, temperature, window, controls, clock)
    top, slider, stories, timeline, thermometer, frame, parts, time = (
        [t['screen'], *t['recipes']] for t in tables)
    origin = {id(node):t for t in tables for node in t['recipes']}
    for t in tables:
        if t is clock:
            continue
        for p in t['presets']:
            b.presets[id(t), p['owner_offset']].append(p)
        for node in t['recipes']:
            b.children[id(t), node['parent_offset']].append(node)
    require(frame[3]['name']=='Background' and parts[1014]['name']=='BUILDING_HEADER' and
            parts[1243]['name']=='BUTTON_SELECT' and parts[1905]['name']=='BUTTON_MINUS' and
            parts[1921]['name']=='BUTTON_PLUS' and timeline[31]['name']=='DAY_CELL' and
            thermometer[37]['name']=='OUTSIDE_VALUE_DIGIT1' and top[103]['name']=='EXT_TIME_PANEL' and
            time[20]['name']=='BUTTON_PAUSE' and slider[88]['name']=='DRAG_ELEMENT', 'EDITOR_CITY_UI')

    def clone(src, parent, name=None, deep=False):
        item = b.clone(origin[id(src)], src, parent, name, deep=deep)
        b.set(item, Tooltip=None)
        return item

    def place(node, x, y, w, h, z=1):
        button = node['class_name']=='UIButtonRecipe'
        b.set(node, Position=(x,y,0,z), Size=(w,h), Anchor=(0,0), Hidden=False, Disabled=0,
              Transparent=node['class_name']=='UIElementRecipe', Tooltip=None,
              **{'Anchor by': 0 if button else 1, 'Bi-state': True, 'Focusable with mouse': button,
                 'Displayed shortcut': 0, 'Anchor bottom': False, 'Anchor right': False})
        return node

    def transition(node, source):
        # Liquid aplica el evento también a los hijos. A los botones y textos
        # de primer nivel se les asigna la misma transición que al panel.
        events = source['events']
        require(not node['events'] and set(events)=={'OnShow','OnHide'}, 'EDITOR_CITY_MOTION')
        stages = events['OnShow']['body']['presets']
        presets = b.presets[id(origin[id(source)]),source['offset']]
        first, last = (next(p for p in presets if p['name']==k['Preset name']['value']) for k in stages)
        node['events'] = deepcopy(events)
        owned = b.owned[node['offset']]
        for src in (first,last):
            step = deepcopy(next(p for p in owned if p['name']=='ENABLED'))
            step.update(offset=next(b.ids), name=src['name'], active_properties=['Color'])
            if 'Position' in src['active_properties']:
                step['active_properties'].append('Position')
                at = value(node,'Position').copy()
                at[1] += value(src,'Position')[1]-value(last,'Position')[1]
                step['properties']['Position']['value'] = at
            color = value(node,'Color')
            step['properties']['Color']['value'] = color[:6]+value(src,'Color')[6:8]+color[8:]
            b.target['presets'].append(step)
            owned.append(step)

    def label(parent, src, key, title, x, y, w, h, size, wrap=False):
        node = place(clone(src,parent,key),x,y,w,h,12)
        b.set(node, Text=title, Localized=False, Prefab=None, Scale=(1,1),
              **{'Anchor by':0, 'Horizontal alignment':2, 'Vertical alignment':2,
                 'Font size':size,'Wrap text':wrap,'Adjust width':False,'Adjust height':False})
        return node

    def text(key,x,y,w,h,size=12,src=None,wrap=False):
        node = label(root,src or parts[1100],'FFME_L_'+key,'',x,y,w,h,size,wrap)
        b.set(node, **{'Upper case':False})
        return node

    def button(key, title, x, y, w, size=11):
        # BUTTON_SELECT tiene tres cortes de fondo, tres de borde y tres de
        # realce. Extender solo el corte central conserva las esquinas.
        item = place(clone(parts[1243],root,'FFME_T_'+key),x,y,w,20,8)
        # BUTTON_SELECT usa una tinta de depuración al ser transparente.
        # Al exponer su región de selección, usar el tono neutro de la ficha.
        b.set(item,Color=value(parts[1134],'Color'))
        for i in range(1244,1253):
            part = clone(parts[i],item)
            side = (i-1244)%3
            if side==1:
                b.set(part,Size=(value(parts[i],'Size')[0]+w-70,))
            if side==2:
                b.set(part,Position=(value(parts[i],'Position')[0]+w-70,))
            # El selector de la ciudad solo mantiene el realce al pulsar.
            # En una herramienta persistente, usar el mismo estado hasta soltarla.
            if key in ('RAISE','LOWER','LEVEL','SMOOTH','PAN','PROJECTS'):
                owned=b.owned[part['offset']]
                pressed=deepcopy(next(p for p in owned if p['name']=='PRESSED'))
                pressed.update(offset=next(b.ids),name='SELECTED')
                b.target['presets'].append(pressed)
                owned.append(pressed)
        node = label(item,parts[1253],'TEXT',title,w/2,10,w-4,20,size)
        b.set(node, **{'Upper case':False})
        return node

    def stepper(key, x, y, plus):
        i = 1921 if plus else 1905
        node = place(clone(parts[i],root,'FFME_T_'+key),x,y,28,28,8)
        for piece in parts[i+1:i+5]:
            clone(piece,node)
        # Reutilizar el signo ASCII del selector de trabajadores. El glifo
        # U+2212 del rótulo antiguo no está en la fuente de esta interfaz.
        symbol = parts[i+6]
        label(node,symbol,'SIGN',value(symbol,'Text'),14,13,22,22,19)

    def arrow(key, x, y, forward):
        item = place(clone(parts[1139 if forward else 1134],root,'FFME_T_'+key,True),x,y,25,42,8)
        b.set(item,Scale=(-.75 if forward else .75,.75))

    def track(key,y,fraction):
        item = place(clone(slider[98],root,'FFME_T_'+key),133,y,148,24,8)
        place(clone(slider[86],item),0,1,148,22)
        grip = place(clone(slider[88],item,'DRAG_ELEMENT',True),-6+124*fraction,6,60,20,5)
        b.set(grip,Rotation=(0,0,0),Scale=(.6,.6))

    def city(key, x,y,w,h):
        # Fondo de la ventana de selección de la ciudad. Conservar los tres
        # marcos completos (blur, color y stroke) y la entrada de ANI.
        base = place(clone(frame[2],root,'FFME_B_'+key),x,y,w,h)
        background = clone(frame[3],base,deep=True)
        b.set(background,Position=(3*w/385,70*h/605),Scale=(w/385,h/605))
        return base

    def band(parent, name, centre, width, height):
        # Liquid recorta los sprites a graphic (344 × 69). La textura con
        # sangrado es más grande y no define el rectángulo de la banda.
        ribbon=clone(parts[1089],parent,name)
        w,h=value(ribbon,'Size')[:2]
        require((w,h)==(344,69) and value(ribbon,'Anchor by')==1,'EDITOR_BAND_FRAME')
        x,y=centre
        b.set(ribbon,Position=(x-width/2,y-height/2),Scale=(width/w,height/h))
        for piece in parts[1090:1094]:
            clone(piece,ribbon)

    def header(parent, title, y):
        width=value(parent,'Size')[0]
        band(parent,'STRIP_'+title,(width/2,y),210,26)
        label(parent,parts[1027],'NAME_'+title,title,width/2,y,192,24,14)

    start = len(b.target['recipes'])
    side = city('SIDE',5,92,256,450)
    header(side,'Editor de mapas',22)
    text('TITLE',133,140,220,19,14,parts[1027])
    text('STATUS',133,158,220,16,11)
    for k,title,x in (('RAISE','Elevar',59),('LOWER','Hundir',133),('LEVEL','Nivelar',207)):
        button(k,title,x,184,68)
    button('SMOOTH','Suavizar',78,209,102)
    button('PAN','Navegar',188,209,102)
    for left,right,key,y in [('SMALLER','BIGGER','RADIUS',248),('WEAKER','STRONGER','POWER',289)]:
        text(key,133,y-20,146,16,11)
        stepper(left,40,y,False)
        stepper(right,226,y,True)
        track(key+'_TRACK',y,(5-.5)/63.5 if key=='RADIUS' else ((.5-.05)/63.95)**.5)
    label(side,parts[1027],'GENERATOR','Generador',128,221,186,17,12)
    button('CENTER','En el origen',78,336,102)
    button('GENERATOR','Fijar centro',188,336,102)
    arrow('PREV',42,369,False)
    arrow('NEXT',224,369,True)
    text('OBJECT',133,369,150,32,11,wrap=True)
    button('MOVE','Mover',78,402,102)
    button('REMOVE','Borrar',188,402,102)
    for key,title,x in (('UNDO','Deshacer',59),('SAVE','Guardar',133),('REOPEN','Reabrir',207)):
        button(key,title,x,432,68)
    button('PROJECTS','Detalles',78,459,102)
    button('REFRESH','Actualizar',188,459,102)
    button('SPEED','Velocidad de movimiento',133,486,212)
    button('TEST','Probar mapa',133,514,212,12)

    projects = city('PROJECTS',1019,92,256,300)
    # La cabecera de edificio ya recorta su ilustración de interior. Mostrar
    # ahí la ilustración del escenario seleccionado con su máscara original.
    art = next(n for n in stories if n['name']=='PICTURE_A')
    require(value(art,'Texture').endswith('Scenarios_illustration_On_The_Edge.dds'), 'EDITOR_CITY_ART')
    for i, title in enumerate(('Builders','New Home','TechHaven','Refugees','Winterhome','On_The_Edge')):
        slide = place(clone(parts[1015],projects,'MAP_'+str(i)),16,12,331,165,3)
        b.set(slide,Scale=(.675,.675))
        b.runtime_visibility(slide)
        mask = clone(parts[1017],slide)
        picture = clone(parts[1018],mask)
        b.set(picture,Texture=value(art,'Texture').replace('On_The_Edge',title))
        clone(parts[1025],slide)
    header(projects,'Mis mapas',125)
    text('PROJECT_SCENE',1147,246,220,19,11)
    text('PROJECT',1147,272,216,32,13,parts[1027],True)
    text('PROJECT_INFO',1147,300,222,18,11)
    text('PROJECT_WHEN',1147,320,220,18,11)
    text('PROJECT_INDEX',1147,342,132,18,11)
    arrow('PROJECT_PREV',1055,352,False)
    arrow('PROJECT_NEXT',1239,352,True)
    button('PROJECT_OPEN','Abrir mapa',1147,367,145,12)
    for node in b.target['recipes'][start:]:
        if node['parent_offset'] is None and not node['events']:
            transition(node,frame[2])

    import native_clock
    native_clock.compose(b,root,clock,panels,clone,place,label,text,transition)

    message=place(clone(parts[1088],root,'FFME_B_MESSAGE'),352,504,576,40)
    band(message,'STRIP_MESSAGE',(288,20),566,38)
    text('MESSAGE',640,524,534,36,12,wrap=True)


def verify(paths, panels, clock):
    """Contrastar las ramas del HUD *después* de guardar y leer la receta."""
    frame, controls = selection()

    def artwork(path, source):
        node=paths[path]
        keys=('Texture','Position','Size','Scale','Rotation','Color',
              'Tile count X','Tile count Y','Tile index X','Tile index Y')
        require(all(value(node,k)==value(source,k) for k in keys), 'EDITOR_CITY_ART '+path)

    # Cada rama conserva los 26 segmentos originales, incluidos los dos
    # marcos completos y el trazo sin la celda central.
    for family in ('SIDE','PROJECTS'):
        for original in frame['recipes'][4:32]:
            if original['class_name']=='UIPictureRecipe':
                artwork('FFME_B_'+family+'/'+original['path'].split('ANI/')[-1],original)
    # Comprobar el resultado binario, incluidos los pivotes de la banda
    # y el rótulo. El aviso es texto dinámico en la raíz de la pantalla.
    for family,key in (('SIDE','Editor de mapas'),('PROJECTS','Mis mapas'),('MESSAGE','MESSAGE')):
        prefix='FFME_B_'+family
        box=paths[prefix]
        strip=paths[prefix+'/STRIP_'+key]
        caption=paths['FFME_L_MESSAGE' if family=='MESSAGE' else prefix+'/NAME_'+key]
        require(value(strip,'Anchor by')==1 and not value(caption,'Anchor by'), 'EDITOR_BAND_PIVOT')
        for axis in (0,1):
            extent=value(strip,'Size')[axis]*value(strip,'Scale')[axis]
            begin=value(strip,'Position')[axis]
            mid=begin+extent/2
            label=value(caption,'Position')[axis]
            if family=='MESSAGE':
                label-=value(box,'Position')[axis]
            require(begin>=0 and begin+extent<=value(box,'Size')[axis] and
                    value(caption,'Size')[axis]<=extent and abs(mid-label)<.001 and
                    (axis or abs(mid-value(box,'Size')[axis]/2)<.001),'EDITOR_BAND_ALIGN '+family)
    import native_clock
    native_clock.verify(paths,panels,clock)
    pictures=set()
    for i in range(6):
        base=f'FFME_B_PROJECTS/MAP_{i}/interior_picture_sfx_clip'
        require(value(paths[base],'Texture')==value(controls['recipes'][1016],'Texture') and
                value(paths[base],'Mask mode')==1, 'EDITOR_CITY_MASK')
        pictures.add(value(paths[base+'/INTERIOR_PICTURE'],'Texture'))
    require(len(pictures)==6, 'EDITOR_CITY_SCENES')
