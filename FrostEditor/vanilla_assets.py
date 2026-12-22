"""Perfiles verificables de UI y referencias del usuario para el editor local."""
from pathlib import Path
import json
import subprocess
import unicodedata
import tempfile
import ui
import atlas
import frost
import supplement
import menu_recipe
import menu_panels

src=Path(__file__).resolve().parent
assets={'nodes':'b3733ccb','ink':'a967b7b3','paper':'54cbcab8','frame':'ab8400db',
        'trim':'e69cc6ed','splash':'b129a072','tabs':'2d7bc3b3','buildings':'b97ba46d','flower':'94c4d3a8',
        'purpose':'52fdc277','adaptation':'97eb1dc9','labour':'ec3f9ef6','administration':'687c38a3',
        'glow0':'e75364ef','glow1':'4dac2b33','glow2':'5d9c61ef','glow3':'07a3b41f'}
clips={
 'menu':('Principal',[(3,'Principal'),(9,'Novedades'),(15,'Escenarios'),(27,'Nuevo hogar'),(33,'Dificultad'),
     (75,'Infinito'),(87,'Resistencia'),(129,'Constructores'),(159,'Apacible'),(189,'Gráficos'),(195,'Controles'),(208,'Expansiones'),(5,'Portada'),(193,'Audio'),(203.3,'Pase'),(205,'Fosas'),(210,'Al límite')]),
 'law':('Leyes',[(1,'Libros'),(3,'Adaptación'),(9,'Ramas'),(17,'Propósito'),(25,'Elección')]),
 'tech':('Investigación',[(1,'Calefacción'),(3.5,'Exploración'),(4.5,'Recursos'),(7,'Comida y salud')])}

def building_icons():
    import construction
    cfg,index,*_=construction.decode(construction.CURRENT,construction.resources()[construction.CURRENT])
    if cfg['settings']['tiles']!={'x':16,'y':8}:raise ValueError('Atlas de edificios')
    icons={}
    for guid,entry in index['entries'].items():
        if not entry['enabled']:continue
        building=index['templates'][guid]['components']['building']
        for req in construction.society.walk(building['show']):
            if req['kind']=='FrostpunkTechnologyRequirement':
                icons.setdefault(req['technology'],[]).append(dict(name=entry['name'],tile=[building['icon'][k] for k in ('x','y')]))
    return icons

def textures(db,panels,folder,sprite,extra):
    directory=folder/'Textures'
    directory.mkdir(exist_ok=True)
    names={n['texture'] for panel in panels.values() for n in panel['nodes'] if n['texture']}
    index={}
    for name in sorted(names):
        path=name.lower().replace(chr(92),'/').removesuffix('.dds')+'.texture'
        import frost
        key=frost.key(path)
        raw=extra.get(int(key,16))
        if raw is None and key not in frost.ARCHIVE.entries('textures-s3'):
            index[name]=None
            continue
        size=sprite(db,key,directory/(key+'.png'),preview='city_choise' not in path,raw=raw)
        index[name]=dict(id=key,size=size,sha=frost.digest(raw) if raw else frost.ARCHIVE.texture_hashes[key])
    print(sum(bool(x) for x in index.values()),'texturas localizadas de',len(index))
    return index

