"""Prueba histórica del ZIP 0.5.4. Para 0.6.0 usar package_menu.py."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(HERE))
sys.path.insert(0,str(HERE.parents[3]/'Development/Source/SDK'))
import menu_patch as mp
from native_selector import read, parse, serialize, node, branch, value

game, package = map(lambda x: Path(x).resolve(),sys.argv[1:])
path = 'ui/menu/mainmenupanel.binarytemplate'
base = read(game,'templates',path)
before = parse(base)
assert serialize(before) == base
try:
    mp.create(base[:-1])
except ValueError:
    pass
else:
    raise AssertionError('aceptó otra versión')

with tempfile.TemporaryDirectory() as tmp:
    fw = Path(tmp)/'FrostFramework'
    repo = fw/'Repository'
    repo.mkdir(parents=True)
    res = fw.parent/'Frostpunk.app/Contents/Resources'
    res.parent.mkdir(parents=True)
    res.symlink_to(game,target_is_directory=True)
    for ext in ('idx','dat'):
        (repo/('templates.'+ext)).symlink_to(res/('templates.'+ext))
    folder = fw/'Mods/FrostMultiplayer'
    with zipfile.ZipFile(package) as z:
        assert z.testzip() is None
        z.extractall(fw/'Mods')
        for item in z.infolist():
            if item.filename.endswith('.command'):
                (fw/'Mods'/item.filename).chmod(item.external_attr>>16)
    assert (folder/'menu_patch.py').read_bytes()==(HERE/'menu_patch.py').read_bytes()

    def run(on,ok=True):
        cmd = folder/('Activar-boton.command' if on else 'Retirar-boton.command')
        result = subprocess.run([cmd],capture_output=True,text=True)
        assert (result.returncode==0)==ok,(result.returncode,result.stdout,result.stderr)

    run(True)
    index=repo/'templates_001.idx'
    data=repo/'templates_001.dat'
    original_pair=data.read_bytes(),index.read_bytes()
    target=read(repo,'templates_001',path)
    after=parse(target)
    assert serialize(after)==target and mp.digest(target)==mp.TARGET
    button=node(after,'FFMP_LOBBY_BUTTON')
    added=branch(after,button)
    assert button['path']=='FRAME/FFMP_LOBBY_BUTTON' and len(added)==8
    assert button['class_name']=='UIButtonRecipe' and value(button,'Bi-state')
    assert value(button,'Position')[:2]==[802,349]
    assert [x['name'] for x in after['presets'] if x['owner_offset']==button['offset']]==['DISABLED','ENABLED','HIGHLIGHTED','PRESSED']
    assert len(button['sounds'])==len(node(before,'LOADGAME_BUTTON')['sounds'])>0
    label,=[x for x in added if x['class_name']=='UITextRecipe']
    assert value(label,'Text')=='MULTIJUGADOR' and not value(label,'Localized')
    assert len([x for x in after['recipes'] if x['class_name']=='UIButtonRecipe'])==11
    print('PASS',len(after['recipes']),'nodes',len(after['presets']),'presets',len(target),'bytes',mp.digest(target))
    ids={x['offset'] for x in added}
    after['recipes']=[x for x in after['recipes'] if x['offset'] not in ids]
    after['presets']=[x for x in after['presets'] if x['owner_offset'] not in ids]
    assert serialize(after)==base
    run(True)
    assert original_pair==(data.read_bytes(),index.read_bytes())
    index.write_bytes(b'other')
    run(True,False)
    run(False,False)
    assert index.read_bytes()==b'other' and data.read_bytes()==original_pair[0]
    index.unlink()
    run(False)
    assert not data.exists()
    data.write_bytes(b'foreign')
    run(True,False)
    run(False,False)
    assert data.read_bytes()==b'foreign'
    data.unlink()
    index.symlink_to(repo/'templates.idx')
    run(True,False)
    run(False,False)
    assert index.is_symlink()
    index.unlink()
    run(True)
    run(False)
    run(False)
    assert not index.exists() and not data.exists()
    assert read(repo,'templates',path)==base
    print('PASS original panel identical after removing branch, repeat, conflicts, links, interrupted install and rollback')
