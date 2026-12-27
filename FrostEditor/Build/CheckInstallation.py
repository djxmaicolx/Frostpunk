"""Verify a signed bundle and an existing cache without modifying the installation."""
import fcntl
import json
import os
from pathlib import Path
import plistlib
import select
import shutil
import signal
import sqlite3
import struct
import subprocess
import sys
import tempfile
from unittest.mock import patch

code = Path(os.environ['FROSTEDITOR_CODE'])
cache = Path(os.environ['FROSTEDITOR_RESOURCES'])
sys.path.insert(0,str(code))
import prepare
import installation
sys.path.insert(0,str(Path(__file__).resolve().parent))
import audit_bundle
import zipfile

app = installation.locate(os.environ.get('FROSTPUNK_APP'))
media = os.environ.get('FROST_REFERENCES')
expected = prepare.inputs(app,Path(media) if media else None)
assert prepare.valid(cache,expected)
for field in ('app','executable','packs','metal','supplement','depots','schema'):
    assert not prepare.valid(cache,dict(expected,**{field:'incompatible'})),field
assert not prepare.valid(cache,dict(expected,version='incompatible'))
assert not prepare.valid(cache,dict(expected,reader='anterior'))
bundle=code.parents[1].resolve()
version='Recursos'
assert prepare.portable_cache()==bundle.parent/'FrostEditor Cache'/version
with tempfile.TemporaryDirectory() as temporary:
    root=Path(temporary).resolve()
    copy=root/'Otra copia.app'
    shutil.copytree(bundle,copy)
    audit_bundle.audit(copy)
    def reject(description):
        try:audit_bundle.audit(copy)
        except ValueError:return
        raise AssertionError('Se permitió una regresión del paquete · '+description)
    res=copy/'Contents/Resources'
    for name in ('PanelArt/Recipe.png','Bank/BuildingTypes.json','OriginalIndex.json','NativeRoutes.json',
                 'BuildingLogic.json','Invernia.zip','Readers/datos.py'):
        poison=res/name
        poison.parent.mkdir(exist_ok=True)
        with poison.open('xb') as f:f.write(b'{}')
        reject(name)
        poison.unlink()
    atlas=res/'Creator/ALB.bc3'
    source=atlas.read_bytes()
    atlas.write_bytes(source+b'1')
    reject('Atlas ajeno')
    atlas.write_bytes(source)
    hidden=res/'Trees/Selection.js'
    old=hidden.read_bytes()
    with zipfile.ZipFile(hidden,'w') as archive:archive.writestr('interno/original.png',b'x')
    reject('ZIP bajo otro nombre')
    hidden.write_bytes(old+b'\nlet tabla_oculta = [1,2,3]\n')
    reject('Código fuera de inventario')
    hidden.write_bytes(old)
    audit_bundle.audit(copy)
    print('OK · Control negativo de originales, perfil de autor, contenedores y código')
    def location(package):
        script=package/'Contents/Resources/prepare.py'
        return Path(subprocess.check_output([sys.executable,'-I','-B',script,'--cache-path'],cwd='/',text=True).strip())
    assert location(copy)==root/'FrostEditor Cache'/version
    moved=root/'Carpeta móvil'/'Editor.app'
    moved.parent.mkdir()
    copy.rename(moved)
    base=moved.parent/'FrostEditor Cache'
    assert location(moved)==base/version
    plist=moved/'Contents/Info.plist'
    info=plistlib.loads(plist.read_bytes())
    info['CFBundleShortVersionString']='99.1.2'
    plist.write_bytes(plistlib.dumps(info))
    assert location(moved)==base/version
    code_copy=moved/'Contents/Resources'
    for tool in ('editor_tool.py','convert_mesh.py','frostsnow.py'):
        with (code_copy/tool).open('a') as f:
            f.write('\n# Cambio ajeno a la preparación\n')
        assert location(moved)==base/version
    generator=code_copy/'map_assets.py'
    original=generator.read_bytes()
    generator.write_bytes(original+b'\n# Cambio del generador\n')
    assert location(moved)==base/version
    with patch.object(prepare,'HERE',code_copy):
        assert prepare.reader_id()!=expected['reader']
    generator.write_bytes(original)
    assert location(moved)==base/version
    assert not base.exists()
    def sample(folder):
        for name in prepare.REQUIRED:
            file=folder/name
            file.parent.mkdir(exist_ok=True)
            if name in ('Assets.json', 'ExportableAssets.json'):
                file.write_bytes(b'[]')
            else:
                file.touch()
    with patch.object(prepare,'HERE',moved/'Contents/Resources'), patch.dict(os.environ), \
         patch.object(prepare,'inputs',return_value=expected), patch.object(prepare,'generate',side_effect=sample), \
         patch.object(prepare,'optional_tool',return_value=Path('/usr/bin/ffmpeg')), \
         patch.object(shutil,'disk_usage') as disk:
        disk.return_value.free=6*1024**3
        directory=prepare.portable_cache()
        assert prepare.prepare(app,directory)==(directory/'Editor',False)
        assert prepare.prepare(app,directory)==(directory/'Editor',True)
        assert prepare.generate.call_count==1
        local_index = directory / 'index.js'
        initial = json.loads(local_index.read_bytes()[15:-2])
        assert initial['scope'] == 'FrostEditor/1'
        assert {item['name'] for item in initial['items']} == set(prepare.REQUIRED)
        local_index.unlink()
        assert prepare.prepare(app, directory) == (directory / 'Editor', True)
        assert json.loads(local_index.read_bytes()[15:-2]) == initial
        # Replacing the reader must preserve the shared library.
        original=directory/'Steam/muestra.bin'
        original.parent.mkdir()
        original.write_bytes(b'prueba')
        index=directory/'index.js'
        mock=dict(schema=2,reader=expected['reader'],source=prepare.identity(expected),inventory='anterior',
                  items=[dict(path='Recursos/Editor/'+key,origin='FrostEditor',bytes=42)
                         for key in prepare.REQUIRED])
        index.write_text('window.CATALOG='+json.dumps(mock)+';\n')
        assert prepare.prepare(app,directory,force=True)==(directory/'Editor',False)
        assert prepare.generate.call_count==2
        refreshed=json.loads(index.read_bytes()[15:-2])
        assert refreshed['inventory']==json.loads((directory/'Editor/Ready.json').read_bytes())['inventory']
        assert all(r['bytes']==(directory/'Editor'/r['path'].split('/',2)[2]).stat().st_size for r in refreshed['items'])
        assert original.read_bytes()==b'prueba' and not list(base.glob('Datos-*'))
        print('OK · Biblioteca unificada, índice actualizado y recursos de Steam intactos')
        project=base/'Proyectos/ejemplo.frostmod/Manifest.json'
        project.parent.mkdir(parents=True)
        project.write_bytes(b'prueba')
        before=(directory/'Editor/Ready.json').read_bytes()
        # Simulate lock contention and timeout without waiting twenty minutes.
        with (directory/'.prepare.lock').open('r+') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX)
            with subprocess.Popen(['/usr/bin/python3','-IBu',code/'prepare.py','--app',app,'--cache',directory],
                                  stdout=subprocess.PIPE,stderr=subprocess.PIPE,bufsize=0) as proc:
                try:
                    for stage in (b'Comprobando Frostpunk',b'Esperando'):
                        assert select.select([proc.stdout],[],[],10)[0]
                        assert proc.stdout.readline().startswith(stage)
                    proc.send_signal(signal.SIGALRM)
                    _,errors=proc.communicate(timeout=10)
                    assert proc.returncode==1 and b'20 minutos' in errors,errors
                finally:
                    if proc.poll() is None:proc.kill()
        assert (directory/'Editor/Ready.json').read_bytes()==before
        print('OK · Espera visible y vencimiento sin reemplazar la caché')
        with patch.object(prepare,'generate',side_effect=ValueError('fallo inducido')):
            try:prepare.prepare(app,directory,force=True)
            except ValueError as e:assert str(e)=='fallo inducido'
            else:raise AssertionError('No se detectó el fallo')
        assert prepare.valid(directory/'Editor',expected)
        assert before==(directory/'Editor/Ready.json').read_bytes()
        (directory/'Editor/NativeRoutes.json').unlink()
        assert not prepare.valid(directory/'Editor',expected)
        assert prepare.prepare(app,directory)==(directory/'Editor',False)
        assert prepare.generate.call_count==3 and project.read_bytes()==b'prueba'
        changed=dict(expected,depots=['otra instalación'])
        with patch.object(prepare,'inputs',return_value=changed):
            previous_index=index.read_bytes()
            assert prepare.prepare(app,directory)==(directory/'Editor',False)
            assert index.read_bytes()==previous_index
            assert prepare.valid(directory/'Editor',changed)
            assert not prepare.valid(directory/'Editor',expected)
            assert project.read_bytes()==b'prueba'
        shutil.rmtree(base)
        assert prepare.prepare(app,prepare.portable_cache())==(directory/'Editor',False)
        assert prepare.valid(directory/'Editor',expected)