def menu_backdrop(db,folder,panels,index,sprite,view='MainMenu'):
    # Encuadre fijo de Principal en 1280 × 804. Las casillas se leen de MainMenuScreen.
    nodes=panels['8c39d5fb']['nodes']
    layers=[
        ('START_BG/BACKGROUND_BLUR',640,-45,2680,0),
        ('DOCTOR_02/DOCTOR_PICTURE',533,-60,600,5),
        ('FRONT_GUARD/GUARD_RED_PICTURE',735,-55,638,4),
        ('GUARD_RED_01/GUARD_RED_PICTURE',202,-53,712,7),
        ('ANN_DESMOND/Ann_Desmond_Pic',354,-80,735,0),
        ('GUARD_01/Guard_01_Picture',946,-69,755,0),
        ('GUARD_RED_02/GUARD_RED_PICTURE',-24,-98,915,6),
        ('MINER_01/DOCTOR_PICTURE',1310,-157,810,7),
        ('FRAME/VIGNETTE',640,0,1280,0)
    ]
    if view=='Scenarios':
        layers=[layers[0],('GUARD_01/Guard_01_Picture',86,-65,690,4),
                ('DOCTOR_02/DOCTOR_PICTURE',769,-90,625,4),
                ('ANN_DESMOND/Ann_Desmond_Pic',1190,-65,670,5),
                ('COLIN_CLARKE/Colin_Clarke_Pic',456,-74,720,0),layers[-1]]
    elif view=='Settings':
        layers=[layers[0],
            ('DOCTOR_02/DOCTOR_PICTURE',731,-78,570,5),
            ('WOMAN_02/WOMAN01_LIGHT',905,-32,506,3),
            ('FRONT_GUARD/GUARD_RED_PICTURE',1064,-68,632,5),
            ('GUARD_RED_01/GUARD_RED_PICTURE',505,-83,694,6),
            ('GUARD_01/Guard_01_Picture',297,-86,742,1),
            ('SAMSON_FISK/Samson_Fisk_Pic',1221,-89,692,4),
            ('KID_CLAIRE/Claire_Kid_Pic',852,-99,594,0),layers[-1]]
    elif view=='Expansions':
        layers=[layers[0],
            ('DOCTOR_02/DOCTOR_PICTURE',839,-84,570,4),
            ('GUARD_RED_01/GUARD_RED_PICTURE',619,-66,670,6),
            ('GUARD_01/Guard_01_Picture',1194,-60,692,2),
            ('FRONT_GUARD/GUARD_RED_PICTURE',270,-45,670,3),
            ('ANN_DESMOND/Ann_Desmond_Pic',790,-56,688,0),
            ('MINER_01/DOCTOR_PICTURE',95,-165,750,7),layers[-1]]
    with tempfile.TemporaryDirectory() as tmp:
        inputs={}
        filters=[]
        for i,(suffix,cx,y,w,blur) in enumerate(layers):
            node=next(n for n in nodes if n['path'].endswith('/'+suffix) and not n['hidden'])
            key=index[node['texture']]['id']
            if key not in inputs:
                inputs[key]=Path(tmp)/(key+'.png')
                sprite(db,key,inputs[key])
            x,t,cols,rows=node['tile']
            src=list(inputs).index(key)
            h=1608 if i==len(layers)-1 else 1800 if not i else 4*w
            ops=f'[{src}:v]format=rgba,crop=iw/{cols}:ih/{rows}:ow*{x}:oh*{t},scale={2*w}:{h}'
            if blur:ops+=f',gblur=sigma={2*blur}'
            if not i:
                filters.append(ops+f',crop=2560:1608:(iw-2560)/2:{-2*y}[bg0]')
            else:
                filters.append(ops+f'[img{i}]')
                filters.append(f'[bg{i-1}][img{i}]overlay={2*cx-w}:{2*y}:format=rgb[bg{i}]')
        args=[a for f in inputs.values() for a in ('-i',f)]
        subprocess.run(['ffmpeg','-loglevel','error','-y',*args,'-filter_complex',';'.join(filters),
                        '-map',f'[bg{len(layers)-1}]','-frames:v','1','-q:v','2',folder/(view+'.jpg')],check=True)


def selectors(config,sc,lang,panels,index):
    import menu_catalog
    data=menu_catalog.catalog(lambda key:lang[key.encode()][0])
    def art(texture):
        return 'cover-'+frost.key(texture.lower().replace('\\','/').removesuffix('.dds')+'.texture')
    def sliders(items,scenario=None):
        result=[]
        for item in items:
            visible=item['Visible in scenarios']
            if (visible and scenario not in visible) or scenario in item['Invisible in scenarios']:continue
            name=item['DifficultyName'][1:]
            levels=[v['Description'][1:] for v in item['Difficulty levels']]
            frost.require(len(levels)==4,'Escala de dificultad incompatible')
            for key in [name,*levels]:
                if key not in data['texts']:
                    data.setdefault('preview',{})[key]=menu_catalog.clean(lang[key.encode()][0])
            result.append(dict(name=name,levels=levels))
        return result
    stories={v['name']:v for v in sc['scenarios'] if v['enabled']}
    settings=config('ui')['DifficultySliders']
    for card in data['stories']:
        row=stories[card['code']]
        card.update(art=art(row['picture']['texture']),main=row['main'],sliders=sliders(settings,row['id']))
    del data['campaign']
    params={v['id']:v for p in sc['parameters'] for v in p['values']}
    modes=config('endlessmode')['Endless modes']
    frost.require([v['Name'] for v in modes]==[v['code'] for v in data['modes']],'Modos incompatibles')
    for mode,row in zip(data['modes'],modes):
        maps=[v for v in row['Maps'] if v['Enabled']]
        frost.require([v['Display name'][1:] for v in maps]==[v['name'] for v in mode['maps']],'Mapas incompatibles')
        for card,entry in zip(mode['maps'],maps):card['art']=art(entry['Picture']['Texture'])
        image,=[n['texture'] for n in panels['34f4f70d']['nodes'] if n['path'].endswith('/'+row['Button picture name'])]
        toggles=row['Custom parameter values']
        ids=[t['Parameter value'] for t in toggles]
        switches=[]
        for toggle in toggles:
            value=params[toggle['Parameter value']]
            required=toggle['Mutual inclusive toggle']
            switches.append(dict(name=value['display'][1:],description=value['description'][1:],
                                 enabled=toggle['Is enabled by default'],requires=None if required=='0'*32 else ids.index(required)))
        mode.update(picture=index[image]['id'],disclaimer=row['Show disclaimer'],switches=switches,
                    sliders=sliders(row['Difficulty sliders']))
    del data['switches']
    return data

