"""Verificar el contrato integrado con el lector instalado sin preparar el juego."""
from pathlib import Path
import tempfile,json,hashlib,zipfile,os,subprocess,sys
sys.path.insert(0,os.environ['FROSTEDITOR_CODE'])
import editor_tool as tool

def reject(fn):
    try:
        fn()
    except (ValueError,RuntimeError,OSError):
        return
    raise AssertionError('Se aceptó una entrada incompatible')

def digest(raw):return hashlib.sha256(raw).hexdigest()

with tempfile.TemporaryDirectory() as tmp:
    stage=Path(tmp).resolve()/'Output'
    mods=stage/'Mods'
    folder=mods/'wood'
    maps=folder/'Maps'
    trees=folder/'Laws'
    for name in (maps,trees,folder/'Behaviors'):
        name.mkdir(parents=True)
    data=subprocess.check_output(['node','test_package.js'])
    zipfile_in=stage.parent/'legacy.zip'
    zipfile_in.write_bytes(data)
    with zipfile.ZipFile(zipfile_in) as z:
        for name in z.namelist():
            if name.endswith('.json'):z.extract(name,mods)
    scene=json.loads((Path(os.environ['FROSTEDITOR_RESOURCES'])/'Maps.json').read_bytes())[0]
    p=scene['points'][0]
    (maps/'wood.frostmap.json').write_text(json.dumps(dict(schema='FrostMap/1',scene=scene['id'],sha=scene['sha'],
        moves={p['id']:dict(before=p['pos'],after=[1,2])})))
    (trees/'wood.frosttree.json').write_text(json.dumps(dict(schema='FrostTrees/1',changes=[
        dict(type='law',id='bc488c39c99517b38f4755d3645b289f',set=dict(hope=.1))])))
    behavior=folder/tool.BEHAVIOR
    manifest=folder/'mod.json'
    spec=json.loads(manifest.read_bytes())
    spec['framework']='>=0.6'
    def publish(b):
        behavior.write_text(json.dumps(b))
        spec['content']={str(f.relative_to(folder)):digest(f.read_bytes()) for f in folder.rglob('*.json') if f!=manifest}
        manifest.write_text(json.dumps(spec))
    grid=json.loads(Path('../SDK/Behaviors/Grid.json').read_bytes())
    for bad in [dict(script='if true then'),dict(priority=0.1),dict(nodes=[dict(id='x',op='on',event='tick',next='missing')])]:
        publish({**grid,**bad})
        reject(lambda:tool.validate(stage))
    publish(grid)
    tool.main('zip',str(stage))
    with zipfile.ZipFile(stage.parent/'export.zip') as z:
        assert len(z.namelist())==7 and json.loads(z.read('wood/'+tool.BEHAVIOR))==grid
    behavior.write_text('{}')
    reject(lambda:tool.validate(stage))
    publish(grid)
    mock=Path(tmp).resolve()/'Copy'
    for d in ['Mods','Maps','Runtime']:(mock/d).mkdir(parents=True)
    files,scene=tool.validate(stage)
    tool.stage_test(mock,stage,files,scene)
    installed=mock/'Mods/wood'/tool.BEHAVIOR
    assert installed.read_bytes()==behavior.read_bytes()
    installed.write_text('{}')
    reject(lambda:tool.restore(mock))
    installed.write_bytes(behavior.read_bytes())
    tool.restore(mock)
    assert not list((mock/'Mods').iterdir())
    print('OK · Contrato mixto, nodos, fallos Lua, carga, retirada y archivos modificados en copia.')
