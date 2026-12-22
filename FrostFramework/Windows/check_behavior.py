"""Prueba la DLL de banco en una carpeta nueva. No usa el juego ni su reloj."""
from pathlib import Path
import sys,json,subprocess
root=Path(__file__).resolve().parent
sdk=root.parents[1]/'sdk/Behaviors'
folder=Path(sys.argv[1]).resolve()
folder.mkdir()
(folder/'Active').mkdir()
doc=json.loads((sdk/'Grid.json').read_text())
doc['script']='if event=="reset" then global.c=(global.c or 0)+1 end'
(folder/'Active/Behaviors.json').write_text(json.dumps(dict(mods=[dict(id='grid',behavior=doc)])))
subprocess.run([sys.executable,'-IB',sdk/'build.py','fixture',folder/'fixture.dll'],check=True)
subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-Os','-s','-Wall','-Werror',
                root/'bench_behavior.c','-luser32','-o',folder/'bench.exe'],check=True)
for i in [1,2]:
    if i==2:
        # Un estado truncado no debe ocultar el checkpoint válido ni causar una lectura fuera del archivo.
        bad=folder/'Behaviors'/('a'*32+'-31.json')
        bad.write_text('{"clock":0,"sha256":"'+('f'*64)+'",             "state":}')

    subprocess.run([*sys.argv[2:],folder/'bench.exe'],check=True,cwd=folder,timeout=35)
    d=json.loads((folder/'Behaviors/latest.json').read_text())
    assert not d['errors'] and d['panels'][0]['title']=='Red eléctrica'
    assert d['state']['mods']['grid']['global']['c']==i,d
    print(i,d['panels'],d['events'])
