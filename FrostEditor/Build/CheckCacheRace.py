"""Reconstrucción completa en una copia incompleta, con dos aperturas concurrentes."""
from concurrent.futures import ThreadPoolExecutor
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def check():
    parser=argparse.ArgumentParser()
    parser.add_argument('--previous',type=Path,help='Referencia de un lector anterior. Preparar también la nueva caché en frío.')
    old=parser.parse_args().previous
    code=Path(os.environ['FROSTEDITOR_CODE']).resolve(strict=True)
    source=Path(os.environ['FROSTEDITOR_RESOURCES']).resolve(strict=not old)
    game=Path(os.environ['FROSTPUNK_APP']).resolve(strict=True)
    env=dict(PATH='/usr/bin:/bin',HOME=str(Path.home()),LANG='en_US.UTF-8')
    if old:
        expected=subprocess.check_output(['/usr/bin/python3','-IB',code/'prepare.py','--cache-path'],env=env,text=True)
        assert not source.parent.exists() and source==Path(expected.strip()).resolve()/'Resources'
    with tempfile.TemporaryDirectory(prefix='FrostEditor-recovery-') as tmp:
        cache=Path(tmp)/'FrostEditor Cache'
        root=cache/source.parent.name
        target=root/'Resources'
        target.mkdir(parents=True)
        project=cache/'Proyectos/Reserva.frostmod/Manifest.json'
        project.parent.mkdir(parents=True)
        project.write_bytes(b'{}')
        (root/'.frosteditor-020').write_text('FrostEditor/'+root.name)
        # Conservar identificador e inventario, sin los archivos que anuncian.
        shutil.copyfile((old or source)/'Ready.json',target/'Ready.json')
        before=target.stat().st_ino
        args=['/usr/bin/python3','-IB',code/'prepare.py','--app',game,'--cache',root]

        def start(destination=target):
            run=subprocess.run([*args[:-1],destination.parent],env=env,capture_output=True,text=True,timeout=1400)
            if run.returncode:
                raise RuntimeError(run.stdout[-500:]+run.stderr[-1500:])
            result=json.loads(run.stdout.strip().splitlines()[-1])
            assert Path(result['folder']).samefile(destination)
            return result['cached']

        with ThreadPoolExecutor(max_workers=3) as pool:
            if old:cold=pool.submit(start,source)
            readers=[pool.submit(start) for _ in range(2)]
            assert sorted(task.result() for task in readers)==[False,True]
            if old:assert not cold.result()
        assert target.stat().st_ino!=before
        ready=(target/'Ready.json').read_bytes()
        inventory=json.loads(ready)['files']
        if old:
            for name in ('Footprints.json','BuildingBounds.json'):
                actual=json.loads((source/name).read_bytes())
                assert actual==json.loads((old/name).read_bytes()),name
                print('OK · Geometría idéntica al lector anterior',name,len(actual))
        for name in ('OriginalIndex.json','NativeRoutes.json','PanelArt/Tree.json','BuildingLogic.json',
                     'TestCityRules.json','BuildingBounds.json','Footprints.json','Invernia.zip'):
            assert name in inventory and (source/name).read_bytes()==(target/name).read_bytes(),name
        print('OK · Dos aperturas, una generación y una reutilización ·',len(inventory),'archivos',flush=True)
        failed=subprocess.run(args+['--refresh'],env=dict(env,FROST_FFMPEG='/usr/bin/true'),
                              capture_output=True,text=True,timeout=60)
        assert failed.returncode and 'Selecciona el ejecutable ffmpeg' in failed.stderr,failed.stderr
        assert not list(root.glob('.preparing-*')) and project.read_bytes()==b'{}'
        assert (target/'Ready.json').read_bytes()==ready and start()
        print('OK · Rechazo de herramienta incorrecta, recuperación y proyecto intacto')


if __name__=='__main__':
    check()
