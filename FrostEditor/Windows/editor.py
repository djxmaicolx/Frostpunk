"""Editor local de datos. No instala mods ni escribe en el directorio del juego."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io, json, os, re, secrets, stat, struct, subprocess, sys, threading, time, zipfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
import platform_windows as platform
from platform_windows import api, gp, mods, win, require, sha

WEB=HERE.parent/'Web'
LAB=HERE/('BehaviorLab.exe' if os.name=='nt' else 'BehaviorLab')
PROJECT='Overrides/Project.json'
EDITOR='Overrides/Editor.json'
SCENE='Overrides/Scene.frostmap.json'
MAX=8*1024**2
ID=re.compile('[a-z][a-z0-9_]{0,63}')
WINDOWS_EVENTS={'4881b52f82a31084b34c42b82f701e21','89089228cbf9ed9e5d45a44b5c363a20'}
TITLES={'13c36b98':'Nuevo hogar','5c086a66':'Al límite','814a3248':'Refugiados',
        '06a7bdeb':'Las Arcas','f3b88360':'La caída de Invernia','0d8ed6c5':'El último otoño',
        'ad2e7259':'Fosas','e4fef29c':'Cañón','d6a6e392':'Riscos','28f0e4a8':'Montañas de nieve',
        '582e287e':'Arboleda helada','17f844ff':'Roca colgante','fb7bd11e':'Llanura','54321472':'Cráter'}


def encode(obj):
    return json.dumps(obj,ensure_ascii=False,sort_keys=True,allow_nan=False,separators=(',',':')).encode()


def pack(files):
    stream=io.BytesIO()
    with zipfile.ZipFile(stream,'w') as z:
        for name,body in sorted(files.items()):
            item=zipfile.ZipInfo(name,(2026,12,22,0,0,0))
            item.create_system=3
            z.writestr(item,body,zipfile.ZIP_DEFLATED)
    return stream.getvalue()


def simulate(data):
    require(set(data)=={'frames','behavior'} and type(data['frames']) is list and len(data['frames'])<=100,
            'Se admiten hasta 100 muestras.')
    raw=encode(data)
    require(len(raw)<=1048576,'Simulación demasiado grande.')
    proc=subprocess.run([LAB],input=raw,capture_output=True,timeout=8,cwd=HERE,
                        creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    require(not proc.returncode and 0<len(proc.stdout)<=MAX,'Error de BehaviorLab.')
    out=api.parse_json(proc.stdout)
    require('results' in out and not out.get('errors'),' · '.join(out.get('errors') or ['Error en Lua']))
    history=out['results']
    out['results']=history[-1:]
    out['log']=[{k:f.get(k) for k in ('events','messages','errors','spend','change','ms')} for f in history]
    return out


class Editor:
    def __init__(self,game):
        self.home=game.resolve()/'FrostFramework'
        platform.initialize(self.home.parent,self.home)
        self.profile=api.read_json(HERE/'GameplayProfile.json')
        self.digest=api.identity(self.profile)
        names=api.read_json(WEB/'names.json')
        objects={}
        for key,(_,_,fmt,base) in self.profile['fields'].items():
            guid,group,resource=key.split('.')
            if guid not in names:continue
            item=objects.setdefault(guid,dict(name=names[guid],fields=[]))
            item['fields'].append(dict(group=group,resource=resource,base=base,type='int32' if fmt=='<i' else 'float32'))
        registry=api.read_json(HERE/'BuildingTypes.json')
        types={k:dict(access=v['access'],panel=v['panel'],scenarios=v['scenarios'],
                      costs={c:self.profile['fields'][k+'.construction.'+c][3] for c in v['costs']})
               for k,v in registry['types'].items() if not v['phase'] and v['member']!='faefc19a'}
        profile=api.read_json(HERE/'MapProfile.json')
        scenes=gp.members(self.home,profile,dict.fromkeys(profile['points'],[]))['scenes']
        maps={}
        for key,points in profile['points'].items():
            data=scenes[int(key,16)]
            scene=platform.frostmaps.Scene(data,profile['cities'][key])
            markers={}
            for guid,pos in points.items():
                entity=scene.items[guid]
                require(data[pos-111:pos-95]==bytes.fromhex(guid) and
                        struct.unpack_from('<3f',data,pos)==entity.xyz(),'MAP_POINT_ID')
                x,_,z=entity.xyz()
                markers[guid]=dict(pos=[x,z],label=entity.name.decode('utf8','replace'))
            maps[key]=dict(title=TITLES[key],points=markers,sha=profile['members'][key][1])
        raw=platform.current[0][platform.PANEL]
        buttons=[it['name'] for it in platform.menu_recipe.layout(platform.ui.parse(raw))['children']
                 if it['name']!='DOTS_UNDERLINE']
        self.catalog=dict(objects=objects,game='1.6.1',profile=self.digest,types=types,maps=maps,
                          tabs=list(registry['tabs']),buttons=buttons)
        self.tree_data=None

    def trees(self):
        # Solo en memoria, desde los miembros verificados de la instalación seleccionada.
        import frosttrees as ft, tree_society as soc, tree_tables as tables, tree_scenarios as scenarios
        import tree_modifiers,tree_effects,tree_gameevents,tree_dilemmas
        if self.tree_data is not None:return self.tree_data
        profile=api.read_json(HERE/'TreeProfile.json')
        raw=gp.members(self.home,profile,dict.fromkeys(profile['members'],[]))
        def source(key):return raw['common'][int(ft.TABLE[key],16)]
        laws=soc.parse(source('law'))
        tech=tables.parse_tech(source('tech'))
        sc=scenarios.parse(source('campaign'))
        catalog=dict(law=laws['laws'],category=laws['categories'],tech=tech['entries'],tab=tech['tabs'],
                     modifier=tree_modifiers.parse(source('modifier'))['entries'],effect=tree_effects.parse(source('effect'))['effects'])
        dirs={}
        for kind,codec in [('event',tree_gameevents),('dilemma',tree_dilemmas)]:
            catalog[kind]=[]
            for directory in codec.parse(source(kind))['directories']:
                for item in directory['entries']:
                    if item['id'] in WINDOWS_EVENTS:continue
                    catalog[kind].append(item)
                    tags=' '.join(x['kind'] for x in soc.walk(item))
                    world=re.search(r'world.?map|frostland|expedition|scout|settlement|outpost|exploration|world.?site',
                                    directory['name']+' '+item['name']+' '+tags,re.I)
                    dirs[item['id']]=[directory['name'],bool(world),directory['id']]
        index={k:soc.index(sc[k]) for k in ('laws','events','technologies')}
        sets=soc.index(tech['scenarios'])
        campaigns=[]
        names=dict(DEFAULT='Nuevo hogar',TechHaven='Las Arcas',REFUGEES='Refugiados',WINTERHOME='La caída de Invernia',
                   BUILDERS='El último otoño',Reconquest='Al límite')
        for row in sc['scenarios']:
            if not row['enabled']:continue
            cfg=index['technologies'][row['technologies'][0]]
            law=index['laws'][row['laws'][0]] if row['laws'] else dict(starting=[],locked=[])
            campaigns.append(dict(id=row['id'],name=names[row['name']],starting=law['starting']+cfg['starting'],
                                  directories=[d for k in row['events'] for d in index['events'][k]['directories']],
                                  locked=law['locked'],available=sets[cfg['tech_set']]['ids']))
        labels={}
        catalog=ft.clean(catalog)
        # Solo las claves referenciadas. Hay otras entradas de idioma que no son UTF-8.
        keys={}
        def collect(value):
            if isinstance(value,dict):
                for child in value.values():collect(child)
            elif isinstance(value,list):
                for child in value:collect(child)
            elif isinstance(value,str) and value.startswith('@'):
                keys[value[1:].encode()]=value
        collect(catalog)
        for lang in (0x781880b4,0x93d6426a):
            for _,key,text in tables.parse_lang(raw['localizations'][lang]):
                if text and key in keys:labels[keys[key]]=text
        entities={k:v['name'] for k,v in self.catalog['objects'].items()}
        policies={item['id']:item['name'] for issue in laws['issues'] for item in issue['policies']}
        self.tree_data=encode(dict(catalog=catalog,dirs=dirs,campaigns=campaigns,labels=labels,
                                   entities=entities,policies=policies,art={},unlocks={}))
        return self.tree_data

    def check(self,state):
        require(set(state)=={'project','extras','scene','mode'},'Estructura de proyecto incompatible.')
        project,extra,scene=state['project'],state['extras'],state['scene']
        require(set(project)=={'schema','profile','gameVersion','mods'} and project['schema']=='FrostProject/2'
                and project['profile']==self.digest and project['gameVersion']=='1.6.1' and len(project['mods'])==1,
                'Solo se admite un mod del perfil FrostProject/2.')
        key,=project['mods']
        require(ID.fullmatch(key) and not re.fullmatch('con|prn|aux|nul|com[0-9]|lpt[0-9]',key),
                'Identificador inválido o reservado en Windows.')
        mod=project['mods'][key]
        require(set(mod)=={'changes','version','dependencies'} and mod['dependencies']==[],
                'Abre los proyectos con dependencias en el editor completo de Mac.')
        mods.version(mod['version'])
        require(state['mode'] in ('Endurance','Builders','Serenity') and scene['schema']=='FrostMap/1'
                and set(scene)=={'schema','scene','sha','moves'} and scene['sha']==self.catalog['maps'][scene['scene']]['sha'],
                'Mapa incompatible.')
        allowed={'name','author','rows','assets','instances','hidden','locked','aligned','brushes','textures',
                 'climate','types','behaviors','trees','menu','exportMenu'}
        require(set(extra)<=allowed and all(extra[k]==[] for k in ('rows','assets','instances','hidden','locked','aligned','brushes'))
                and extra['textures']=={} and extra['climate']==dict(fog=0,snow=0,smoke=0,sun=276),
                'Proyecto avanzado: usa Mac para conservar todos sus componentes.')
        require(type(extra['name']) is str and len(extra['name'])<=96 and type(extra['author']) is str
                and len(extra['author'])<=128 and type(extra.get('types',[])) is list and len(extra.get('types',[]))<=16,
                'Revisa el nombre, el autor y el número de tipos.')
        for field in ('behaviors','trees','menu'):
            if field in extra:
                require(type(extra[field]) is str and len(extra[field].encode())<=1048576 and
                        isinstance(api.parse_json(extra[field]),dict),'Documento incompatible: '+field)
        if extra.get('trees'):
            def portable(value):
                if isinstance(value,dict):return all(portable(v) for v in value.values())
                if isinstance(value,list):return all(portable(v) for v in value)
                return value not in WINDOWS_EVENTS and value!='FrostpunkStatueIsActiveExpression'
            plan=api.parse_json(extra['trees'])
            require(plan.get('schema')=='FrostTrees/1' and type(plan.get('changes')) is list and 1<=len(plan['changes'])<=4096,
                    'Revisa los cambios de árboles.')
            require(portable(plan),'El evento de la estatua solo existe en Windows.')
        for field,delta in mod['changes'].items():
            require(field.split('.')[0] in self.catalog['objects'] and set(delta)=={'before','after'} and delta['before']==self.profile['fields'][field][3]
                    and delta['before']!=delta['after'],'Valor original incompatible: '+field)
        for row in extra.get('types',[]):
            require(row['base'] in self.catalog['types'] and row['asset']=='','Se requiere una base compartida sin malla externa.')
        return key,mod,extra,scene

    def project(self,state):
        key,mod,extra,scene=self.check(state)
        files={PROJECT:encode(state['project']),EDITOR:encode(extra)}
        if scene['moves']:files[SCENE]=encode(scene)
        require(len(files[PROJECT])<=262144 and max(map(len,files.values()))<=1048576,'Proyecto demasiado grande.')
        manifest=dict(schema='FrostMod/1',id=key,name=extra['name'] or key,author=extra['author'],version=mod['version'],
                      scene=scene['scene'],mode=state['mode'],dependencies=[],order=[key],files={k:sha(v) for k,v in files.items()})
        files['Manifest.json']=encode(manifest)
        return pack({key+'.frostmod/'+k:v for k,v in files.items()})

    def open(self,raw):
        with zipfile.ZipFile(io.BytesIO(raw)) as z:
            entries=z.infolist()
            require(len(entries)<=24,'Demasiados miembros en el proyecto.')
            # Finder y el Explorador pueden incluir directorios y metadatos no funcionales.
            items=[i for i in entries if not i.is_dir() and not i.filename.startswith('__MACOSX/')
                   and not i.filename.endswith('/.DS_Store')]
            require(3<=len(items)<=4 and all(i.orig_filename==i.filename and api.canonical(i.filename) and
                    0<i.file_size<=1048576 and i.compress_type in (0,8) and not i.flag_bits&1 and
                    stat.S_IFMT(i.external_attr>>16) in (0,stat.S_IFREG) for i in items),'ZIP de proyecto incompatible.')
            prefix,=[i.filename.removesuffix('Manifest.json') for i in items if i.filename.endswith('/Manifest.json')]
            require(re.fullmatch('[^/\\\\:]+[.]frostmod/',prefix) and all(i.filename.startswith(prefix) for i in items),'Carpeta .frostmod inválida.')
            files={i.filename[len(prefix):]:z.read(i) for i in items}
            require(len(files)==len(items) and set(files)-{SCENE}=={PROJECT,EDITOR,'Manifest.json'},'Faltan archivos o hay contenido no compatible.')
        h=api.parse_json(files.pop('Manifest.json'))
        require(h['schema']=='FrostMod/1' and h['files']=={k:sha(v) for k,v in files.items()},'Archivo de proyecto modificado.')
        scene=api.parse_json(files[SCENE]) if SCENE in files else dict(schema='FrostMap/1',scene=h['scene'],
                    sha=self.catalog['maps'][h['scene']]['sha'],moves={})
        state=dict(project=api.parse_json(files[PROJECT]),extras=api.parse_json(files[EDITOR]),scene=scene,mode=h['mode'])
        key,mod,extra,_=self.check(state)
        require(set(h)=={'schema','id','order','files','name','author','scene','version','dependencies','mode'} and
                h['id']==key and h['order']==[key] and h['name']==(extra['name'] or key) and h['author']==extra['author']
                and h['scene']==scene['scene'] and h['version']==mod['version'] and h['dependencies']==[], 'Manifiesto incoherente.')
        return state

    def export(self,state):
        key,mod,x,scene=self.check(state)
        files={}
        if mod['changes']:
            changes={k:d['after'] for k,d in mod['changes'].items()}
            files[mods.GAMEPLAY]=encode(dict(schema='FrostGameplay/1',profile=self.digest,mods={key:dict(enabled=True,changes=changes)}))
        if x.get('types'):files[mods.TYPES]=encode(x['types'])
        if x.get('behaviors'):
            logic=api.parse_json(x['behaviors'])
            require('building' not in logic and 'sheet' not in logic,'Las pestañas de MacHome no son portátiles.')
            targets=set(self.catalog['objects'])|{'$city'}|{row['id'] for row in x.get('types',[])}
            require({logic['template'],*logic.get('templates',[])}<=targets,'Reasigna el destino de la lógica.')
            simulate(dict(behavior=logic,frames=[]))
            files[mods.BEHAVIOR]=encode(logic)
        if scene['moves']:files['Maps/'+key+'.frostmap.json']=encode(scene)
        if x.get('exportMenu'):files['Menu/'+key+'.frostmenu.json']=encode(api.parse_json(x['menu']))
        if x.get('trees'):files['Campaigns/'+key+'.frosttree.json']=encode(api.parse_json(x['trees']))
        require(files,'Añade al menos un cambio antes de exportar.')
        spec=dict(id=key,name=x['name'] or key,author=x['author'],type='bundle',version=mod['version'],dependencies=[],
                  gameVersion='1.6.1',framework='>=0.6',content={k:sha(v) for k,v in files.items()})
        files['mod.json']=encode(spec)
        raw=pack({key+'/'+k:v for k,v in files.items()})
        bundle=mods.read_archive(raw)
        packages=list(mods.resolve([(bundle,bundle.spec)],[]))
        compiled=gp.compile_content(self.home,packages,legacy=False)
        payload,report=platform.frostupdates.compose(({}, {}, []),compiled)
        win.pack(payload)
        require(report['packages']==[key],'Paquete incompleto.')
        return raw


class Handler(BaseHTTPRequestHandler):
    # El token solo viaja por la ruta del navegador local. No guardar historiales de solicitudes.
    def log_message(self,*args):pass

    def setup(self):
        super().setup()
        self.connection.settimeout(12)

    def reply(self,data,kind='application/json',status=200):
        self.send_response(status)
        self.send_header('Content-Type',kind)
        self.send_header('Content-Length',str(len(data)))
        self.send_header('Cache-Control','no-store')
        self.send_header('Referrer-Policy','no-referrer')
        self.send_header('X-Content-Type-Options','nosniff')
        ancestors="'self'" if self.route()=='trees.html' else "'none'"
        self.send_header('Content-Security-Policy',"default-src 'self'; style-src 'self' 'unsafe-inline'; object-src 'none'; frame-ancestors "+ancestors+"; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(data)

    def route(self):
        if self.headers.get('Host')!=self.server.host or not self.path.startswith(self.server.prefix):return None
        return self.path[len(self.server.prefix):]

    def do_GET(self):
        name=self.route()
        if name=='catalog':return self.reply(encode(self.server.editor.catalog))
        if name=='trees':
            try:
                with self.server.lock:body=self.server.editor.trees()
            except (ValueError,RuntimeError,KeyError,TypeError,OSError) as error:
                return self.reply(encode(dict(error=str(error)[:400])),status=400)
            return self.reply(body)
        if name=='':name='index.html'
        if name not in ('index.html','style.css','studio.js','project.js','editor.js','editor.css',
                        'trees.html','Trees.js','Stories.js','Trees.css','Studio.css','graph.js'):
            return self.send_error(404)
        kind={'html':'text/html','js':'text/javascript','css':'text/css'}[name.split('.')[-1]]
        self.reply((WEB/name).read_bytes(),kind+'; charset=utf-8')

    def do_POST(self):
        action=self.route()
        if action not in ('ping','close','open','folder','save','export','simulate','latest') or self.headers.get('Origin')!='http://'+self.server.host:
            return self.send_error(403)
        self.server.active=time.monotonic()
        if action in ('ping','close'):
            if action=='close':self.server.done=True
            return self.reply(b'{}')
        try:
            length=int(self.headers['Content-Length'])
            require(0<=length<=MAX,'Solicitud demasiado grande.')
            raw=self.rfile.read(length)
            require(len(raw)==length,'Lectura incompleta.')
            editor=self.server.editor
            with self.server.lock:
                if action=='open':return self.reply(encode(editor.open(raw)))
                if action=='folder':
                    files=api.parse_json(raw)
                    require(type(files) is dict and len(files)<=4 and all(isinstance(v,str) for v in files.values()),'Carpeta incompatible.')
                    return self.reply(encode(editor.open(pack({k:v.encode() for k,v in files.items()}))))
                if action=='latest':return self.reply(encode(api.parse_json(win.read(editor.home/'Behaviors/latest.json',MAX))))
                state=api.parse_json(raw)
                if action=='simulate':return self.reply(encode(simulate(state)))
                data=editor.project(state) if action=='save' else editor.export(state)
                self.reply(data,'application/zip')
        except (OSError,ValueError,RuntimeError,KeyError,IndexError,AttributeError,TypeError,OverflowError,
                zipfile.BadZipFile,struct.error,subprocess.TimeoutExpired) as error:
            self.reply(encode(dict(error=str(error)[:450] or 'Datos incompatibles.')),status=400)


def serve(editor,browser=True):
    with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
        server.editor=editor
        server.timeout=1
        server.host='127.0.0.1:'+str(server.server_port)
        server.prefix='/'+secrets.token_hex(24)+'/'
        server.lock=threading.Lock()
        server.done=False
        server.active=time.monotonic()
        url='http://'+server.host+server.prefix
        print(url,flush=True)
        if browser:os.startfile(url)
        while not server.done and time.monotonic()-server.active<600:server.handle_request()


if __name__=='__main__':
    game=Path(sys.argv[1])
    editor=Editor(game.parent if game.is_file() else game)
    if '--check' in sys.argv:
        print('FrostEditor 0.39.0 ·',len(editor.catalog['objects']),'registros,',len(editor.catalog['types']),'bases,',len(editor.catalog['maps']),'mapas')
    else:serve(editor,'--no-browser' not in sys.argv)