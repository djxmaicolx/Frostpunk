"""Run the ASI in an existing test bottle without Steam or the game."""
import json,time
import os
from pathlib import Path
import subprocess
import sys
import zipfile

HERE=Path(__file__).resolve().parent
package,game,folder,wine,bottle,*sources=sys.argv[1:]
folder=Path(folder).resolve()
game=Path(game).resolve()
assert len(sources) in (2,3) and os.environ.get('CX_BOTTLE_PATH')
folder.mkdir()
with zipfile.ZipFile(package) as z:
    assert z.testzip() is None and set(z.namelist())==set(json.loads(z.read('FrostFramework/Package.json'))['files'])|{'FrostFramework/Package.json'}
    assert all(not n.endswith(('.lib','.obj','.pdb')) for n in z.namelist())
    z.extractall(folder)
home=folder/'FrostFramework'
(home/'Mods').mkdir(exist_ok=True)
sys.path.insert(0,str(home/'Runtime'))
import city_windows as win
import platform_windows as platform

# Use the original reader to establish the reference.
base,occupied=win.originals(game)
exe=folder/'Frostpunk.exe'
subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-Os','-s','-Wall','-Werror',
                '-DDIRECTINPUT_VERSION=0x0800','bench.c','-ldinput8','-ldxguid','-o',str(exe)],
               cwd=HERE,check=True)
# Only the temporary copy knows the test executable fingerprint.
reader=home/'Runtime/city_windows.py'
reader.write_text(reader.read_text().replace(win.EXE,win.sha(exe.read_bytes())))
runtime=home/'Runtime/runtime.py'
original_runtime=runtime.read_bytes()
runtime.write_bytes(original_runtime+b'\n'+(HERE/'check_imports.py').read_bytes())
(folder/'steam_appid.txt').write_bytes((game/'steam_appid.txt').read_bytes())
for family in win.INDEX:
    idx=(game/(family+'.idx')).read_bytes()
    (folder/(family+'.idx')).write_bytes(idx)
    dat=family+'.dat'
    with (game/dat).open('rb') as f,(folder/dat).open('xb') as out:
        out.truncate(os.fstat(f.fileno()).st_size)
        for key,size,n,at,flag in win.gp.ENTRY.iter_unpack(idx[11:]):
            if key in base or key in platform.MENU:
                f.seek(at)
                out.seek(at)
                out.write(f.read(size))

def launch(source,plugin=False,behavior=False):
    name=home/'Mods/ciudad.ZIP'
    if source:name.write_bytes(Path(source).read_bytes())
    elif name.exists():name.unlink()
    if behavior:
        with zipfile.ZipFile(sources[2]) as z:
            assert set(z.namelist())=={'red_electrica/mod.json','red_electrica/Behaviors/main.json'}
            z.extractall(home/'Mods')
    if plugin:
        mod=home/'Mods/Probe'
        mod.mkdir()
        dll=mod/'mod.dll'
        subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-Os','-s','-Wall','-Werror',
                        '-shared','bench_mod.c','-o',str(dll)],cwd=HERE,check=True)
        spec=dict(id='Probe',version='1.0.0',type='native',game_uuid=win.sha(exe.read_bytes()),
                  api=1,sha256=win.sha(dll.read_bytes()),cityHUD=dict(prefix='FP',version=2,
                  icon=['resources',0,0],rows=[['resources',1,1]]),
                  mainMenu=dict(prefix='BENCH',title='Banco',schema=1,pages=dict(
                    TEST=dict(title='Banco',choices=[['A','Uno','1'],['B','Dos','2']]))))
        doc=json.dumps(spec).encode()
        (mod/'mod.json').write_bytes(doc)
        (home/'Mods/Enabled.json').write_text(json.dumps(dict(Probe=dict(enabled=True,sha256=win.sha(doc)))))
    original=win.EXE
    win.EXE=win.sha(exe.read_bytes())
    try:files,info,_=platform.prepare(folder,home)
    finally:win.EXE=original
    log=home/'FrostFramework.log'
    previous=log.stat().st_size if log.exists() else 0
    flag=folder/'verified.flag'
    run=subprocess.Popen([wine,'--bottle',bottle,'--dll','dinput8=n,b',str(exe)],
                       stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,cwd=folder)
    def wait_for(term):
        for i in range(1100):
            lines=log.read_bytes()[previous:].decode() if log.exists() else ''
            if 'ERROR' in lines:raise AssertionError(lines)
            if term in lines:return lines
            time.sleep(.05)
        raise TimeoutError(term+' '+lines)
    try:
        wait_for('AUTO OK')
        assert all((folder/n).samefile(home/'Active'/n) and (folder/n).read_bytes()==v for n,v in files.items())
        if plugin:wait_for('BENCH DLL OK')
        if behavior:
            wait_for('BEHAVIOR PANEL READY')
            assert win.sha((home/'Active/Behaviors.json').read_bytes())==info['behaviors']
            assert (home/'Active/Mod-0.dll').read_bytes()==(home/'Runtime/Behaviors.dll').read_bytes()
    finally:
        flag.touch()
    stdout,stderr=run.communicate(timeout=50)
    flag.unlink()
    assert run.returncode==0,(stdout,stderr)
    lines=wait_for('EXIT DEFERRED' if plugin or behavior else 'EXIT OK')
    print(stdout.strip(),lines,flush=True)
    assert 'DirectInput 0x00000000' in stdout
    assert 'PID '+stdout.strip().split()[-1] in lines
    assert lines.count('AUTO OK')==lines.count('EXIT OK')+lines.count('EXIT DEFERRED')==1
    assert (home/'Active').exists()==(plugin or behavior)
    win.clean_slots(folder)

launch(None)
assert 'IMPORT OK' in (home/'FrostFramework.log').read_text()
runtime.write_bytes(original_runtime)
for source in [*sources[:2],None]:launch(source)
if len(sources)==3:
    launch(None,behavior=True)
    (home/'Mods/red_electrica').rename(home/'Mods/red_electrica.disabled')
launch(None,True)

(home/'Mods/Probe').rename(home/'Mods/Probe.disabled')
(home/'Mods/Enabled.json').unlink()
launch(None)

# A Python failure must return control to the host. Exit 3 means no new session.
# Exercise removal without activating a new session.
def without_session(term):
    log=home/'FrostFramework.log'
    previous=log.stat().st_size
    result=subprocess.run([wine,'--bottle',bottle,'--dll','dinput8=n,b',str(exe)],
                          capture_output=True,cwd=folder,timeout=50)
    lines=log.read_bytes()[previous:].decode()
    assert result.returncode==3 and term in lines,(result.returncode,lines)
    assert 'AUTO OK' not in lines and not (home/'Active').exists()
    win.clean_slots(folder)
    print(term,'OK',flush=True)

bad=home/'Mods/bad.zip'
bad.write_bytes(b'broken')
without_session('AUTO ERROR runtime.auto')
bad.unlink()
(home/'Retirar.txt').touch()
without_session('REMOVE OK')
