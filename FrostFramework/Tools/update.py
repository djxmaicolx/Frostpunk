"""Actualización desde el ZIP extraído. El diario de AppEntry nunca se reemplaza."""
from pathlib import Path
import base64
import contextlib
import os
import subprocess
import tempfile

import integration as api
import manage
import frostinstall as vfs

PACKAGE='Tools/Package.json'
BASES={
    'r4.34':'ca637e8a1a452a5c27fde0b0cbe2d624d1e5d6d8a7aca1ae08d7b8fbb09cc8f1',
    'r4.33':'d397ea380798a4d5ebb25cb4f68dbd3053469a6104be6bc140082bc31cdd7f37',
    'r4.32':'de10526ded346509b108a9854884a6c2aa8f4225d9ca8e02b16edeeabd28e76b',
    'r4.31':'58136267e16731dc1e5336db20e27014ac98a8c5f216680f4f01b0d56438a84a',
    'r4.30':'56f98b5551c499296b827b69626e1f813b4b6203275e342b0f28ab1f50ddcf81',
    'r4.29':'2028604e714f5ad48d489839253357e0b3e4ec4b867bf3663fc24b9c7bbfc003',
    'r4.28':'3baa19a3512e216584770c10fa3fc006b334f9c002178b32b736efa21dc753ac',
    'r4.27':'d74dbc950f2e94f336f4b276ab308253b4f6a6f9ed15b7f9632398be05fbf56b',
    'r4.26':'b9d29255717ac87b9cf51526d67d45f1919a933b24af60e5ae54b29c8a81a694',
    'r4.25':'d63b4bf08868a3d6d28e0b20fdac39cfa0722857fe9bbcf56ef11209bb609852',
    'r4.24':'7af5b746ecc66b5b37089533f246986871ae6e15b64d7f59d98742dbbd9b40d7',
    'r4.23':'efb1b22290b64b64e4df9ad21a81882e5fcfe1dc83c7b060991b6899835e75b1',
    'r4.22':'2df9aa19e2af1629bbd7f2cccf492734f762298860d63fe4ae7c5f06bb7bcf5b',
    'r4.21':'d43a52b63552178d9067af5e12443532ed6bdde01ff460fc11b03cf0e0e5a4ce',
    'r4.20':'4d0213fefbb34036c1ebd4c34f3c59bbc63095e1421abfa7b42ef009bac0873c',
    'r4.19':'e886f4bc8de278d3c522f58e00764add3396191673ec9ac829e07cb6a5f717eb',
    'r4.18':'efaa7acab96ede9416b1353d739513c84571ab72fbc51aece0be856e36019e2f',
    'r4.17':'b037a0fc909f765b7120c853be8a46b17311586214840170df5bd24282c925dc',
    'r4.13':'9a30cbf61f35b43e8c56cb52ced5489eb04d59edcdffbfa4c377510079df395a',
    'r4.14':'9362bd8393a4da3a297be532c26ad4202c3c370693f3ae25cadb3e8e50acb721',
    'r4.16':'362e07da7666fdc932074d501e97868c2baa80a9426a9de485ea2561083db4a2',
    'r4.15':'f73f0126fbf331e26435a5046c03518ad46c5115e1c75d51333a4e649b26ffb7',
}
NEW={'Developer/AppEntry/frostmaps.py','Developer/AppEntry/MapProfile.json','Developer/AppEntry/GameplayResearch.json','Developer/AppEntry/GameplayAccelerated.json','Developer/AppEntry/GameplayRange.json','Developer/AppEntry/GameplayExtended.json','Update.command','Tools/update.py','Developer/AppEntry/gameplay_resources.py','Developer/AppEntry/GameplayProfile.json'}
NEW.update('Developer/AppEntry/'+n for n in ('TreeProfile.json','frosttrees.py'))
NEW.update('Developer/AppEntry/tree_'+n+'.py' for n in
           'tables society scenarios difficulty economy modifiers agent_statistics abilities effects dilemmas gameevents'.split())
ALLOWED=NEW | {'Core/Content.lua','Developer/AppEntry/entry_host.py'} | {'Developer/AutoDevConsole/'+n for n in ('activation.py','developer.py','Manifest.json')} | {
    'Developer/AppEntry/DeveloperR2.json','Developer/AppEntry/auto_start.py','Console/Manifest.json','Console/Support/L3b/Bundle.json','loader.lua',
    'README.txt','Tools/setup.py','Tools/frostinstall.py'} | {
    'Developer/AppEntry/'+n for n in ('Manifest.json','Native/RegisterApp.c','RegisterApp',
                                     'Native/Interface.m','menu_resources.py','frost_ui.py','menu_templates.py','mods.py','integration.py','manage.py','universal_log.py')}


def closed():
    manage.game_closed()
    for name in ('FrostAppEntry','FrostShell','Frostpunk'):
        result=subprocess.run(['/usr/bin/pgrep','-x',name],capture_output=True,timeout=5)
        api.require(result.returncode==1 and not result.stderr,'Quit Frostpunk and FrostShell first.')


def read(root,name):
    path=api.safe_path(root,name)
    return api.read_verified(path) if os.path.lexists(path) else (None,None)


def replace(path,data,mode):
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as temp:
        tmp=Path(temp.name)
        try:
            temp.write(data)
            temp.flush()
            os.fchmod(temp.fileno(),mode)
            os.fsync(temp.fileno())
            if not os.path.lexists(path):
                os.link(tmp,path)
            else:
                os.replace(tmp,path)
        finally:
            tmp.unlink(missing_ok=True)


