"""Reloj de edición a partir de las cuatro plantillas de ciudad de Liquid."""

from copy import deepcopy
from integration import require
from recipe_reader import value

# EXT_RESOURCES_PANEL en MainScreen. Weather y Temperature se dibujan
# dentro de él con otra escala. Los controles dinámicos viven en la raíz.
PANEL = .85
CELL = PANEL * .8
LEFT = 255
SPEEDS = (('PAUSE',20), ('ONE',25), ('TWO',30), ('THREE',35))
HOURS = (('DAWN','04:30'), ('AM','07:00'), ('NOON','12:00'),
         ('PM','18:00'), ('NIGHT','23:00'))
DIGITS = (('TEMPERATURE_SIGN',44,610.5,28,20),
          ('TEMPERATURE_TENS',39,627.9,26.5,36),
          ('TEMPERATURE',37,650,26.5,36))


def sources(panels, clock):
    return tuple([t['screen'], *t['recipes']] for t in (panels[0],panels[3],panels[4],clock))


def compose(b, root, clock, panels, clone, place, label, text, transition):
    top, weather, thermal, time = sources(panels,clock)
    start = len(b.target['recipes'])
    dial = place(clone(top[1],root,'FFME_B_CLOCK'),LEFT,0,770,86)
    require(top[300]['name']=='icon_temp' and top[25]['name']=='Background_DAY'
            and weather[54]['name']=='DAY_NUMBER_TEXT' and thermal[44]['name']=='OUTSIDE_SIGN',
            'EDITOR_CLOCK_SOURCE')

    # Sin CityUI no se ejecutan los pases de desenfoque y congelación.
    # Sus máscaras blancas no son fondos. En ambos estados se mantienen las
    # capas oscuras de ResourcesPanel y se conmuta el cristal con sus presets.
    layers = (14,25,30,31,33,34,35,*range(44,52),*range(62,102),
              *range(105,109),*range(222,229),237,238,239)
    for phase in ('DAY','NIGHT'):
        panel = clone(top[6],dial,'Background_'+phase)
        b.set(panel, Position=(640-LEFT-439*PANEL,97.6), Scale=(PANEL,PANEL))
        if phase=='NIGHT':
            b.runtime_visibility(panel)
        parents = {top[6]['offset']:panel}
        for i in layers:
            src = top[i]
            item = clone(src,parents[src['parent_offset']])
            parents[src['offset']] = item
            if i==31:
                b.set(item,Color=value(top[101],'Color'))
            if i>=44:
                for preset in b.owned[item['offset']][1:]:
                    if preset['name']==phase:
                        for k in preset['active_properties']:
                            item['properties'][k]['value']=deepcopy(value(preset,k))
        # Del botón de la vista térmica solo se necesita su parte gráfica.
        icon = clone(top[293],panel)
        b.set(icon, Position=(439,-41,0,12))
        for i in (295,296,297):
            clone(top[i],icon)
        scaler = clone(top[298],icon)
        for i in (299,300):
            clone(top[i],scaler)

    # Conservamos signo, decenas, unidades, punto y unidad originales. Las
    # cifras móviles se vinculan por separado igual que en TemperaturePanel.
    for key,i,x,y,w in DIGITS:
        src = thermal[i]
        node = text(key,x,y,w,value(src,'Size')[1],value(src,'Font size'),src)
        if key=='TEMPERATURE_SIGN':
            src = next(p for p in panels[4]['presets'] if p['owner_offset']==src['offset']
                       and p['name']=='TEMPERATURE_PLUS_SYMBOL')
        sx,sy = value(src,'Scale')[:2]
        b.set(node,Scale=(sx*CELL,sy*CELL))
    # El signo de grado es un punto de Playfair que el juego posiciona
    # por la línea base. Dejar intactos sus márgenes y los de la C.
    _,_,x,y,_ = DIGITS[-1]
    digit = thermal[37]
    cx,cy = (value(digit,'Position')[k]+value(digit,'Size')[k]*value(digit,'Scale')[k]/2
             for k in (0,1))
    unit = clone(thermal[10],dial)
    b.set(unit,Position=(x-LEFT-cx*CELL,y-cy*CELL,0,12),Scale=(CELL,CELL))
    for i in (41,42):
        b.set(clone(thermal[i],unit),Prefab=None)

    for j,(key,i) in enumerate(SPEEDS):
        button = place(clone(time[i],root,'FFME_T_'+key,deep=True),
                       382+j*23.4,34.4,17.5,17.5,8)
        b.set(button,Scale=(PANEL,PANEL))
    for key,i,x,w in (('PHASE',9,495.5,81),('CLOCK',10,543.5,31)):
        node = text(key,x,34.5,w,20,value(time[i],'Font size'),time[i])
        b.set(node,Scale=(PANEL,PANEL),**{'Upper case':value(time[i],'Upper case')})

    # WeatherPanelControl. DAY_NUMBER_TEXT ocupa la primera posición. El
    # resto conserva el paso de 60 unidades y los cuartos de DAY_CELL. Solo
    # usamos sus marcas cortas, sin las flechas de aviso que exigen recorte.
    length = value(weather[31],'Size')[0]*CELL
    strip = clone(weather[5],dial)
    b.set(strip,Position=(748-LEFT,27.7,0,7),Size=(255,20),Scale=(CELL,CELL))
    clone(weather[3],strip)
    changed = next(p for p in panels[3]['presets'] if p['owner_offset']==weather[54]['offset']
                   and p['name']=='WORKTIME_CHANGED')
    for j,(key,hour) in enumerate(HOURS):
        x = 728 if not j else 777+(j-1)*length
        button = place(clone(time[25],root,'FFME_T_'+key),x,34.7,40,16,8)
        src = weather[32 if j else 54]
        hour_text = label(button,src,'TEXT',hour,20,8,56,20,value(src,'Font size'))
        b.set(hour_text,Scale=(CELL,CELL))
        owned = b.owned[hour_text['offset']]
        normal = next(p for p in owned if p['name']=='ENABLED')
        normal['active_properties'] = ['Color']
        for state in ('HIGHLIGHTED','SELECTED'):
            accent = deepcopy(normal)
            accent.update(name=state,offset=next(b.ids))
            accent['properties']['Color']['value'] = value(changed,'Color')
            b.target['presets'].append(accent)
            owned.append(accent)
        cell = clone(weather[31],strip,key)
        b.set(cell,Position=((777+(j-1)*length-748)/CELL,0))
        # La primera columna empieza a mitad de celda. La última termina
        # en la línea de cierre. No dejar marcas que invadan el centro.
        lines = (43,48) if not j else (33,38,43) if j==4 else (33,38,43,48)
        for line in lines:
            parent = clone(weather[line],cell)
            for tick in ((34,37) if line==33 else (line+3,line+4)):
                item = clone(weather[tick],parent)
                if line==33:
                    b.set(item,Size=(1.5,5),Position=(.75,0) if tick==34 else (1.5,17.5))

    for node in b.target['recipes'][start:]:
        if node['parent_offset'] is None:
            b.set(node,**{'Anchor top':True,'Anchor left':False,
                          'Anchor bottom':False,'Anchor right':False})
            transition(node,top[2])


