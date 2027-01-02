"""Genera el catálogo con las herramientas del lector y los recursos locales verificados."""
from pathlib import Path
import os
import subprocess
import tempfile
import zipfile

import integration as api

# El perfil fija identificadores, geometría y referencias de las escenas.
# Los datos del juego proceden del equipo del usuario.
SOURCE_PROFILE='285edbb95adf589c877d460dc4dc429812fe567e22609513bf1b403c353a196d'


def verify_base(framework, spec):
    """Comprobar el perfil original de Steam 1.6.1 cuando no hay actualización."""
    import frostmaps
    import gameplay_resources as gp
    import story
    api.require(api.platform_io is None and spec.get('version') == '0.4.0'
                and spec.get('game_uuid') == '381A9DB7-5849-39B1-85BC-208861544E41',
                'EDITOR_RECIPE_GAME')
    profile = api.read_json(Path(frostmaps.__file__).with_name('MapProfile.json'))
    story._members(framework,profile)
    gp.members(framework,profile,dict.fromkeys((profile['scenarios'],'fdf27723',*story.SCENES),[]))


def bind(profile, recipe):
    from structures import HOUSE
    roles = profile['roles']
    main = roles['meshes'][HOUSE]
    shapes = sorted(recipe['house'], key=lambda row: row[0] != main)
    api.require(len(shapes) == 5 and shapes[0][0] == main and
                roles['visuals'].get(HOUSE,shapes) == shapes, 'EDITOR_HOUSE_PARTS')
    roles['visuals'][HOUSE]=shapes


def _recipe(folder, spec):
    body,record=api.read_verified(api.safe_path(folder,'Recipe.json'),max_bytes=96*1024)
    api.require(record['sha256']==spec['mapRecipe'], 'EDITOR_RECIPE_CHANGED')
    recipe=api.parse_json(body)
    api.require(isinstance(recipe,dict) and recipe.get('schema')==1 and
                set(recipe)=={'schema','meshes','textures','house','story','members'} and
                isinstance(recipe['members'],list) and len(recipe['members'])==55,'EDITOR_RECIPE_SCHEMA')
    source={key:recipe[key] for key in ('meshes','textures','house','story')}
    api.require(api.identity(source)==SOURCE_PROFILE,'EDITOR_SOURCE_PROFILE')
    return recipe


def _validate(local,spec):
    for name in ('Story/textures-s3.dat','Story/textures-s3.idx','Session.zip'):
        path=api.safe_path(local,name)
        api.require(path.is_file() and path.stat().st_nlink==1, 'EDITOR_CACHE_FILE')
        expected=spec['mapEditor'] if name=='Session.zip' else spec['localFiles'][name]
        api.require(api.file_record(path)['sha256']==expected,'EDITOR_CACHE_CHANGED')


def _cook(framework,scratch,recipe,spec):
    import preview
    try:
        payload,report=preview.compile_editor(framework,None,scratch,recipe=recipe)
    except subprocess.SubprocessError as error:
        raise ValueError('EDITOR_THUMBNAIL_BUILD') from error
    api.require(report['models']==[],'EDITOR_RECIPE_CATALOG')
    members={f'{family}/{key:08x}':body for family,rows in payload.items() for key,body in rows.items()}
    members['Models.json']=b'[]'
    local=scratch/'Local'
    local.mkdir(mode=0o700)
    (scratch/'Story').rename(local/'Story')
    # Conservar el orden y las fechas para reproducir la caché byte a byte.
    with zipfile.ZipFile(local/'Session.zip','x') as out:
        for entry in recipe['members']:
            api.require(isinstance(entry,list) and len(entry)==3,'EDITOR_RECIPE_MEMBER')
            name,date,digest=entry
            api.require(isinstance(name,str) and name in members and isinstance(date,list)
                        and len(date)==6 and all(type(n) is int for n in date)
                        and 1980<=date[0]<=2107 and 1<=date[1]<=12 and 1<=date[2]<=31
                        and 0<=date[3]<24 and 0<=date[4]<60 and 0<=date[5]<60,
                        'EDITOR_RECIPE_ENTRY')
            body=members.pop(name)
            api.require(api.sha(body)==digest,'EDITOR_SOURCE_CHANGED '+name)
            out.writestr(zipfile.ZipInfo(name,tuple(date)),body,
                         compress_type=zipfile.ZIP_DEFLATED,compresslevel=3)
    api.require(not members,'EDITOR_CACHE_INCOMPLETE')
    _validate(local,spec)
    return local


def ensure_local(framework,folder,spec):
    """Validar la caché existente y publicar solo resultados verificados."""
    api.require(api.platform_io is None and spec.get('version')=='0.4.0','EDITOR_RECIPE_TARGET')
    recipe=_recipe(folder,spec)
    target=api.safe_path(folder,'Local')
    if os.path.lexists(target):
        _validate(target,spec)
        return
    origin=folder.stat()
    signature=api.identity(recipe)
    with tempfile.TemporaryDirectory(dir=folder.parent,prefix='.map-cache-') as name:
        local=_cook(framework,Path(name),recipe,spec)
        # Volver a cotejar las entradas y el destino antes del cambio de nombre atómico.
        current=api.safe_path(folder,'Local')
        api.require(os.path.samestat(origin,folder.stat()) and not os.path.lexists(current)
                    and api.read_json(api.safe_path(folder,'mod.json'))==spec
                    and api.identity(_recipe(folder,spec))==signature,'EDITOR_CACHE_CONFLICT')
        local.rename(current)
