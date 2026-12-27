"""Preparación transaccional de los recursos del editor. No escribe dentro de Frostpunk."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import inspect
import shutil
import signal
import subprocess
import sys
import tempfile

HERE=Path(__file__).resolve().parent
sys.path[:0]=[str(HERE/'Readers'),str(HERE)]
import frost
from frost import require, digest, identity
from installation import locate, dlc_depots, optional_tool

REQUIRED=('Index.sqlite','Catalog.json','BuildingCards.json','Maps.json','Campaigns/atlas.js',
          'Trees/Base.js','ExportableAssets.json','Footprints.json','Assets.json','BuildingTypes.json',
          'BuildingLogic.json','OriginalIndex.json','NativeRoutes.json','PanelArt/Tree.json',
          'PanelArt/ButtonLayers.json','PanelArt/BuildingRoutes.json','PanelArt/RevisedCards.json',
          'PanelArt/Scenarios.json','PanelArt/Entities.json','PanelArt/Icons.json','TestCityRules.json','TrialAreas.json','TrialDocks.json',
          'TrialFinished.json','BuildingBounds.json','Invernia.zip')

def reader_id():
    scripts={str(p.relative_to(HERE)):digest(p.read_bytes()) for p in HERE.rglob('*')
             if p.suffix in ('.js','.py','.css','.html','.json','.vertices','.bc3','.tracks')
             and p.relative_to(HERE).parts[0] not in ('dist','BlocksSDK','FrameworkPins.json','FrostHostBridge.py')
             and p.parent.name not in ('Behaviors','Bank')
             and not p.name.startswith(('Behavior','Bank.'))
             and p.name not in ('behavior_contract.py','custom_city.py','city_scene.py','editor_tool.py',
                                'Systems.json','system_recipes.py','map_exchange.py','convert_mesh.py','export_map.py','frostsnow.py','prepare.py')}
    scripts['generate']=GENERATION_SHA
    scripts['Thumbnails']=digest((HERE.parent/'MacOS/Thumbnails').read_bytes())
    return identity(scripts)

def portable_cache():
    # Ready.json identifies the reader version in the shared library.
    base=HERE.parents[2]/'FrostEditor Cache'
    require(not base.is_symlink(),'«FrostEditor Cache» debe ser una carpeta junto a la aplicación.')
    return base/'Recursos'

def stamp(path):
    stat=path.stat()
    return [stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns]

def inputs(app, references):
    contents=app/'Contents'
    resources=contents/'Resources'
    require(app.is_dir(),'No se encuentra Frostpunk.app. Elige la aplicación de Steam.')
    info=plistlib.loads((contents/'Info.plist').read_bytes())
    executable=digest((contents/'MacOS/Frostpunk').read_bytes())
    require(info['CFBundleIdentifier']=='com.11bitstudios.frostpunk' and
            executable in (frost.EXECUTABLE,
            'e3c9d56e44c9452cc42f6d5a93600eeec230ec9de3dd6dd17ea514ab10a86c95'),
            'Se necesita Frostpunk 1.6.1 para Mac de Steam. El ejecutable no coincide.')
    packs={}
    for pack, expected in frost.INDICES.items():
        idx=resources/(pack+'.idx')
        for member in (idx,idx.with_suffix('.dat')):
            require(member.is_file() and member.stat().st_size>0,'Falta un recurso de Frostpunk · '+member.name)
        require(idx.stat().st_size<=1024*1024 and digest(idx.read_bytes())==expected,
                'Índice de otra versión · '+pack)
        packs[pack]=stamp(idx.with_suffix('.dat'))
    metal=resources/'MetalCompiled'
    require(metal.is_dir(),'Faltan las bibliotecas Metal de Frostpunk.')
    media={}
    if references:
        require(references.is_dir(),'La carpeta de referencias no está disponible. Restablece la detección o vuelve a conectarla.')
        from references import folders
        for base in set(folders('Capturas M')+folders('Capturas de los mapas')):
            for path in [*base.glob('*.*'),*base.glob('* - */*.*')]:
                if path.suffix.lower() in ('.jpeg','.jpg','.png','.mov') and path.is_file():
                    media[str(path)]=stamp(path)
    patch=app.parent/'FrostFramework/updates/v1.6.2'
    supplement={p.name:stamp(p) for p in patch.glob('*') if p.is_file() and p.suffix in ('.json','.bin')}
    return dict(schema=2, app=str(app.resolve()), executable=executable, packs=packs,
                metal={str(p.relative_to(metal)):stamp(p) for p in metal.rglob('*') if p.is_file()},
                supplement=supplement,
                reader=reader_id(), version='1.6.1', depots=dlc_depots(app), media=media)

def valid(folder, expected):
    try:
        ready=folder/'Ready.json'
        if folder.is_symlink() or ready.is_symlink():return False
        doc=json.loads(ready.read_bytes())
        files=doc['files']
        if doc['source']!=expected or not set(REQUIRED)<=files.keys():return False
        if doc.get('inventory')!=identity(files):return False
        checked=set()
        for name,values in files.items():
            path=Path(name)
            if path.is_absolute() or '..' in path.parts:return False
            p=folder/path
            parent=p.parent
            while parent!=folder and parent not in checked:
                if parent.is_symlink():return False
                checked.add(parent)
                parent=parent.parent
            if p.is_symlink() or not p.is_file() or stamp(p)!=values:return False
        return True
    except (OSError,ValueError,TypeError,KeyError,AttributeError):
        return False

def generate(folder):
    import campaigns, map_assets, tree_assets, motion, TrialAreas, TrialDocks, TrialFinished
    motion.generate(HERE/'Creator',folder/'Invernia.zip')
    index=folder/'Index.sqlite'
    os.environ['FROST_INDEX']=str(index)
    frost.build_index(index)
    TrialAreas.generate(folder)
    TrialDocks.generate(folder)
    print('Preparando mapas, edificios y economía…',flush=True)
    subprocess.run([sys.executable,'-I','-B',HERE/'resources.py',folder],check=True,timeout=600)
    maps=json.loads((folder/'Maps.json').read_bytes())
    require((len(maps),sum(len(m['variants']) for m in maps),sum(len(m['points']) for m in maps))==(14,61,4978),
            'Inventario de mapas incompleto')
    print('Preparando campañas y materiales…',flush=True)
    atlas=campaigns.collect()
    campaigns.editor(atlas,folder/'Campaigns')
    print('Preparando la biblioteca de modelos y miniaturas…',flush=True)
    map_assets.export(atlas,folder)
    TrialFinished.generate(folder)
    subprocess.run([HERE.parent/'MacOS/Thumbnails',folder],check=True,timeout=120)
    print('Preparando menús, leyes, eventos y Frostland…',flush=True)
    shutil.copytree(HERE/'Trees',folder/'Trees')
    tree_assets.export(folder/'Trees')
    for file in ('City3D.js','City3D.html'):
        shutil.copyfile(HERE/file,folder/'Campaigns'/file)
    require(all((folder/name).is_file() for name in ('Trees/Profile.js','Trees/Base.js','Trees/Worlds.js',
            'Campaigns/atlas.js','MenuRecipe/base.bin','Footprints.json','Assets.json','Terrain/terrain.json')),
            'Preparación incompleta')

    print('Preparando fichas, comportamiento y reglas de ciudad…',flush=True)
    os.environ['FROSTEDITOR_RESOURCES']=str(folder)
    framework=Path(os.environ['FROSTPUNK_APP']).parent/'FrostFramework'
    subprocess.run([sys.executable,'-IB',HERE/'Build/building_profile.py',framework,folder,folder],check=True,timeout=120)
    subprocess.run([sys.executable,'-IB',HERE/'Build/Originals.py',folder],check=True,timeout=600)
    def read(name):return json.loads((folder/(name+'.json')).read_bytes())
    cards=read('BuildingCards')
    routes=read('NativeRoutes')
    types=read('BuildingTypes')['types']
    require(len(routes)==67 and sum(bool(r['registration']) for r in routes.values())==62 and
            cards.keys()==types.keys()==read('BuildingLogic').keys() and
            read('PanelArt/BuildingRoutes')=={key:value['panel'] for key,value in types.items()} and
            cards.keys()==read('BuildingBounds').keys() and len(read('TrialFinished'))==13 and
            cards.keys()<=read('OriginalIndex').keys() and read('TestCityRules') and
            set(read('TrialAreas'))=={m['id'] for m in maps} and len(read('TrialDocks'))==4,
            'Fichas o perfiles incompatibles con la instalación.')

def publish(work,target):
    # RENAME_SWAP en macOS intercambia ambos directorios en una única operación.
    if not target.exists():
        work.rename(target)
        return
    require(not target.is_symlink() and target.is_dir(),'Destino de caché no reconocido.')
    import ctypes
    swap=ctypes.CDLL(None,use_errno=True).renamex_np
    swap.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint]
    if swap(os.fsencode(work),os.fsencode(target),2):
        error=ctypes.get_errno()
        raise OSError(error,'No se pudo intercambiar la caché. Se conserva la anterior. '+os.strerror(error))

# La selección de la caché puede cambiar sin afectar a los datos que produce generate.
GENERATION_SHA=identity([inspect.getsource(generate),REQUIRED])

def editor_catalog(root,expected):
    """Provide an editor-only Library on a clean installation. Preserve any expanded catalog."""
    index=root/'index.js'
    prefix=b'window.CATALOG='
    if index.is_symlink():return
    try:
        folder=root/'Editor'
        ready=json.loads((folder/'Ready.json').read_bytes())
        if ready['source']!=expected or ready['inventory']!=identity(ready['files']):return
        previous=None
        if index.exists():
            if not index.is_file() or index.stat().st_size>128*1024**2:return
            previous=index.read_bytes()
            if not previous.startswith(prefix) or not previous.endswith(b';\n'):return
            doc=json.loads(previous[len(prefix):-2])
            if doc.get('scope')!='FrostEditor/1' or doc['schema']!=2:return
            if doc.get('inventory')==ready['inventory'] and doc.get('reader')==expected['reader']:return
        assets={a['id']:a for a in json.loads((folder/'Assets.json').read_bytes()) if a['parts']}
        direct=set(json.loads((folder/'ExportableAssets.json').read_bytes()))
        files=ready['files']
        rows=[]
        for name,stamp_data in sorted(files.items()):
            path=Path(name)
            if path.is_absolute() or '..' in name or ':' in name or '\\' in name:return
            key=path.stem
            pack=path.parts[0] if len(path.parts)>1 else 'Índices'
            row=dict(id=key,pack=pack,name=name,bytes=stamp_data[0],origin='FrostEditor',
                     title=key.replace('_',' '),type='Datos del editor',group=pack,
                     tags=['Caché'],path='Recursos/Editor/'+name)
            if pack=='Thumbnails' and key in assets:
                asset=assets[key]
                row.update(title=asset['name'],type='Modelos',group=asset['group'],preview=row['path'])
                row['tags'].append('FrostMaps' if key in direct or 'mapRole' in asset else 'Sin exportación directa')
                if asset.get('source'):row['info']=asset['source']
                model='Models/'+key+'.json'
                if model in files:row['editor']='Recursos/Editor/'+model
            elif path.suffix.lower() in ('.png','.jpg','.jpeg','.webp'):
                row['type']='Imágenes'
            elif path.suffix in ('.image','.bc'):
                row['type']='Materiales'
            elif pack=='Terrain':
                row['type']='Mapas'
            elif pack in ('Trees','PanelArt','MenuRecipe','Interiors'):
                row['type']='Interfaz'
            rows.append(row)
        rows.sort(key=lambda row:(row['title'].casefold(),row['id'],row['path']))
        doc=dict(schema=2,scope='FrostEditor/1',source=identity(expected),reader=expected['reader'],
                 inventory=ready['inventory'],packs={},items=rows)
        data=prefix+json.dumps(doc,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode()+b';\n'
        with tempfile.TemporaryDirectory(dir=root,prefix='.index-') as tmp:
            stage=Path(tmp)/'index.js'
            stage.write_bytes(data)
            if previous is None:
                os.link(stage,index)
            elif not index.is_symlink() and index.read_bytes()==previous:
                os.replace(stage,index)
    except (OSError,ValueError,TypeError,KeyError,AttributeError,RecursionError):
        print('Could not index the local editor library. Check the cache and reopen FrostEditor.',flush=True)


def refresh_catalog(root,expected):
    # Reuse metadata from the same installation after rebuilding the reader.
    index=root/'index.js'
    if not index.is_file() or index.is_symlink() or index.stat().st_size>128*1024**2:
        return
    prefix=b'window.CATALOG='
    try:
        raw=index.read_bytes()
        if not raw.startswith(prefix) or not raw.endswith(b';\n'):return
        doc=json.loads(raw[len(prefix):-2])
        if doc.get('scope')=='FrostEditor/1':return
        # Reader updates can add images to Models while preserving Steam
        # files, languages, paths and artwork.
        # Require the same installation, supplement and timestamps.
        if doc['schema']!=2 or doc['source']!=identity(dict(expected,reader=doc['reader'])):return
        ready=json.loads((root/'Editor/Ready.json').read_bytes())
        if ready['source']!=expected or ready['inventory']==doc['inventory']:return
        files=ready['files']
        base='Recursos/Editor/'
        rows=[r for r in doc['items'] if r['origin']=='FrostEditor']
        paths={r['path'] for r in rows}
        current={base+key for key in files}
        if len(rows)!=len(paths) or not paths<=current:return
        added=current-paths
        if added or doc['reader']!=expected['reader']:
            if not all(re.fullmatch(r'Recursos/Editor/Models/[0-9a-f]{8}\.image',p) for p in added):return
            assets=json.loads((root/'Editor/Assets.json').read_bytes())
            models={a['id'] for a in assets if a['parts']}
            supported=set(json.loads((root/'Editor/ExportableAssets.json').read_bytes()))
            supported.update(a['id'] for a in assets if 'mapRole' in a)
            steam={r['id'] for r in doc['items'] if r['origin']=='Steam' and r['type']=='Modelos'}
            if models!=steam or not supported<=models:return
            for row in doc['items']:
                # The index also duplicates labels for shared terrain pieces.
                model_row=row['origin']=='Steam' and row['type']=='Modelos'
                model_file=row['origin']=='FrostEditor' and (row['pack']=='Thumbnails' or row['path'].endswith(('.mesh','.json')))
                if row['id'] in models and (model_row or model_file):
                    row['tags']=[
                        ('FrostMaps' if row['id'] in supported else 'Sin exportación directa')
                        if t in ('Sin exportación directa','FrostMaps') else t for t in row['tags']]
            textures={r['id']:r for r in doc['items'] if r['origin']=='Steam' and r['pack']=='textures-s3'}
            for path in sorted(added):
                key=Path(path).stem
                ref=textures[key]
                name=path[len(base):]
                item=dict(id=key,pack='Models',name=name,bytes=files[name][0],origin='FrostEditor',
                          title=ref['title'],type='Materiales',group='Imágenes del visor',path=path,
                          tags=list(dict.fromkeys(t for t in ['Caché',*ref['tags'],ref['group']] if t!='Finales')))
                if ref.get('name'):item['info']=ref['name']
                if ref.get('preview'):item['preview']=ref['preview']
                doc['items'].append(item)
            # Several files can share a mesh name and ID. Apply the same
            # tie-breaking order as a fresh catalog build.
            order={base+name:i for i,name in enumerate(files)}
            def sort_key(row):
                rank=order.get(row['path'],-1 if row['origin'] in ('Steam','Histórico') else len(order))
                return row['title'].casefold(),row['id'],rank
            doc['items'].sort(key=sort_key)
        for row in rows:
            row['bytes']=files[row['path'][len(base):]][0]
        doc.update(inventory=ready['inventory'],reader=expected['reader'],source=identity(expected))
        data=prefix+json.dumps(doc,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode()+b';\n'
        with tempfile.TemporaryDirectory(dir=root,prefix='.index-') as tmp:
            stage=Path(tmp)/'index.js'
            stage.write_bytes(data)
            os.replace(stage,index)
    except (OSError,ValueError,TypeError,KeyError,AttributeError,RecursionError):
        print('No se pudo actualizar el catálogo local. Vuelve a publicar el índice.',flush=True)

def prepare(app,root,references=None,force=False):
    os.environ['FROSTPUNK_APP']=str(app)
    if references:os.environ['FROST_REFERENCES']=str(references)
    else:os.environ.pop('FROST_REFERENCES',None)
    expected=inputs(app,references)
    try:
        root.mkdir(mode=0o700,parents=True,exist_ok=True)
    except OSError as error:
        raise ValueError(f'No se pudo crear {root}. Mueve FrostEditor a una carpeta con permiso de escritura. {error}') from error
    require(not root.is_symlink() and root.stat().st_uid==os.getuid(),'Caché no válida')
    target=root/'Editor'
    owner=root/'.frosteditor-020'
    identity_tag='FrostEditor/Recursos'
    require(not owner.is_symlink() and not target.is_symlink(),'Destino de caché no reconocido.')
    with os.fdopen(os.open(root/'.prepare.lock',os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600),'a') as lock:
        try:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:
            print('Esperando a que otra apertura termine la caché…',flush=True)
            fcntl.flock(lock,fcntl.LOCK_EX)
        print('Comprobando la caché local…',flush=True)
        if not owner.exists():
            require(not target.exists(), 'Destino de caché no reconocido.')
            with owner.open('x') as out:out.write(identity_tag)
        require(not owner.is_symlink() and owner.read_text()==identity_tag,'Destino de caché no reconocido.')
        if not force and valid(target,expected):
            if not (root/'index.js').exists():editor_catalog(root,expected)
            return target,True
        print('Preparando el índice de recursos de Frostpunk…',flush=True)
        ffmpeg=optional_tool('FROST_FFMPEG',['ffmpeg'])
        require(ffmpeg.name=='ffmpeg','Selecciona el ejecutable ffmpeg.')
        os.environ['PATH']=str(ffmpeg.parent)+':/usr/bin:/bin'
        require(shutil.disk_usage(root).free>=5*1024**3,'Se necesitan 5 GiB libres para preparar la caché.')
        with tempfile.TemporaryDirectory(dir=root,prefix='.preparing-') as tmp:
            work=Path(tmp)/'Resources'
            work.mkdir(mode=0o700)
            generate(work)
            print('Comprobando la caché generada…',flush=True)
            require(inputs(app,references)==expected,'Los archivos cambiaron durante la preparación. Vuelve a intentarlo.')
            files={str(p.relative_to(work)):stamp(p) for p in work.rglob('*') if p.is_file() and p.name!='.DS_Store'}
            (work/'Ready.json').write_text(json.dumps(dict(source=expected,files=files,inventory=identity(files))))
            require(valid(work,expected),'Caché incompleta')
            publish(work,target)
        editor_catalog(root,expected)
        refresh_catalog(root,expected)
        return target,False

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--app')
    parser.add_argument('--cache',type=Path)
    parser.add_argument('--cache-path',action='store_true')
    parser.add_argument('--references',type=Path)
    parser.add_argument('--refresh',action='store_true')
    parser.add_argument('--locate',action='store_true')
    args=parser.parse_args()
    if args.cache_path:
        print(portable_cache())
        return
    app=locate(args.app)
    if args.locate:
        print(app)
        return
    print('Comprobando Frostpunk…',flush=True)
    root=args.cache.absolute() if args.cache else portable_cache()
    folder,cached=prepare(app,root,args.references,args.refresh)
    print(json.dumps(dict(folder=str(folder),app=str(app),cached=cached,depots=dlc_depots(app))),flush=True)

def expired(signum,frame):
    # valid() trata OSError (incluido TimeoutError) como una caché regenerable.
    raise RuntimeError('La preparación ha superado 20 minutos. Comprueba el disco y si hay otra copia de FrostEditor abierta. Vuelve a intentarlo.')

if __name__=='__main__':
    os.umask(0o077)
    # Limitar también la espera de otra instancia y las herramientas sin plazo propio.
    signal.signal(signal.SIGALRM,expired)
    signal.alarm(1200)
    try:main()
    except Exception as error:
        print('No se pudo preparar FrostEditor. '+str(error),file=sys.stderr)
        sys.exit(1)
    finally:signal.alarm(0)
