"""Build the Windows data editor from the x64 package and the local SDK."""
import hashlib,json,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
SRC=HERE.parents[1]
sys.path.insert(0,str(SRC/'FrostFramework'))
from package import pack


# Keep the published Windows editor aligned with its b12 host and BehaviorLab.
WINDOWS_LIMITS = {
    "editor.js": (
        ("if(!Array.isArray(nodes))throw Error('Se esperaba una lista de nodos.');",
         "if(!Array.isArray(nodes)||nodes.length>256)throw Error('Máximo de 256 nodos.');"),
    ),
    "project.js": (
        ("if(typeof n!=='number'||!(n>0&&n<=(field.type==='int32'?2147483647:3.4028234663852886e38)))fail('Valor positivo fuera de rango para el campo.');",
         "if(typeof n!=='number'||!(n>0&&n<=16777215))fail('El valor debe ser positivo y como máximo 16.777.215.');"),
        ("if(seen.has(id))fail('Dependencias repetidas.');",
         "if(seen.has(id)||seen.size>=32)fail('Dependencias repetidas o más de 32.');"),
        ("if(!mods.size)fail('El proyecto necesita al menos un mod.');",
         "if(!mods.size||mods.size>64)fail('El proyecto admite entre 1 y 64 mods.');"),
    ),
}


def windows_script(name, source):
    for shared, windows in WINDOWS_LIMITS[name]:
        if source.count(shared) != 1:
            raise ValueError(f"Unexpected validation code in {name}")
        source = source.replace(shared, windows)
    return source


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
            source=windows_script(name,source)
            assert source.count('window.webkit.messageHandlers')==1
            source=source.replace('window.webkit.messageHandlers','window.frostWindows.messageHandlers')
        (web/name).write_text(source.replace('⌘S','Ctrl+S').replace('Leer captura local · Mac','Leer captura local · Windows'))
    (web/'project.js').write_text(windows_script('project.js', (HERE.parent/'project.js').read_text()))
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