def validate_target(paths,support):
    fw=paths.framework
    api.require(not os.path.lexists(paths.runtime/'Pending.txt'),'Pending game launch. Update cancelled.')
    state=api.read_json(paths.runtime/'InstallState.json',0o600)
    api.require(state.get('status')=='INSTALLED','Finish or recover the previous installation first.')
    _,original=manage.transaction_paths(paths,state)
    api.require(original.is_dir() and original.resolve()==original,'Original backup not found.')


    api.effective_baseline(paths,state,api.r2_reference()['baseline'])
    repo=api.read_json(fw/'Runtime/InstallState.json',0o600)
    api.require(repo['app']==str(paths.app) and repo['framework']==str(fw) and
                repo['support']==str(support) and repo['installed_link']==str(fw) and
                vfs.link_value(support/'FrostFramework')==str(fw) and
                vfs.repository_config.repository(api.read_verified(support/'config.bin')[0])[0]==str(fw/'Repository')+'/',
                'The active Repository does not match the installation.')


def apply(source,paths,support,version):
    fw=paths.framework
    old_raw,old_record=read(fw,PACKAGE)
    new_raw,new_record=read(source,PACKAGE)
    api.require(old_raw and new_raw,'Missing package inventory.')
    old,new=map(api.parse_json,(old_raw,new_raw))
    api.require(new['release']==version and new['version']==old['version']==api.VERSION,
                'Incompatible AppEntry version.')
    before,after=old['files'],new['files']

    vfs.verify_overlay(fw/'Repository')
    before=before.copy()
    for filename,digest in vfs.OVERLAY.items():
        key='Repository/'+filename
        if key in before:
            api.require(before.pop(key)['sha256']==digest,'Unsupported bootstrap profile.')
    if old_raw==new_raw:
        for name,item in after.items():
            api.require(read(fw,name)[1]==item,'Installed file changed · '+name)
        api.verify_r2(fw)
        print('Already up to date · '+version)
        return
    api.require(BASES.get(old['release'])==old_record['sha256'] and
                set(after)==set(before)|NEW,'Unsupported installed package. Nothing changed.')
    additions=NEW-set(before)
    changes=sorted(name for name,item in after.items() if before.get(name)!=item)
    api.require(set(changes)<=ALLOWED and set(changes)>=additions,'Update requires a different installer.')
    journal=paths.runtime/('Update-'+version+'.json')
    saved=api.read_json(journal,0o600) if os.path.lexists(journal) else None
    if saved is not None:
        api.require(saved['from']==old_record and saved['to']==new_record,
                    'A different update is pending. Keep the existing files.')
    originals={}
    payload={}
    for name,item in after.items():
        raw,current=read(fw,name)
        if name not in changes:
            api.require(current==item,'Installed file changed · '+name)
            continue
        data,record=read(source,name)
        api.require(record==item and api.valid_item(item),'Update file changed · '+name)
        previous=before.get(name)
        api.require(current==previous or (saved is not None and current==item),
                    'Local change or name conflict · '+name)
        if previous:
            if saved is not None:
                raw=base64.b64decode(saved['files'][name],validate=True)
            api.require(api.sha(raw)==previous['sha256'],'Invalid update backup · '+name)
            originals[name]=raw
        payload[name]=data
    originals[PACKAGE]=old_raw
    payload[PACKAGE]=new_raw
    before=dict(before,**{PACKAGE:old_record})
    after=dict(after,**{PACKAGE:new_record})
    snapshot={'from':old_record,'to':new_record,
              'files':{n:base64.b64encode(raw).decode('ascii') for n,raw in originals.items()}}
    if saved is None:
        manage.write_json(journal,snapshot)
    api.require(api.read_json(journal,0o600)==snapshot,'Update backup failed verification.')
    print('Updating',old['release'],'→',version,'·',len(payload),'files',flush=True)
    closed()
    validate_target(paths,support)
    try:

        for name,data in payload.items():
            current=read(fw,name)[1]
            if current==after[name]:
                continue
            api.require(current==before.get(name),'Concurrent change · '+name)
            replace(api.safe_path(fw,name),data,after[name]['mode'])
        for name,item in after.items():
            api.require(read(fw,name)[1]==item,'Verification failed · '+name)
        validate_target(paths,support)
        host=api.load_r2(paths)
        host.verify_backend(fw,host.components()[-1])
    except BaseException:
        for name in reversed(payload):
            if read(fw,name)[1]!=after[name]:
                continue
            path=api.safe_path(fw,name)
            if name in additions:
                path.unlink()
            else:
                replace(path,originals[name],before[name]['mode'])
        raise
    print('Updated and verified · '+version+' · Mods and the original game backup are unchanged.')


def update(source,support,version):
    link=support/'FrostFramework'
    api.require(link.is_symlink(),'No active installation. Use Install.command for a clean install.')
    fw=link.resolve(strict=True)
    paths=api.paths_for_game(fw.parent)
    api.require(fw==paths.framework and (source==fw or fw not in source.parents),
                'Extract the new ZIP outside the installed folder.')
    closed()
    with contextlib.ExitStack() as stack:
        for name in ('Runtime/Developer/AutoDevConsole/session.lock',api.RUNTIME+'/install.lock',
                     api.RUNTIME+'/launch.lock','Bridge/.frostcmd.lock'):
            lock=api.safe_path(fw,name)
            api.require(lock.is_file(),'Missing installation lock.')
            stack.enter_context(manage.lock(lock))
        closed()
        validate_target(paths,support)
        import gameplay_resources
        gameplay_resources.recover(fw)
        maps=api.safe_path(fw,'Maps')
        api.require(not os.path.lexists(maps) or maps.is_dir(),'Invalid Maps directory.')
        apply(source,paths,support,version)
        maps.mkdir(exist_ok=True)
