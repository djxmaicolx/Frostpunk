"""Verificar actualización local, conservación de datos y reversión tras un corte."""
from pathlib import Path
import json,shutil,subprocess,sys,tempfile
from unittest.mock import patch
src,original=map(lambda p:Path(p).resolve(),sys.argv[1:])
sys.path.insert(0,str(src/'FrostFramework/Runtime'))
import update_windows as up
from city_windows import INDEX
with tempfile.TemporaryDirectory() as work:
    game=Path(work).resolve()/'game'
    shutil.copytree(src,game)
    for name in ['steam_appid.txt','Frostpunk.exe']+[k+e for k in INDEX for e in ('.idx','.dat')]:
        subprocess.run(['/bin/cp','-c',original/name,game/name],check=True)
    data='FrostFramework/Mods/probe.disabled'
    (game/data).write_bytes(b'preserved')
    key='FrostFramework/LEEME.txt'
    (game/key).write_bytes(b'previous')
    meta=json.loads((game/up.MANIFEST).read_bytes())
    meta['files'][key]=up.sha(b'previous')
    (game/up.MANIFEST).write_text(json.dumps(meta))
    old=up.inventory(game)
    real=Path.rename
    def rename(path,dst):
        if path.name=='LEEME.txt' and 'next' in path.parts:raise OSError('Interrupción simulada')
        return real(path,dst)
    with patch.object(Path,'rename',rename):
        try:up.install(src,game,old,lambda:None)
        except OSError as error:assert 'simulada' in str(error)
        else:raise AssertionError
    up.verify(game,old)
    assert up.install(src,game,old,lambda:None)
    assert not up.install(src,game,up.inventory(game),lambda:None)
    assert (game/data).read_bytes()==b'preserved'
    guide=game/'FrostFramework/Mods/LEEME.txt'
    guide.write_bytes(b'local')
    try:up.install(src,game,up.inventory(game),lambda:None)
    except (ValueError,RuntimeError):pass
    else:raise AssertionError('Guía editada sustituida')
    assert guide.read_bytes()==b'local'
    guide.unlink()
    assert up.install(src,game,up.inventory(game),lambda:None)
    up.verify(game,up.inventory(game))
    print('Actualización, reversión, conservación y repetición OK')