def menu_release(config,patch,panels,index,lang):
    # La versión de aviso en Mac no es el nombre de la ficha visible.
    active,=[r for r in config('patchnotes')['Patchnotes'] if r['Show in splash panel']]
    path='/'+active['Splash panel element name']+'/'
    nodes=[n for n in panels['faae2b7c']['nodes'] if path in n['path']]
    title,=[n['text'] for n in nodes if n['path'].endswith('/VERSION_TEXT')]
    if not patch['templates']:
        return dict(version='v1.6.1',watermark='FROSTPUNK v1.6.1',title=title)
    watermark,=[n['text'] for n in panels['8c39d5fb']['nodes'] if n['path'].endswith('/WATERMARK/FROST162_VERSION')]
    version=watermark.split()[-1]
    frost.require(title.split()[-1]==version.removeprefix('v'),'Versiones de menú distintas')
    header,intro,fixes,details=[patch['spanish'][n['text']] for n in nodes if not n['hidden'] and n['text'] in patch['spanish']]
    picture,=[index[n['texture']]['id'] for n in nodes if n['texture'] and 'Monument-illustration' in n['texture']]
    news=dict(name=title,heading=lang[b'UI/Menu/whats_new_header'][0].strip(),description=intro,
              sections=[dict(name=fixes,text=details)])
    return dict(version=version,watermark=watermark,title=title,header=header,art=picture,
                news=news,link=active['Full patchnotes url'])

