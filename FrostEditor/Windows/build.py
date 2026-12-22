"""Construye la edición Windows de datos desde la entrega x64 y el SDK local."""
import hashlib,json,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
SRC=HERE.parents[1]
sys.path.insert(0,str(SRC/'FrostFramework'))
from package import pack


def assemble(framework,catalog,folder):
    app=folder/'FrostEditor'
    runtime=app/'Runtime'
    web=app/'Web'
    runtime.mkdir(parents=True)
    web.mkdir()
    with zipfile.ZipFile(framework) as z:
        meta=json.loads(z.read('FrostFramework/Package.json'))
        assert (meta['release'],meta['build'])==('0.6',12)
        for name,digest in meta['files'].items():
            if not name.startswith('FrostFramework/Runtime/'):continue
            file=Path(name).name
            assert name=='FrostFramework/Runtime/'+file
            if file in ('runtime.py','update_windows.py','Behaviors.dll'):continue
            data=z.read(name)
            assert hashlib.sha256(data).hexdigest()==digest
            (runtime/file).write_bytes(data)
    data=json.loads(catalog.read_bytes())
    profile=json.loads((runtime/'GameplayProfile.json').read_bytes())
    assert data['profile']==hashlib.sha256(json.dumps(profile,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    names={k:v['name'] for k,v in data['objects'].items() if v.get('visible')}
    assert names and all(isinstance(v,str) and len(v)<=160 for v in names.values())
    (web/'names.json').write_text(json.dumps(names,sort_keys=True))
    for name in ('index.html','studio.js','style.css','trees.html','graph.js'):shutil.copyfile(HERE/name,web/name)
    for name in ('Trees.js','Stories.js','Trees.css','Studio.css'):
        source=(HERE.parent/'Trees'/name).read_text()
        if name=='Trees.js':
            assert source.count('window.webkit.messageHandlers.trees.postMessage(raw)')==1
            source=source.replace('window.webkit.messageHandlers.trees.postMessage(raw)','parent.frostTrees(window,raw)')
            source=source.replace(";img.src=k+'.png'",'')
        if name=='Studio.css':source=source.replace(',url(paper.png) center/cover','')
        (web/name).write_text(source)
    for name in ('editor.js','editor.css'):
        source=(HERE.parent/'Behaviors'/name).read_text()
        if name=='editor.js':
            assert source.count('window.webkit.messageHandlers')==1
            source=source.replace('window.webkit.messageHandlers','window.frostWindows.messageHandlers')
        (web/name).write_text(source.replace('⌘S','Ctrl+S').replace('Leer captura local · Mac','Leer captura local · Windows'))
    shutil.copyfile(HERE.parent/'project.js',web/'project.js')
    shutil.copyfile(HERE/'editor.py',runtime/'editor.py')
    shutil.copyfile(HERE/'LEEME.txt',app/'LEEME.txt')
    subprocess.run([sys.executable,'-IB',SRC/'sdk/Behaviors/build.py','windows',runtime/'BehaviorLab.exe'],check=True)
    subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-Os','-s','-Wall','-Werror','-municode','-Wl,--subsystem,windows',
                    HERE/'launcher.c','-lcomdlg32','-luser32','-o',app/'FrostEditor.exe'],check=True)
    (app/'Diagnosticar.cmd').write_bytes(('@echo off\r\nsetlocal\r\ncd /d "%~dp0" || exit /b 1\r\n'
        'if "%~1"=="" (echo Arrastra Frostpunk.exe sobre este archivo. & pause & exit /b 1)\r\n'
        '"Runtime\\python.exe" -IB -X utf8 "Runtime\\editor.py" "%~f1" --check\r\npause\r\n').encode())
    files={p.relative_to(app).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(app.rglob('*')) if p.is_file()}
    (app/'Package.json').write_text(json.dumps(dict(version='0.39.0',edition='Windows x64 · datos · experimental',files=files),indent=2))
    return app


if __name__=='__main__':
    framework,catalog,output=[Path(p).resolve() for p in sys.argv[1:]]
    with tempfile.TemporaryDirectory() as work:
        app=assemble(framework,catalog,Path(work))
        pack(app,output)
    print(output,hashlib.sha256(output.read_bytes()).hexdigest())