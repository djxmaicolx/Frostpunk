"""Prueba de integración con el lector original, sin desplegar archivos en el juego."""
from pathlib import Path
import tempfile
import hashlib
import json
import zipfile
import subprocess
from unittest.mock import patch
import os,sys
if os.environ.get('FROSTEDITOR_CODE'):
    sys.path.insert(0,os.environ['FROSTEDITOR_CODE'])
import editor_tool as tool


def reject(action):
    try:
        action()
    except (OSError,ValueError,RuntimeError):
        return
    raise AssertionError('Se aceptó una operación inválida')


tool.verify('')
# Usar los archivos reales sin importar código de los ZIP ni escribir en Steam.
archives=Path(__file__).resolve().parents[4]/'Mods/FrostFramework'
for build,digest in tool.APPENTRY_MANIFESTS.items():
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(archives/f'FrostFramework-0.6-macOS-b{build}.zip') as z:
        root=Path(tmp).resolve()
        code=root/'Developer/AppEntry'
        prefix='FrostFramework/Developer/AppEntry/'
        raw=z.read(prefix+'Manifest.json')
        assert hashlib.sha256(raw).hexdigest()==digest
        code.mkdir(parents=True)
        manifest=code/'Manifest.json'
        manifest.write_bytes(raw)
        for name in json.loads(raw)['files']:
            dest=code/name
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(z.read(prefix+name))
        with patch.object(tool,'ROOT',root),patch.object(tool,'CODE',code):
            assert tool.verify('Developer/')
            manifest.write_bytes(raw+b' ')
            reject(lambda:tool.verify('Developer/'))
            manifest.write_bytes(raw)
            other=10 if build==11 else 11
            with zipfile.ZipFile(archives/f'FrostFramework-0.6-macOS-b{other}.zip') as previous:
                for name in ('menu_templates.py','auto_start.py','editor_resources.py','MapDocuments.zip'):
                    path=code/name
                    if not path.exists():continue
                    original=path.read_bytes()
                    mixed=previous.read(prefix+name)
                    path.write_bytes(mixed if mixed!=original else original+b' ')
                    reject(lambda:tool.verify('Developer/'))
                    path.write_bytes(original)
            assert tool.verify('Developer/')
    print('OK · AppEntry completo y rechazo de mezclas · b'+str(build))
# La ciudad de r4.51 y r4.58 es idéntica. Una pareja mezclada debe fallar.
for group in (tool.ROLE_TOOLS,tool.UPDATE_TOOLS,tool.UNIVERSAL_TOOLS,tool.STABLE_TOOLS):
    expected={**tool.TOOLS,**group}
    def installed(path):
        name=str(path.relative_to(tool.ROOT))
        if name=='Developer/AppEntry/frostbuilding.py' and name not in expected:
            return None  # El perfil simulado anterior a b2 carece de este módulo.
        return expected[name]
    with patch.object(tool,'checksum',side_effect=installed):
        tool.verify('Developer/')
        expected['Developer/AppEntry/gameplay_resources.py']='0'*64
        reject(lambda:tool.verify('Developer/'))
for profile in (tool.BEHAVIOR_TOOLS,tool.B5_TOOLS,tool.B4_TOOLS,tool.B2_TOOLS,tool.LEGACY_BEHAVIOR_TOOLS):
    if not profile:continue
    expected={**tool.TOOLS,**tool.STABLE_TOOLS,**profile}
    with patch.object(tool,'checksum',side_effect=installed):
        assert tool.verify('Developer/')==('Developer/AppEntry/frostbuilding.py' in profile)
        for key in ('frostupdates.py','gameplay_resources.py','frostbuilding.py'):
            name='Developer/AppEntry/'+key
            if name in profile:
                expected[name]='0'*64
                reject(lambda:tool.verify('Developer/'))
                expected[name]=profile[name]
        expected['Developer/AppEntry/mods.py']='0'*64
        reject(lambda:tool.verify('Developer/'))
    print('OK · Perfil 0.6 y rechazo de mezcla')
print('OK · Perfiles r4.51, r4.58, r4.60 y 0.5, rechazo de componentes alterados')
profile=json.loads((tool.CODE/'MapProfile.json').read_bytes())
exportable=json.loads((Path(tool.os.environ['FROSTEDITOR_RESOURCES'])/'ExportableAssets.json').read_bytes())
assert exportable==sorted(key for key,spec in profile['assets'].items() if spec)
assert 'a48fad87' not in exportable and '740303b2' in exportable
print('OK · Catálogo contrastado con FrostMaps ·',len(exportable))

# Solo el subproceso simulado recibe el texto. No escribir solicitudes de Bridge.
def processes(code,out=b'',err=b''):
    return subprocess.CompletedProcess([],code,out,err)


for result in (processes(1),processes(0,b'123\n456\n'),processes(2,b'',b'error')):
    with patch.object(subprocess,'run',return_value=result) as run:
        reject(lambda:tool.main('lua','print(1)'))
        assert run.call_count==1 and run.call_args.args[0]==['/usr/bin/pgrep','-x','Frostpunk']
for outcome in (processes(0),processes(2),subprocess.TimeoutExpired('frostcmd',45)):
    with patch.object(subprocess,'run',side_effect=[processes(0,b'123\n'),outcome]) as run:
        if isinstance(outcome,subprocess.CompletedProcess) and outcome.returncode==0:
            tool.main('lua','print(1)')
        else:
            reject(lambda:tool.main('lua','print(1)'))
        assert run.call_count==2 and run.call_args.args[0][-2:]==[tool.ROOT/'Bridge/frostcmd','print(1)']