def export(db,folder,archive,sprite,langs,sc):
    patch=supplement.read(menu=True)
    panels={}
    for row in db.execute("""select * from resource where pack='templates' and
        (name like 'ui/menu/%.binarytemplate' or id in ('e0396796','e92f3284')) order by name"""):
        raw=patch['templates'].get(int(row['id'],16)) or archive.read(row)
        tree=ui.parse(raw)
        if ui.serialize(tree)!=raw:raise ValueError(row['name'])
        entries=[]
        def visit(n,parent):
            p={key:v['value'] for key,v in n['properties'].items()}
            path=parent+'/'+(n['name'] or '·')
            entries.append(dict(path=path,kind=n['class_name'],rect=p['Position'][:2]+p['Size'][:2],
                texture=p.get('Texture'),text=p.get('Text'),font=p.get('Font'),size=p.get('Font size'),
                tile=[p.get('Tile '+k) for k in ('index X','index Y','count X','count Y')] if p.get('Texture') else None,
                states=[x['name'] for x in n['presets']],hidden=p['Hidden']))
            for child in n['children']:visit(child,path)
        visit(tree['screen'],'')
        panels[row['id']]=dict(name=Path(row['name']).stem,sha=frost.digest(raw),nodes=entries)
        if row['id']=='3763b071':
            box=menu_recipe.layout(tree)
            buttons=[]
            for n in box['children']:
                if n['name']=='DOTS_UNDERLINE':continue
                key=menu_recipe.caption(n)['properties']['Text']['value']
                label=langs['spanish'].get(key.encode(),['Escenario personalizado'])[0]
                buttons.append(dict(id=n['name'],label=label,key=key))
            p=box['properties']
            x,y=map(int,p['Position']['value'][:2])
            plan=dict(schema='FrostMenu/1',x=x,y=y,scale=round(100*p['Scale']['value'][0]),gap=int(p['Vertical']['value']),
                      items=[dict(id=b['id'],text='',visible=b['id'] not in ('CONTINUE_BUTTON','CUSTOM_SCENARIO_BUTTON')) for b in buttons])
            menu_recipe.compose(raw,plan)
            (folder.parent/'MenuRecipe').mkdir(exist_ok=True)
            (folder.parent/'MenuRecipe/base.bin').write_bytes(raw)
    def cell(key):
        node,=[r for r in panels[key]['nodes'] if r['path'].endswith('/TREE_CELL_SIZE')]
        return node['rect'][2:]
    sizes=dict(law=cell('e92f3284'),tech=cell('e0396796'))
    for name,key in assets.items():sprite(db,key,folder/(name+'.png'))
    refs={}
    from references import folders
    paths=[p for root in folders('Capturas M') for p in sorted(root.glob('*.mov'))]
    for mode,(fragment,times) in clips.items():
        movie=next((x for x in paths if fragment in unicodedata.normalize('NFC',x.name)),None)
        refs[mode]=[]
        if not movie:continue
        for i,(time,title) in enumerate(times):
            file=mode+str(i)+'.jpg'
            subprocess.run(['ffmpeg','-loglevel','error','-y','-ss',str(time),'-i',str(movie),
                '-frames:v','1','-vf','scale=1920:-2','-q:v','2',str(folder/file)],check=True)
            refs[mode].append(dict(file=file,time=time,title=title))
    index=textures(db,panels,folder,sprite,patch['textures-s3'])
    for view in ('MainMenu','Settings','Expansions','Scenarios'):
        menu_backdrop(db,folder,panels,index,sprite,view)
    menu_panels.panel_assets(db,folder,sprite)
    lang=langs['spanish']
    groups,rules,hardware=menu_panels.configuration(db,archive,lang)
    labels={k.decode()[8:]:v[0].strip() for k,v in lang.items() if k.startswith(b'UI/Menu/') and
            (len(v[0])<80 or k in (b'UI/Menu/Iron_man_mode_description',b'UI/Menu/EndlessMode/Serenity_Disclaimer'))}
    for who in ('ANN','CLAIRE','COLIN'):
        labels[who]=next(n['text'] for n in panels['8c39d5fb']['nodes'] if n['path'].endswith('/'+who+'_DESCRIPTION/Name'))
    schema=json.loads((src/'Readers/ConfigLayout.json').read_bytes())
    def config(name):
        root=schema['roots'][name]
        key=frost.key('configs/frostpunk'+name+'config.bin')
        raw=patch['common'].get(int(key,16)) or archive.unpack('common',key)
        codec=atlas.Codec({**frost.layout()['classes'],**schema['classes']})
        value=codec.parse(raw,root)
        frost.require(codec.encode(root,value)==raw,'Configuración de menú incompatible · '+name)
        return value
    selection=selectors(config,sc,lang,panels,index)
    covers={card['art'][6:] for card in selection['stories']}
    covers.update(card['art'][6:] for mode in selection['modes'] for card in mode['maps'])
    for key in covers|{'f1e73ccd'}:sprite(db,key,folder/('cover-'+key+'.png'),preview=key not in covers)
    release=menu_release(config,patch,panels,index,lang)
    (folder.parent/'MenuRecipe/Version.json').write_text(json.dumps(release['version']))
    profile=dict(release=release,selection=selection,store=menu_panels.store_links(db,archive),pages=dict(pages(lang),settings=groups),rules=rules,hardware=hardware,labels=labels,textures=index,icons=building_icons(),panels=panels,sizes=sizes,buttons=buttons,plan=plan,refs=refs,assets=assets)
    (folder/'Profile.js').write_text('const UI='+json.dumps(profile,ensure_ascii=False,separators=(',',':'))+';')
    print(len(panels),'paneles',sum(len(p['nodes']) for p in panels.values()),'nodos',sizes,len(assets),'texturas',sum(map(len,refs.values())),'referencias')

def pages(lang):
    def tr(path):
        return lang[('UI/Menu/'+path).encode()][0].replace('|old|','').replace('|Point|','•').strip()
    def season(field):
        return lang[('Generated/GameConfig/Downloadable content entries/Season Pass/'+field).encode()][0]
    action=tr('DownloadableContent/GoToTheStoreButtonText')
    dlc=[dict(name=season('Display name'),description=season('Description'),features='',action=action,art='da62f79f')]
    for code in ('TheRifts','TheLastAutumn','OnTheEdge'):
        prefix='DownloadableContent/'+code+'/'+('TheRifts' if code=='TheRifts' else '')
        dlc.append(dict(name=tr(prefix+'Name'),description=tr(prefix+'Description'),features=tr(prefix+'Features'),action=action,art=['f1e73ccd','251f9d26','f55b20b6'][len(dlc)-1]))
    news=[dict(name='Frostpunk 1.6.1',heading=tr('whats_new_header'),description=tr('Patch_1_6_notes_0_description'),
               sections=[dict(name=tr('Patch_1_6_notes_'+a),text=tr('Patch_1_6_notes_'+b)) for a,b in
               [('1_changes_header','2_changes'),('3_features_header','4_features'),('5_mechanics_header','6_mechanics'),
                ('7_mechanics_endless_header','8_mechanics_endless')]])]
    return dict(dlc=dlc,news=news)
