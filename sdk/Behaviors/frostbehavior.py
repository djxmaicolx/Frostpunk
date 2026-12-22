"""Validación y reproducción de FrostBehaviors/1 fuera del juego."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import zipfile
import hashlib

HERE=Path(__file__).resolve().parent


def read_behavior(path):
    if path.suffix=='.zip':
        with zipfile.ZipFile(path) as z:
            names=[n for n in z.namelist() if n.endswith('/Behaviors/main.json')]
            if len(names)!=1:
                raise ValueError('Se requiere un comportamiento en el ZIP')
            name=names[0]
            key,rel=name.split('/',1)
            manifest=key+'/mod.json'
            if (z.getinfo(name).file_size>131072 or z.getinfo(manifest).file_size>16384 or
                    z.namelist().count(manifest)!=1):
                raise ValueError('Paquete fuera de límites')
            raw=z.read(name)
            spec=json.loads(z.read(manifest))
            if spec['id']!=key or spec['content'][rel]!=hashlib.sha256(raw).hexdigest():
                raise ValueError('Identidad o huella incorrecta')
            return key,json.loads(raw)
    if path.stat().st_size>131072:
        raise ValueError('Documento demasiado grande')
    return path.stem,json.loads(path.read_bytes())


def simulate(program,documents,frames):
    mods=[]
    for path in documents:
        identity,behavior=read_behavior(path)
        mods.append(dict(id=identity,behavior=behavior))
    raw=json.dumps(dict(mods=mods,frames=frames),ensure_ascii=False,allow_nan=False).encode()
    if len(raw)>4194304:raise ValueError('Entrada superior a 4 MiB')
    p=subprocess.run([program],input=raw,stdout=subprocess.PIPE,timeout=10,check=True)
    return json.loads(p.stdout)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mods',type=Path,nargs='+',help='Documentos JSON o ZIP de comportamiento, en orden de ejecución')
    parser.add_argument('--vm',type=Path,default=HERE/('BehaviorLab.exe' if sys.platform=='win32' else 'BehaviorLab'))
    parser.add_argument('--frames',type=Path,help='Lista de observaciones JSON')
    parser.add_argument('--restore',type=Path,help='Estado de un paso anterior o captura latest.json del laboratorio')
    parser.add_argument('--save',type=Path,help='Crear una captura nueva en un archivo que no exista')
    args=parser.parse_args()
    frames=json.loads(args.frames.read_bytes()) if args.frames else []
    if args.restore:
        if not frames:parser.error('Indica las observaciones para restaurar el estado')
        r=json.loads(args.restore.read_bytes())
        frames[0]['restore']=r.get('output',r)['state']
    report=simulate(args.vm.resolve(strict=True),args.mods,frames)
    print(json.dumps(report,indent=2,ensure_ascii=False))
    if report['errors'] or any(step['errors'] for step in report.get('results',[])):
        return 1
    if args.save:
        if not frames:parser.error('No hay observaciones para guardar')
        with args.save.open('x',encoding='utf-8') as f:
            json.dump(report['results'][-1],f,ensure_ascii=False,indent=2)
    return 0


if __name__=='__main__':
    sys.exit(main())