def verify(paths, panels, clock):
    """Verificar el reloj reconstruido del binario, antes de montarlo."""
    top, weather, thermal, time = sources(panels,clock)
    roots = ['FFME_B_CLOCK','FFME_L_CLOCK','FFME_L_PHASE']
    for key,i in SPEEDS:
        path = 'FFME_T_'+key
        roots.append(path)
        for src in time[i+1:i+5]:
            layer = paths[path+'/'+src['name']]
            require(all(value(layer,k)==value(src,k) for k in (
                'Texture','Tile index X','Tile index Y','Position','Size','Color')),
                'EDITOR_CLOCK_SPEED '+path)
    for phase in ('DAY','NIGHT'):
        branch = 'FFME_B_CLOCK/Background_'+phase+'/'
        backing = paths[branch+top[14]['name']+'/Background_DAY/(unnamed)']
        require(value(backing,'Texture')==value(top[31],'Texture') and
                value(backing,'Color')==value(top[101],'Color') and
                value(backing,'Blend mode')==value(top[31],'Blend mode'), 'EDITOR_CLOCK_DARK')
        require(value(paths[branch+'alpha_anim_container/icon_scaler/icon_temp'],'Texture')
                ==value(top[300],'Texture') and
                value(paths[branch+'center_gfx_move/center_gfx_all_alfa_controller/CENTER_gfx_all'],
                      'Texture')==value(top[239],'Texture'), 'EDITOR_CLOCK_GLASS')
        require(not any(p.startswith(branch) and ('background_blur' in p or 'background_freeze' in p)
                        for p in paths), 'EDITOR_CLOCK_MASK')
    for key,hour in HOURS:
        roots.append('FFME_T_'+key)
        node = paths['FFME_T_'+key+'/TEXT']
        require(value(node,'Text')==hour and value(node,'Font')==value(weather[32 if key!='DAWN' else 54],'Font'),
                'EDITOR_CLOCK_HOUR '+hour)
    for key,i,*_ in DIGITS:
        roots.append('FFME_L_'+key)
        node = paths['FFME_L_'+key]
        require(all(value(node,k)==value(thermal[i],k) for k in ('Font','Font size','Color')),
                'EDITOR_CLOCK_DIGIT '+key)
    for i in (41,42):
        src = thermal[i]
        node = paths['FFME_B_CLOCK/'+thermal[10]['name']+'/'+src['name']]
        require(all(value(node,k)==value(src,k) for k in ('Font','Font size','Text','Position')),
                'EDITOR_CLOCK_UNIT')
    for path,node in paths.items():
        if path.startswith('FFME_B_CLOCK/TIMELINE/'):
            require(node['class_name']=='UIElementRecipe','EDITOR_CLOCK_TIMELINE')
    for path in roots:
        node = paths[path]
        require(value(node,'Anchor top') and not value(node,'Anchor bottom')
                and set(node['events'])=={'OnShow','OnHide'},'EDITOR_CLOCK_ANCHOR '+path)
