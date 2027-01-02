"""Composición de UI de sesión y compatibilidad con los suplementos de menú antiguos."""
import hashlib
import json
import os
from pathlib import Path
import tempfile
import zlib

import integration as api
import menu_templates as ui

LEGACY='ba697258832a0a55fd58293542b94b29e07902cc4e9a5935a44a49943290c648'


def fingerprints(pair):
    return [hashlib.sha256(blob).hexdigest() if blob is not None else None for blob in pair]


def old_button(blobs):
    data,index=blobs
    if not data or not index or len(index)!=40:
        return False
    try:
        stream=zlib.decompressobj(31)
        panel=stream.decompress(data,100034)
    except zlib.error:
        return False
    return (stream.eof and not stream.unused_data and hashlib.sha256(panel).hexdigest()==LEGACY and
            index==ui.HEADER+(1).to_bytes(8,'little')+ui.ROW.pack(ui.PANEL,len(data),len(panel),0,1))


def publish(path,blob,replace=False):
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as tmp:
        temp=Path(tmp.name)
        try:
            tmp.write(blob)
            tmp.flush()
            os.fsync(tmp.fileno())
            if replace:
                os.replace(temp,path)
            else:
                os.link(temp,path)
        finally:
            temp.unlink(missing_ok=True)


def _sources(framework,repo,artwork):
    base=api.resources(framework)
    for name in (['templates','textures-s3'] if artwork else ['templates']):
        api.require(not any(repo.glob(name+'_00[23].*')),'MENU_RESOURCE_PRIORITY_CONFLICT')
        for ext in ('idx','dat'):
            p=repo/(name+'.'+ext)
            api.require((p.is_symlink() if not api.platform_io else p==base/p.name and not p.is_symlink())
                        and p.resolve(strict=True)==(base/p.name).resolve(strict=True),
                        'INVALID_MENU_BASE')


def compose(framework,menus,composer):
    """AUTO comparte los miembros en memoria. Solo gameplay_resources publica los pares."""
    if not menus:
        return
    repo=api.repository(framework)
    artwork=any('frostUI' in m or m.get('cityHUD',{}).get('version')==2 for m in menus)
    _sources(framework,repo,artwork)
    with composer.composing_updates():
        ui.compile_menu(repo,menus,composer=composer,digests=api.platform_io.MENU if api.platform_io else None)
        if artwork:
            ui.frost_ui.compose_textures(repo,menus,composer)


def recover(framework):
    """Retirar solo pares inventariados, después de restaurar los originales de GameplaySession."""
    if not os.path.lexists(api.safe_path(framework,'Runtime/MenuResources.json')):
        return False
    sync(framework,[],recover_only=True)
    return True


def sync(framework,menus,legacy=False,*,recover_only=False):
    """Compatibilidad con herramientas independientes y diarios de esquema 1/2."""
    repo=api.safe_path(framework,'Repository')
    journal=api.safe_path(framework,'Runtime/MenuResources.json')
    previous=[]
    had_textures=False
    if os.path.lexists(journal):
        state=api.read_json(journal,0o600)
        api.require(isinstance(state,dict) and state.get('schema') in (1,2) and
                    isinstance(state.get('pairs'),list),'INVALID_MENU_JOURNAL')
        had_textures=state['schema']==2
        previous=state['pairs']
        api.require(1<=len(previous)<=2 and all(isinstance(pair,list) and len(pair)==(4 if had_textures else 2)
                    for pair in previous),'INVALID_MENU_JOURNAL')

    artwork=any('frostUI' in m or m.get('cityHUD',{}).get('version')==2 for m in menus)
    owns_art=had_textures or artwork
    names=['templates']+(['textures-s3'] if owns_art else [])
    paths=[repo/(name+'_001.'+ext) for name in names for ext in ('dat','idx')]
    if not menus and not previous and not any(os.path.lexists(p) for p in paths):
        return 'NONE'
    limits=[2100000,4096,13*1024*1024,4096]
    def read(i):
        p=paths[i]
        if not os.path.lexists(p):
            return None
        api.require(not p.is_symlink() and p.is_file(),'MENU_RESOURCE_CONFLICT')
        return api.read_verified(p,max_bytes=limits[i])[0]

    blobs=[read(i) for i in range(len(paths))]
    current=fingerprints(blobs)
    if artwork and not had_textures:
        api.require(not any(v is not None for v in current[2:]),'FROSTUI_TEXTURE_CONFLICT')
        previous=[pair+[None,None] for pair in previous]
    if not recover_only and old_button(blobs[:2]) and not any(current[2:]):
        if legacy and not menus and not previous:
            return 'LEGACY'
    else:


        for i in range(0,len(paths),2):
            pair=current[i:i+2]
            if any(pair):
                api.require(any(pair==v[i:i+2] or pair==[v[i],None] for v in previous),
                            'MENU_RESOURCE_CONFLICT')
    if recover_only:

        for j in ([1,0,3,2] if owns_art else [1,0]):
            if blobs[j] is not None:
                api.require(read(j)==blobs[j],'MENU_CHANGED')
                paths[j].unlink()
        journal.unlink()
        return 'REMOVED'
    desired=[None]*len(paths)
    if menus:
        _sources(framework,repo,artwork)
        desired[:2]=ui.compile_menu(repo,menus)
        if artwork:
            desired[2:]=ui.frost_ui.compile_textures(repo,menus,ui.ROW,ui.HEADER)
    api.require(all(blob is None or len(blob)<=limits[i] for i,blob in enumerate(desired)),'MENU_LIMIT')
    target=fingerprints(desired)
    def record(pairs,images):
        publish(journal,json.dumps(dict(schema=2 if images else 1,pairs=pairs)).encode(),True)
    def finish():
        if not menus:
            journal.unlink(missing_ok=True)
        elif previous!=[target] or had_textures!=artwork or current!=target:
            record([target if artwork else target[:2]],artwork)
    if current==target:
        finish()
        return 'UNCHANGED'


    removed=[]
    added=[]
    try:
        record([current,target],owns_art)
        order=[1,0,3,2] if owns_art else [1,0]
        for j in order:
            if blobs[j] is not None:
                api.require(read(j)==blobs[j],'MENU_CHANGED')
                paths[j].unlink()
                removed.append(j)
        for j in reversed(order):
            if desired[j] is not None:
                publish(paths[j],desired[j])
                added.append(j)
        api.require([read(i) for i in range(len(paths))]==desired,'MENU_CHANGED')
        finish()
    except (Exception, KeyboardInterrupt):

        for j in reversed(added):
            if read(j)==desired[j]:
                paths[j].unlink()
        for j in reversed(removed):
            if not os.path.lexists(paths[j]):
                publish(paths[j],blobs[j])
        if [read(i) for i in range(len(paths))]==blobs:
            if previous:
                record(state['pairs'],had_textures)
            else:
                journal.unlink(missing_ok=True)
        raise
    return 'PREPARED' if menus else 'REMOVED'


def prepare(framework,menus,plan):
    import universal_log as log
    legacy=any(m['id']=='FrostMultiplayer' and m['version']=='0.5.4' for m in plan['load'])
    try:
        result=sync(framework,menus,legacy)
        if result!='NONE':
            log.event(framework,'Menu','RESOURCES_'+result+' menus='+str(len(menus)))
        return result
    except (OSError,ValueError,RuntimeError,KeyError,TypeError,zlib.error) as error:
        log.event(framework,'Menu','RESOURCES_BLOCKED '+str(error)[:150],'WARNING')
        return 'BLOCKED'