print('OK · Traslado, cambio de versión, reutilización y regeneración de caché')
# The b71 migration preserves the existing index apart from 224 new images,
# resource sizes and associated compatibility labels.
with tempfile.TemporaryDirectory() as temporary:
    directory=Path(temporary)
    editor=directory/'Editor'
    editor.mkdir()
    for name in ('Ready.json','ExportableAssets.json','Assets.json'):
        shutil.copyfile(cache/name,editor/name)
    source=cache.parent/'index.js'
    if source.is_file():
        doc=json.loads(source.read_bytes()[15:-2])
        if doc.get('scope')=='FrostEditor/1':
            ready=json.loads((editor/'Ready.json').read_bytes())
            assert doc['inventory']==ready['inventory'] and doc['reader']==ready['source']['reader']
            assert {r['name'] for r in doc['items']}==set(ready['files'])
            models=[r for r in doc['items'] if r['type']=='Modelos']
            assert len(models)==sum(bool(a['parts']) for a in json.loads((editor/'Assets.json').read_bytes()))
            house,=[r for r in models if r['id']=='86688d49']
            assert house['title']=='Casa' and (cache/house['name']).is_file()
            print('Editor Library',len(doc['items']),'files and',len(models),'models')
    if source.is_file() and doc.get('scope')!='FrostEditor/1':
        assert len(doc['items'])==40408
        old=json.loads(source.read_bytes()[15:-2])
        old.update(reader='anterior',inventory='anterior',source=prepare.identity(dict(expected,reader='anterior')))
        added=next(row for row in old['items'] if row['origin']=='FrostEditor'
                   and row['pack']=='Models' and row['path'].endswith('.image'))
        old['items'].remove(added)
        for row in old['items']:
            if row['id']=='a48fad87' and 'FrostMaps' in row['tags']:
                row['tags'][row['tags'].index('FrostMaps')]='Sin exportación directa'
        index=directory/'index.js'
        index.write_text('window.CATALOG='+json.dumps(old)+';\n')
        before=index.read_bytes()
        prepare.refresh_catalog(directory,dict(expected,app='otra instalación'))
        assert index.read_bytes()==before
        prepare.refresh_catalog(directory,expected)
        assert json.loads(index.read_bytes()[15:-2])==doc
        print('OK · Actualización de lector, imágenes, etiquetas y orden de la biblioteca')