print('OK · FrostBridge simulado, sin reenvíos')
tool.syntax(['error("Este script no debe ejecutarse")'])
reject(lambda:tool.syntax(['if true then']))
reject(lambda:tool.syntax(['\\x1bLJ']))
with tempfile.TemporaryDirectory() as temp:
    tmp=Path(temp).resolve()
    root=tmp/'Mock'
    stage=tmp/'Out'
    for folder in (root/'Runtime',root/'Mods',root/'Maps',stage/'Mods/wood/Maps',stage/'Mods/wood/Laws'):
        folder.mkdir(parents=True)
    data=subprocess.check_output(['node','test_package.js'])
    (tmp/'legacy.zip').write_bytes(data)
    with zipfile.ZipFile(tmp/'legacy.zip') as archive:
        for name in archive.namelist():
            if name.endswith('.json'):
                archive.extract(name,stage/'Mods')
    city=json.loads((Path(tool.os.environ['FROSTEDITOR_RESOURCES'])/'Maps.json').read_bytes())[0]
    p=city['points'][0]
    scene=city['id']
    path=stage/'Mods/wood/Maps/wood.frostmap.json'
    path.write_text(json.dumps(dict(schema='FrostMap/1',scene=scene,sha=city['sha'],
        moves={p['id']:dict(before=p['pos'],after=[1,2])})))
    # Un solo mod agrupa jugabilidad, leyes y escena. El segundo depende de él.
    tree=stage/'Mods/wood/Laws/wood.frosttree.json'
    tree.write_text(json.dumps(dict(schema='FrostTrees/1',changes=[
        dict(type='law',id='bc488c39c99517b38f4755d3645b289f',set=dict(hope=.1))])))
    manifest=stage/'Mods/wood/mod.json'
    spec=json.loads(manifest.read_bytes())
    for item in (path,tree):
        spec['content'][str(item.relative_to(manifest.parent))]=tool.checksum(item)
    reject(lambda:tool.validate(stage))
    manifest.write_text(json.dumps(spec))
    files,ident=tool.validate(stage,True)
    assert tool.validate(stage)==(files,ident)
    assert ident==scene and len(files)==6
    tool.main('zip',str(stage))
    with zipfile.ZipFile(tmp/'export.zip') as z:
        assert set(z.namelist())=={k[5:] for k in files}
    # Eliminar manualmente un mod completo no debe impedir la próxima prueba.
    journal=root/tool.JOURNAL
    plan=dict(schema='FrostEditorTest/2',previous=None,files=files)
    def protected(record):
        journal.write_text(json.dumps(record))
        before=journal.read_bytes()
        reject(lambda:tool.stage_test(root,stage,files,scene))
        assert journal.read_bytes()==before
    protected(dict(plan,previous=['previo.frostmap.json','0'*64]))
    protected(dict(plan,files={'Mods/../mod.json':'0'*64}))
    protected(dict(plan,files={'Mods/wood/mod.json':'bad'}))
    parked=root/'Maps/test.frostmap.json.FrostEditor.disabled'
    parked.touch()
    protected(plan)
    parked.unlink()
    approval=root/'Runtime/LocalCity.json'
    approval.write_text('{}')
    protected(plan)
    approval.unlink()
    partial=root/'Mods/wood'
    partial.mkdir()
    protected(plan)
    partial=partial.rename(root/'Mods/wood.disabled')
    protected(plan)
    partial.rmdir()
    tool.stage_test(root,stage,files,scene)
    assert journal.exists() and all(tool.checksum(root/f)==sha for f,sha in files.items())
    tool.restore(root)
    assert not journal.exists()
    print('OK · Registro huérfano, prueba parcial, ciudad y variantes protegidas')
    previous=root/'Maps/previo.frostmap.json'
    previous.write_bytes(path.read_bytes())
    original=tool.checksum(previous)
    tool.stage_test(root,stage,files,scene)
    assert not previous.exists() and (root/tool.JOURNAL).exists()
    assert all(tool.checksum(root/f)==sha for f,sha in files.items())
    reject(lambda:tool.stage_test(root,stage,files,scene))
    changed=root/'Mods/wood/Maps/wood.frostmap.json'
    foreign=changed.parent/'keep.txt'
    foreign.write_text('otro archivo')
    reject(lambda:tool.restore(root))
    assert foreign.exists()
    foreign.unlink()
    changed.write_bytes(b'changed')
    reject(lambda:tool.restore(root))
    assert changed.read_bytes()==b'changed' and (root/tool.JOURNAL).exists()
    changed.write_bytes(path.read_bytes())
    tool.restore(root)
    assert tool.checksum(previous)==original and not (root/tool.JOURNAL).exists()
    assert not list((root/'Mods').iterdir()) and not (root/'Maps'/tree.name).exists()
    # Compatibilidad de retirada con un diario de 0.18.1.
    legacy=root/'Maps/check.frostmap.json'
    legacy.write_bytes(path.read_bytes())
    (root/tool.JOURNAL).write_text(json.dumps(dict(schema='FrostEditorTest/1',
        files={str(legacy.relative_to(root)):tool.checksum(legacy)},previous=None)))
    tool.restore(root)
    assert not legacy.exists()
    (root/'Mods/wood').mkdir()
    reject(lambda:tool.stage_test(root,stage,files,scene))
    assert tool.checksum(previous)==original
    (stage/'Mods/wood/Gameplay/Gameplay.json').write_text('{}')
    reject(lambda:tool.validate(stage))
    print('OK · Dependencias, mapa, ZIP, restauración, conflictos y contenido modificado')
