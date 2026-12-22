"""Comprobar el ZIP animado del banco, los rechazos y los dos formatos históricos."""
from pathlib import Path
import io
import json
import os
import sys
import tempfile
import zipfile
import zlib

sys.path.insert(0,str(Path(__file__).resolve().parent))
from CheckTypeBank import activate,release_readers


def rejects(code,call):
    try:call()
    except Exception as error:assert code in str(error),(code,str(error))
    else:raise AssertionError('No se produjo '+code)


def check_mixed(path):
    """Intercambiar manifiesto, dependencia, versión y contenido sin alterar el original."""
    sys.path.insert(0,str(Path(os.environ['FROSTEDITOR_CODE'])/'Readers'))
    import custom_city
    _,spec,logic=custom_city.payload(path)
    owner=spec['id']+'_logic'
    assert logic and isinstance(json.loads(logic),dict)
    with zipfile.ZipFile(path) as archive:
        original={k:archive.read(k) for k in archive.namelist()}
    manifest=owner+'/mod.json'
    previous=json.loads(original[manifest])
    assert logic==original[owner+'/Behaviors/main.json']
    with tempfile.TemporaryDirectory() as work:
        invalid=Path(work)/'cruce.zip'
        for change in (dict(id='otro'),dict(dependencies=[]),dict(version='0.0.0'),
                       dict(content={'Behaviors/main.json':'0'*64})):
            files=dict(original)
            files[manifest]=json.dumps(dict(previous,**change)).encode()
            with zipfile.ZipFile(invalid,'w') as archive:
                for name,raw in files.items():archive.writestr(name,raw)
            rejects('El comportamiento no coincide',lambda:custom_city.payload(invalid))
    print('OK · versión, propietario, dependencia y huella de la lógica en',path.name)


def check(path,tool,cache):
    import mods,gameplay_resources as gp,frostcity,integration as api
    with zipfile.ZipFile(path) as archive,tempfile.TemporaryDirectory() as work:
        assert archive.comment==b'FrostCity/3 | MacCity/dev1 | Offline editor only'
        assert len(archive.namelist()) in (2,4) and len(archive.namelist())==len(set(archive.namelist()))
        assert all(api.canonical(name) for name in archive.namelist())
        assert sum(r.file_size for r in archive.infolist())<50*1024**2
        prefix='paso_del_acorazado/'
        targets={prefix+'mod.json',prefix+'Maps/paso_del_acorazado.frostscene'}
        if len(archive.namelist())==4:
            targets.update({'paso_del_acorazado_logic/mod.json','paso_del_acorazado_logic/Behaviors/main.json'})
        assert set(archive.namelist())==targets
        stage=Path(work).resolve()
        archive.extractall(stage/'Mods')
        rejects('No se puede activar en partida',lambda:tool.validate(stage,live=True))
        files,_=tool.validate(stage)
        assert set(files)=={'Mods/'+k for k in targets}
        folder=stage/'Mods'/prefix
        spec=mods.manifest(folder)[0]
        assert spec['cityProfile']==mods.CITY_PROFILE==tool.CITY_PROFILE and spec['dependencies']==[]
        assert spec['framework']=='>=0.6' and spec['gameVersion']=='1.6.1'
        for reader in release_readers():
            rejects('MOD_MANIFEST',lambda:reader.contents(folder,spec))
        rejects('CITY_LOCAL_PROFILE',lambda:mods.contents(folder,dict(spec,cityProfile='b8')))
        packages=[(folder,spec,mods.contents(folder,spec))]
        rejects('CITY_LOCAL_REQUIRED',lambda:gp.compile_content(tool.ROOT,packages,legacy=False))
        key,=spec['content']
        packed=(folder/key).read_bytes()
        arguments=packed,spec['content'][key],folder.name
        rejects('CITY_LOCAL_REQUIRED',lambda:frostcity.read(*arguments))
        motion=api.read_verified(cache/'Invernia.zip',max_bytes=8*1024**2)[0]
        originals=frostcity.local_motion(motion)
        data,labels=frostcity.read(*arguments,motion=motion)
        assert labels[0]==spec['name'] and all(data[k]==v for k,v in originals.items())
        raw=zlib.decompress(packed)
        header=json.loads(raw.split(b'\n',1)[0])
        assert header['schema']=='FrostCity/3' and len(header['files'])==18
        assert set(k for k,_ in header['files'])==set(data)-set(originals)
        assert all(member not in raw for member in originals.values())
        wrong=dict(header,files=[['iv04_elevacion',1]])
        probe=zlib.compress(json.dumps(wrong).encode()+b'\nx')
        rejects('CITY_MEMBER',lambda:frostcity.read(probe,api.sha(probe),folder.name,motion=motion))
        scratch=io.BytesIO()
        with zipfile.ZipFile(scratch,'w',zipfile.ZIP_DEFLATED) as out:
            for name,raw in originals.items():
                if name=='iv04_elevacion':raw=bytes([raw[0]^1])+raw[1:]
                out.writestr(name,raw)
        rejects('CITY_LOCAL_PROFILE',lambda:frostcity.local_motion(scratch.getvalue()))
        print('OK · 18 miembros, 36 referencias resueltas y verificadas, rechazos de perfil, alta y caché')
    maps=Path(__file__).resolve().parents[5]/'Mods/Mapas'
    for version,name in enumerate(('mapa_canon_de_prueba','paso_del_acorazado'),1):
        city=mods.CityArchive((maps/(name+'-1.0.0.zip')).read_bytes())
        assert city.name==name and 'cityProfile' not in city.spec
        args=city.packed,next(iter(city.spec['content'].values())),name
        rejects('CITY_LOCAL_REQUIRED',lambda:frostcity.read(*args,motion=motion))
        content=mods.contents(city,city.spec)
        _,report=gp.compile_content(tool.ROOT,[(city,city.spec,content)],legacy=False)
        assert report['endless']['schema']=='FrostCity/'+str(version)
        print('OK ·',name,report['endless']['schema'])


if __name__=='__main__':
    resources=Path(os.environ['FROSTEDITOR_RESOURCES'])
    check(Path(sys.argv[1]),activate(resources),resources)
    for arg in sys.argv[2:]:check_mixed(Path(arg))