maps = json.loads((cache/'Maps.json').read_bytes())
assert (len(maps),sum(len(m['variants']) for m in maps),sum(len(m['points']) for m in maps)) == (14,61,4978)
with sqlite3.connect((cache/'Index.sqlite').as_uri()+'?mode=ro',uri=True) as db:
    indexed = {row[0] for row in db.execute('select id from template where kind=1 and id is not null')}
    missing = [row[0] for row in db.execute('select name from template where kind=1 and id is null')]
db.close()
assets = json.loads((cache/'Assets.json').read_bytes())
models = {a['id']:a for a in assets if a['parts']}
assert len(models)==sum(bool(a['parts']) for a in assets)
assert indexed==models.keys()==json.loads((cache/'Footprints.json').read_bytes()).keys()
assert models['86688d49']['name']=='Casa'
colored=relief=0
for key,entry in models.items():
    with (cache/'Thumbnails'/(key+'.png')).open('rb') as thumb:
        assert struct.unpack_from('>II',thumb.read(24),16)==(224,224),key
    if entry.get('external'):
        data = json.loads((cache/'Models'/(key+'.json')).read_bytes())
        assert data['v'] and data['f'] and data['parts'], key
        colored+=any(image for _,_,image in data['parts'])
        relief+=bool(data['relief'])
        assert data['relief'].keys()<={image for _,_,image in data['parts']}
        for normal in data['relief'].values():
            assert (cache/'Models'/(normal+'.image')).stat().st_size>0,key
        for _,_,image in data['parts']:
            if image:
                assert (cache/'Models'/(image+'.image')).stat().st_size>0, image
