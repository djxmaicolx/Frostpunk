"""Recetas privadas del selector, resueltas desde los miembros de la instalación."""
import laws,ui,tree_assets,frost,json
from pathlib import Path

def generate(screens,expand,cards,icons,db,out,selectors):
    labels=laws.translations(laws.resources())['spanish']
    folder=out/'PanelArt'
    folder.mkdir(exist_ok=True)
    def widget(n):
        p={k:v['value'] for k,v in n['properties'].items()}
        text=p.get('Text') or ''
        label=(labels.get(text.lstrip('@').encode()) or [''])[0] if p.get('Localized') else text
        texture=(p.get('Texture') or '').lower().replace(chr(92),'/')
        tex=texture.split('/')[-1].removesuffix('.dds')
        box=[v if type(v) in (float,int) else 0 for k in ('Position','Size') for v in p.get(k,[0,0])[:2]]
        return dict(kind=n['class_name'][2:-6],name=n['name'] or '',text=label,art=tex,
                    tile=[p.get('Tile '+k,1) for k in ('index X','index Y','count X','count Y')],
                    box=box,hidden=bool(p.get('Hidden')))
    panel,=[v for v in ui.walk(screens['b30fcbf7']) if v['name']=='PANEL']
    routes={}
    for root in panel['children']:
        if '_SUBPANEL' not in (root['name'] or ''):continue
        route=root['name'].removesuffix('_SUBPANEL')
        controls={}
        widgets={}
        def add(key,n):
            children=list(expand(n))
            controls[key]=[p['name'] for p in children if p['name'] and p['class_name'] in ('UIButtonRecipe','UITextRecipe','UIExternRecipe','UILayoutRecipe')]
            widgets[key]=[widget(p) for p in children]
        for n in ui.walk(root):
            if (n['name'] or '').startswith('EXT_TAB_') or n['name']=='EXT_BUILDING_HEADER':
                add(n['name'][8:] if n['name'].startswith('EXT_TAB_') else 'header',n)
        if not set(controls)-{'header'}:
            for n in ui.walk(root):
                if n['class_name']!='UIExternRecipe' or n['name'] in ('EXT_BUILDING_HEADER','HEADER'):continue
                add(n['properties']['Sub recipe name']['value'],n)
        if not set(controls)-{'header'}:add(route,root)
        controller=any(n['name']=='TAB_CONTROLLER' for n in root['children'])
        tabs=list(k for k in widgets if k!='header')
        if not controller and len(tabs)>1:
            # La cabecera de agentes y los cuatro externos de Administración
            # son hermanos en el mismo panel. No generan pestañas.
            tabs=[route]
            add(route,root)
        routes[route]=dict(controller=controller,controls=controls,widgets=widgets,pages=tabs)
    corrections={}
    for k,v in cards.items():
        name=selectors[k]
        route=routes[name]
        if name!=v['panel']:
            v['panel']=name
            root,=[n for n in panel['children'] if n['name'].removesuffix('_SUBPANEL')==name]
            v['tabs']=[n['name'][8:] for n in ui.walk(root) if (n['name'] or '').startswith('EXT_TAB_')]
            v['captions']=[caption(route,t) for t in v['tabs']]
            corrections[k]=v
        if v['tabs']:assert route['pages']==v['tabs'],(name,route['pages'],v['tabs'])
    (folder/'BuildingRoutes.json').write_text(json.dumps({k:selectors[k] for k in cards},sort_keys=True))
    (folder/'RevisedCards.json').write_text(json.dumps(corrections,ensure_ascii=False))
    assert len(routes)==58,len(routes)
    world,=[n for n in ui.walk(screens['6df966a9']) if n['name']=='PANEL']
    for root in world['children']:
        if '_SUBPANEL' not in (root['name'] or ''):continue
        route=root['name'].removesuffix('_SUBPANEL')
        controls={}
        widgets={}
        add(route,root)
        routes[route]=dict(controller=False,controls=controls,widgets=widgets,pages=[route])
    assert len(routes)==67
    from Build.PanelTree import compile_tree
    for name,key in compile_tree(screens,routes,folder,labels).items():
        tree_assets.sprite(db,key,folder/(name+'.png'))
    (folder/'Icons.json').write_text(json.dumps(icons))
    print('Paneles',len(routes),'iconos',len(icons),'sin icono',set(cards)-set(icons))
    return routes

def caption(route,tab):
    return next((p['text'] for p in route['widgets'][tab] if p['name']=='TAB_TITLE_DUMMY' and p['text']),
                tab.replace('_',' ').capitalize())

