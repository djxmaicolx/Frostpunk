"""Activar un ZIP local acreditado en el banco APFS con el diario de FrostEditor."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

src=Path(__file__).resolve().parents[2]
sys.path.insert(0,os.environ.get('FROSTEDITOR_CODE',str(src/'FrostEditor')))
import editor_tool as ed

def activate(archive,release):
    ed.verify('Developer/')
    fw=ed.ROOT
    ed.require((ed.CODE/'frostcity.py').is_file(),'Falta el lector de ciudad local.')
    with tempfile.TemporaryDirectory() as temp:
        stage=Path(temp).resolve()
        local=stage/'city.zip'
        raw=ed.checked(archive).read_bytes()
        ed.require(len(raw)<50*1024**2,'Tamaño del ZIP')
        local.write_bytes(raw)
        with zipfile.ZipFile(local) as z:
            name=archive.stem
            ed.require(re.fullmatch('[a-z][a-z0-9_]{0,45}',name),'Identificador del ZIP')
            scene=name+'/Maps/'+name+'.frostscene'
            manifest=name+'/mod.json'
            ed.require(sorted(z.namelist())==sorted([manifest,scene]) and
                z.getinfo(scene).file_size<=48*1024**2 and z.getinfo(manifest).file_size<=16384,'Contenido del ZIP')
            files={k:z.read(k) for k in (manifest,scene)}
        subprocess.run([sys.executable,'-B',src/'Unified/check_endless.py',release,ed.GAME,local],check=True)
        for k,data in files.items():
            dest=stage/'test/Mods'/k
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(data)
        pin=ed.checked(fw/'Runtime/LocalCity.json')
        record=dict(id=name,sha256=hashlib.sha256(files[scene]).hexdigest())
        with ed.closed(fw):
            ed.require(not (fw/ed.JOURNAL).exists() and not pin.exists(),'Hay otra prueba activa.')
            with pin.open('x') as out:
                os.fchmod(out.fileno(),0o600)
                json.dump(record,out)
            try:
                verified,base=ed.validate(stage/'test',True)
                ed.stage_test(fw,stage/'test',verified,base)
            except BaseException:
                if pin.exists() and not (fw/ed.JOURNAL).exists() and json.loads(pin.read_bytes())==record:
                    pin.unlink()
                raise
            print('Instalación verificada',record)

if __name__=='__main__':activate(*(Path(k).resolve(strict=True) for k in sys.argv[1:]))