assert (colored,relief)==(1017,659)
atlas=json.loads((cache/'Campaigns/atlas.js').read_bytes()[12:-1])
assert len(atlas['normals'])==86 and all(x in atlas['textures'] and y in atlas['textures'] for x,y in atlas['normals'].items())
print('OK · Texturas y relieve',colored,relief,len(atlas['normals']))
print('OK ·',len(indexed),'modelos, miniaturas y huellas. Referencias sin datos:',missing)
for path in code.parent.rglob('*'):
    assert not path.is_symlink(),path
    if path.is_file():
        assert path.suffix.lower() not in {'.idx','.dat','.metallib','.jpg','.png','.mov','.bin','.sqlite','.bc','.mesh'},path
        assert all(tag not in path.read_bytes() for tag in [b'FrostLibrary',str(Path.home()).encode(),b'/Volumes/']),path
with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    home = root/'home'
    steam = home/'Library/Application Support/Steam/steamapps'
    steam.mkdir(parents=True)
    lib = root/'Steam Library'
    (steam/'libraryfolders.vdf').write_text(f'"path" "{lib}"')
    apps = lib/'steamapps'
    game = apps/'common/My Frostpunk/Frostpunk.app'
    resources = game/'Contents/Resources'
    resources.mkdir(parents=True)
    (apps/'appmanifest_323190.acf').write_text('"installdir" "My Frostpunk"\n"dlcappid" "123"')
    (resources/'scenes.idx').touch()
    with patch.object(Path,'home',return_value=home):
        assert installation.locate() == game.resolve()
        assert installation.dlc_depots(game) == ['123']
    try:
        prepare.inputs(game,None)
    except FileNotFoundError:
        pass
    else:
        raise AssertionError('Se aceptó una instalación incompleta')
    # Exercise CLI failures against a minimal installation without launching or copying the game.
    previous=(cache/'Ready.json').read_bytes()
    def blocked(source,reason):
        proc=subprocess.run(['/usr/bin/python3','-IB',code/'prepare.py','--app',source,'--cache',root/'caché de ensayo'],
                cwd='/',env={'PATH':'/usr/bin:/bin','HOME':str(home)},capture_output=True,text=True)
        assert proc.returncode==1 and reason in proc.stderr,(proc.stderr,reason)
        assert not (root/'caché de ensayo').exists() and previous==(cache/'Ready.json').read_bytes()
    blocked(root/'ausente.app','No se encuentra Frostpunk.app')
    (game/'Contents/Info.plist').symlink_to(app/'Contents/Info.plist')
    (game/'Contents/MacOS').mkdir()
    (game/'Contents/MacOS/Frostpunk').symlink_to(app/'Contents/MacOS/Frostpunk')
    blocked(game,'templates.idx')
    (resources/'templates.idx').symlink_to(app/'Contents/Resources/templates.idx')
    blocked(game,'templates.dat')
    print('OK · CLI, juego ausente, índice ausente y paquete ausente, sin publicar caché')
    files = {}
    for name in prepare.REQUIRED:
        path = root/name
        path.parent.mkdir(exist_ok=True)
        path.touch()
        files[name] = prepare.stamp(path)
    ready = root/'Ready.json'
    ready.write_text(json.dumps(dict(source=expected,files=files,inventory=prepare.identity(files))))
    assert prepare.valid(root,expected)
    path.write_text('modificado')
    assert not prepare.valid(root,expected)
    path.unlink()
    assert not prepare.valid(root,expected)
    ready.write_text('{')
    assert not prepare.valid(root,expected)
print('OK · Paquete, Steam, inventario, caché e invalidación')

# An older build is optional for comparisons.
def parsed(path):
    raw = path.read_bytes()
    if path.suffix == '.js':
        raw = raw.split(b'=',1)[1][:-1]
    result = json.loads(raw)
    if path.name == 'atlas.js':
        for city in result['maps']:
            city.pop('photoSHA',None)
            if not media:
                for key in ('photo','frame','detail'):
                    city.pop(key,None)
    return result

for argument in sys.argv[1:]:
    import filecmp
    previous = Path(argument)/'Contents/Resources'
    for name in ('Maps.json','Construction.json','Catalog.json','Technologies.json','Footprints.json',
                 'Assets.json','Trees/Base.js','Trees/Worlds.js','Campaigns/atlas.js'):
        assert parsed(cache/name) == parsed(previous/name),name
    count = 0
    for folder in ('Terrain','Thumbnails','MenuRecipe','Trees'):
        for path in (previous/folder).rglob('*'):
            if not path.is_file() or path.suffix in ('.js','.py','.html','.css'):
                continue
            if not media and path.suffix == '.jpg' and path.stem.startswith(('law','tech','menu')):
                continue
            relative = path.relative_to(previous)
            assert filecmp.cmp(path,cache/relative,shallow=False),relative
            count += 1
    print('OK · Catálogos y',count,'archivos de',argument)