def selections(routes,rows,db,out,cards,selectors,overrides):
    """La ruta condicional de una plantilla no acredita su selección en una escena."""
    import re
    labels=laws.translations(laws.resources())['spanish']
    from building_cards import SCENARIOS,short
    folder=out/'PanelArt'
    extra={}
    missing=[]
    for key,r in rows.items():
        if key in cards or r['base']:continue
        types={b for a,b,c in r['edges'] if a=='Componente'}
        if key not in selectors:continue
        def value(kind,field):
            return next((c for a,b,c in r['edges'] if a==kind and b==field),'')
        def local(key):
            return (labels.get(key.lstrip('@').encode()) or [''])[0]
        custom=int(value('Selection','Custom selection subpanel') or '-1')
        name=r['name']
        route=selectors[key]
        kind='ExpeditionSite' if 'ExpeditionSite' in types else 'ResourceSource' if 'ResourceSource' in types else 'Building'
        picture=value(kind,'Interior picture').split(' · ')[0].removeprefix('Texture ')
        def interior(picture):
            image=''
            if picture and not picture.startswith('Tile '):
                tex=frost.key(picture.lower().replace(chr(92),'/').removesuffix('.dds')+'.texture')
                if db.execute("select 1 from resource where pack='textures-s3' and id=?",(tex,)).fetchone():
                    dest=folder/(tex+'.png')
                    if not dest.exists():tree_assets.sprite(db,tex,dest,preview=True)
                    image=tex
                else:missing.append((name,picture))
            return image
        image=interior(picture)
        tabs=routes[route]['pages']
        captions=[caption(routes[route],t) for t in tabs]
        if kind=='ExpeditionSite':
            info=[local(value(kind,'Unvisited name')),local(value(kind,'Unvisited description')),local(value(kind,'Arc subtitle')),value(kind,'Exploitation time')]
        elif route=='GENERATOR':
            info=[f'Radio {float(radius):g} · {float(amount):g} carbón' for radius,amount in re.findall(r'Heat zone radius ([0-9.]+).*?Amount ([0-9.]+)',value('Heater','Heat generation levels'))]
        else:
            info=[title+' · '+value(comp,k) for comp,k,title in [('ResourceSource','Resource amount','Cantidad base'),('ResourceSource','Max binded resource extractors','Extractores'),('Workplace','Required workers','Personal mínimo')] if value(comp,k)]
        variant=dict(scenario='',changes=[],costs={},access='Selección según componentes · estado de partida pendiente',requirements=[],description=local(value(kind,'Description')),image=image,facts=info,actions=[])
        extra[key]=dict(entry=name,template=local(value(kind,'Display name')) or name,member=r['member'],models=[],components=sorted(types),sets=[],group='Selección',selector=custom,panel=route,tabs=tabs,captions=captions,locked=[],variants=[variant])
        for group in overrides:
            for change in group['entries']:
                if change['template']!=key:continue
                diff={short(c['kind']):c for c in change['components']}
                b=diff['Building']
                extra[key]['variants'].append(dict(variant,scenario=SCENARIOS[group['name']],changes=sorted(diff),
                    description=local(b['selection'] or b['description']),image=interior(b['interior']['texture'])))
        r['edges'].append(['Panel de selección',route,'UI-'+route])
    print('Entidades complementarias',len(extra),'interiores sin textura',missing)
    (folder/'Entities.json').write_text(json.dumps(extra,ensure_ascii=False))

def land(db,res,rows,record,edge):
    """El punto es un sorteo parametrizado. El escenario no fija el resultado."""
    import scenes,re
    worlds=json.loads((res/'Trees/Worlds.js').read_text().split('=',1)[1].strip().rstrip(';'))
    codec=scenes.entities.Codec(scenes.profile.schema())
    catalog=scenes.templates(db)
    tags={}
    for key,row in rows.items():
        for a,b,c in row['edges']:
            if a=='ExpeditionSite' and b=='Randomization tags':tags[key]=set(re.findall('[0-9a-f]{32}',c))
    count=0
    for region in worlds:
        layout=region['layout']
        raw=db.execute("select * from resource where pack='scenes' and id=?",(layout,)).fetchone()
        assert raw['sha']==region['layoutSha']
        model=scenes.read_scene(raw,codec,catalog)
        for v in region['variants']:
            prefix=region['id']+':'+str(v['bit'])+':'
            for p in region['points']:
                if not p['mask']&v['bit']:continue
                obj=model['items'][p['id']]
                random,=[c for c in obj['body']['Additional components'] if c['$type']=='FrostpunkWorldMapRandomizationComponentTemplate']
                row=record(prefix+p['id'],p['source'],'Tierrahelada · Sorteo',layout,region['name']+' · '+v['name'])
                edge(row,'Plantilla','Punto de aleatorización',obj['template'])
                for field in ('Required randomization tags','Allowed randomization tags'):
                    for id in random[field]:edge(row,'Condición',field,rows.get(id,{}).get('name','')+' · '+id)
                for other in p['reveals']:edge(row,'Acción','Revelar',prefix+other)
                for title,k in [('Descubierto','start'),('Ruta a la ciudad','road'),('Recursos','resources'),('Bonificación','bonus'),('Población','people')]:
                    edge(row,'Estado',title,str(p[k]))
                required=set(random['Required randomization tags'])
                if required:
                    for key,value in tags.items():
                        if required<=value:edge(row,'Coincidencia parcial de etiquetas',rows[key]['name'],key)
                count+=1
    assert count==4287
