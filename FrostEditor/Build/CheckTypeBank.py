"""Verify the export setup offline without writing to the installation."""
from pathlib import Path
from functools import cache
import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import zipfile


def activate(folder):
    code=Path(os.environ['FROSTEDITOR_CODE']).resolve(strict=True)
    assert folder.resolve(strict=True)==Path(os.environ['FROSTEDITOR_RESOURCES']).resolve(strict=True)
    subprocess.run(['codesign','--verify','--deep','--strict',code.parents[1]],check=True)
    sys.path.insert(0,str(code))
    import editor_tool as tool
    assert tool.verify('Developer/')
    sys.path.append(str(tool.CODE))
    tool.use_development_profile()
    import integration
    integration.module_manifest()
    return tool


@cache
def release_readers():
    """Test the validators pinned by the signed application."""
    import editor_tool as tool
    archives=Path(__file__).resolve().parents[5]/'Mods/FrostFramework'
    readers=[]
    name='Developer/AppEntry/mods.py'
    for build,pins in [(7,tool.BEHAVIOR_TOOLS),(8,tool.B8),(11,tool.B8)]:
        with zipfile.ZipFile(archives/f'FrostFramework-0.6-macOS-b{build}.zip') as package:
            raw=package.read('FrostFramework/'+name)
        if hashlib.sha256(raw).hexdigest()!=pins[name]:
            raise ValueError(f'La huella del lector b{build} no coincide con la aplicación')
        with tempfile.TemporaryDirectory() as work:
            path=Path(work)/'mods.py'
            path.write_bytes(raw)
            spec=importlib.util.spec_from_file_location('reference_b'+str(build),path)
            module=importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            readers.append(module)
    return readers


def check_package(mod,archive,profile):
    """Use only these self-contained authoring fixtures."""
    import mods
    spec=mods.manifest(mod)[0]
    assert spec.get('typesProfile')==profile and spec['dependencies']==[]
    assert spec['gameVersion']=='1.6.1' and spec['framework']=='>=0.6' and spec['id']==mod.name
    assert set(archive.namelist())=={mod.name+'/'+name for name in ['mod.json',*spec['content']]}
    for key,sha in spec['content'].items():
        raw=(mod/key).read_bytes()
        assert hashlib.sha256(raw).hexdigest()==sha and not zipfile.is_zipfile(mod/key)
        assert not any(token in raw for token in (b'/Users/',b'/Volumes/',b'FrostLibrary/',b'FrostEditor Cache/'))
        if key in (mods.TYPES,mods.BEHAVIOR):continue
        if key=='Maps/prueba_fichas.frostdesign.json' and mod.name=='prueba_fichas':
            design=json.loads(raw)
            assert design['schema']=='FrostDesign/1' and not design['design']['objects']
            continue
        assert key.startswith('Assets/') and key.split('/')[1].startswith(('Static_','Albedo_','Material_','Snow_')),key
    if profile:
        for reader in release_readers():
            try:reader.contents(mod,spec)
            except Exception as error:assert 'MOD_MANIFEST' in str(error),str(error)
            else:raise AssertionError(reader.__name__+' admitió el perfil dev1')
        # Editing a string must not downgrade the development manifest.
        for value in ('0.6-b7','0.6-b8','0.6-b11',''):
            try:mods.contents(mod,dict(spec,typesProfile=value))
            except Exception as error:assert 'TYPES_PROFILE' in str(error),str(error)
            else:raise AssertionError('Se aceptó el perfil incompatible '+value)
    return spec


def check_kitchen_project(project,mod,spec,models,types,payload):
    """Compare the ChecksTrialTypes project with its normal export."""
    import mods,frostmesh,integration
    from frost_ids import murmur2
    files={p.relative_to(project).as_posix():p for p in project.rglob('*') if p.is_file()}
    manifest=json.loads(files.pop('Manifest.json').read_bytes())
    assert manifest['schema']=='FrostMod/1' and manifest['order']==[spec['id']]
    assert all(manifest[key]==spec[key] for key in ('id','name','version','author','dependencies'))
    assert {name:hashlib.sha256(path.read_bytes()).hexdigest() for name,path in files.items()}==manifest['files']
    source=json.loads(files['Overrides/Project.json'].read_bytes())
    assert source['gameVersion']==spec['gameVersion'] and source['schema']=='FrostProject/2'
    assert source['mods']=={spec['id']:dict(changes={},dependencies=[],version=spec['version'])}
    editor=json.loads(files['Overrides/Editor.json'].read_bytes())
    assert not editor['instances'] and len(editor['assets']) in (4,6)
    behaviors=json.loads((mod/mods.BEHAVIOR).read_bytes())
    assert {k:json.loads(v) for k,v in editor['typeLogic'].items()}==behaviors['documents']
    assets={a['id']:a for a in editor['assets']}
    referenced=set()
    for saved,cooked in zip(editor['types'],types,strict=True):
        assert dict(saved,asset='ff_static_'+saved['asset'].replace('-','').lower())==cooked
        mesh=assets[saved['asset']]
        image=assets[mesh['albedo']]
        referenced.update((mesh['id'],image['id']))
        assert not mesh['png'] and image['png'] and image['name']=='Cobre.png'
        binary,albedo,*materials=models[cooked['asset']]
        assert (mod/binary).read_bytes()==files['Overrides/Assets/'+mesh['id']+'.mesh'].read_bytes()
        token=integration.sha(('FrostMesh/1/'+spec['id']+'/'+cooked['asset']).encode())
        prefix='resources/picable/ff_'+token[:10]+'_'
        def verify_texture(path,channel):
            key=murmur2((prefix+channel+'_00.texture').encode())
            pixels=frostmesh.decode_dds((mod/path).read_bytes(),material=channel=='nor')
            assert pixels==payload['textures-s3'][key]
        verify_texture(albedo,'alb')
        if materials:
            assert cooked['title']=='Cocina de cobre' and not mesh.get('packedPBR')
            material,=materials
            for name in ('pbr','normal'):
                target=mesh[name]
                assert assets[target]['png'] and 'Overrides/Assets/'+target+'.png' in files
                referenced.add(target)
            verify_texture(material,'nor')
            print('OK · canales de material y normales del primer modelo recompuestos en textures-s3')
        else:assert not mesh['pbr'] and not mesh.get('normal')
        with tempfile.TemporaryDirectory() as work:
            path=Path(work)
            (path/'albedo.png').write_bytes(files['Overrides/Assets/'+image['id']+'.png'].read_bytes())
            tool=Path(os.environ['FROSTEDITOR_CODE'])/'editor_tool.py'
            subprocess.run(['/usr/bin/python3','-IB',tool,'albedo',path],check=True)
            assert (mod/albedo).read_bytes()==(path/'albedo.dds').read_bytes()
    assert referenced==set(assets)
    print('OK · proyecto, referencias, lógicas, dos mallas y recodificación de ambos albedos BC3',flush=True)
