"""Test a temporary installation without launching the game."""
from pathlib import Path
import hashlib,io,os,sys,tempfile,zipfile
from unittest.mock import patch

home,game,*sources=map(lambda s:Path(s).resolve(),sys.argv[1:])
sys.path.insert(0,str(home/'Runtime'))
import city_windows as win
import runtime
from integration import sha


def reject(fn,*args):
    try:fn(*args)
    except (ValueError,RuntimeError,OSError,KeyError,zipfile.BadZipFile):return
    raise AssertionError('Unexpectedly accepted an incompatible input')


def damaged(raw,change):
    out=io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(raw)) as z,zipfile.ZipFile(out,'w') as w:
        for name in z.namelist():
            data=z.read(name)
            if name.endswith('.frostscene'):
                if change=='path':name='../'+name
                if change=='hash':data=data[:-1]+bytes([data[-1]^1])
            w.writestr(name,data)
        if change=='extra':w.writestr('extra.dll',b'no')
    return out.getvalue()


def reference(files):
    out=io.BytesIO()
    with zipfile.ZipFile(out,'w') as z:
        for name,data in sorted(files.items()):
            item=zipfile.ZipInfo(name,(2026,12,21,0,0,0))
            item.create_system=3
            z.writestr(item,data)
    return sha(out.getvalue())


expected={'mapa_canon_de_prueba':'78c8cb1155fad667f07e0c06659d0ccbf8e1ea5b353ad8985c19caa32094460b',
          'paso_del_acorazado':'cd2789c453a492a09f350276164d112022682a0681faffe561eb89ccafbb75e5'}
# Expected results for two alternate test fixtures, measured with the original b12 reader.

variants={
    '527a93982ce5149e6effba457e1ed062926e061de3ed3a79bca13a8670b5810e':
        '996b74e3921cc547437da4a711b8e1298688754ce894eaca262887a202c5a736',
    'f4ae7f433975d70ace6112d1d5f507b3b8e43dd5166575f6652a0318d1e66727':
        '424250fc2fb217e26db5f239255342ee9ef716454736dc7aaaf8c7967b2b7639',
}
base,occupied=win.originals(game)
assert len(sources)==2
with tempfile.TemporaryDirectory() as work:
    root=Path(work).resolve()
    fw=root/'FrostFramework'
    (fw/'Mods').mkdir(parents=True)
    reject(win.originals,root)
    assert win.prepare(game,fw)==({},None)
    for source in sources:
        raw=source.read_bytes()
        files,info=win.compile_city(raw,base,occupied)
        assert reference(files)==variants.get(sha(raw),expected.pop(info['id']))
        for change in ('path','hash','extra'):reject(win.mods.CityArchive,damaged(raw,change))
        assert source.read_bytes()==raw
        target=root/'common_001.dat'
        target.write_bytes(b'other')
        reject(runtime.publish,root,fw,files,info)
        assert target.read_bytes()==b'other'
        target.unlink()
        with patch.object(os,'link',side_effect=OSError('Test')):
            reject(runtime.publish,root,fw,files,info)
        assert not (fw/'Active').exists()
        runtime.publish(root,fw,files,info)
        assert all((root/k).read_bytes()==v for k,v in files.items())
        target.unlink()
        target.write_bytes(files[target.name])
        reject(runtime.recover,root,fw)
        assert all((root/k).is_file() for k in files)
        target.unlink()
        assert runtime.recover(root,fw) and not runtime.recover(root,fw)
        assert list(root.iterdir())==[fw]
        print(info['id'],'· 10/10 identical, rejection and recovery OK')
    assert not expected
    for i in range(2):(fw/'Mods'/(str(i)+'.zip')).write_bytes(b'')
    reject(win.prepare,game,fw)
    with patch.object(runtime,'game_pid',return_value=123):
        reject(runtime.closed)

# Mock process identity and locking. Exercise session files and cleanup on disk.

from contextlib import nullcontext
with tempfile.TemporaryDirectory() as work:
    root=Path(work).resolve()
    fw=root/'FrostFramework'
    fw.mkdir()
    with (patch.object(runtime,'GAME',root),patch.object(runtime,'HOME',fw),
          patch.object(runtime,'lock',nullcontext),patch.object(runtime,'verify_process') as parent,
          patch.object(runtime,'game_pid',return_value=None) as pid,
          patch.object(runtime,'prepare',return_value=(files,info,[])) as reader):
        runtime.auto(321)
        first=runtime._session
        parent.assert_called_once_with(321)
        pid.assert_called_with(321)
        assert all((root/name).samefile(fw/'Active'/name) for name in files)
        pid.return_value=322
        reject(runtime.auto,321)
        assert (fw/'Active').is_dir()
        pid.return_value=None
        reader.side_effect=ValueError('ZIP incorrecto')
        reject(runtime.auto,321)
        assert not (fw/'Active').exists() and list(root.iterdir())==[fw]
        reader.side_effect=None
        runtime.auto(321)
        reader.return_value=({name:v for name,v in files.items() if name.startswith('common_')},{},[])
        runtime.auto(321)
        assert not runtime.recover(root,fw,first)
        with patch.object(Path,'unlink',side_effect=PermissionError('DAT locked')):
            runtime.on_exit()
        assert (fw/'Active/Session.json').exists()
        assert 'EXIT DEFERRED' in (fw/'FrostFramework.log').read_text()
        assert runtime.auto(321)==0
        runtime.on_exit()
        assert 'EXIT OK' in (fw/'FrostFramework.log').read_text()
        runtime.auto(321)
        (fw/'Retirar.txt').touch()
        assert runtime.auto(321)==0
        assert 'REMOVE OK' in (fw/'FrostFramework.log').read_text()
        assert list(root.iterdir())==[fw] and not (fw/'Active').exists()
        assert 'Sin mods' in (fw/'FrostFramework.log').read_text()
print('AUTO · concurrent launch, invalid ZIP and removal OK')
