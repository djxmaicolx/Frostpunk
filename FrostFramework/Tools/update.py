"""Actualización desde el ZIP extraído. El diario de AppEntry nunca se reemplaza."""
from pathlib import Path
import base64
import contextlib
import os
import re
import subprocess
import tempfile

import integration as api
import manage
import frostinstall as vfs

PACKAGE='Tools/Package.json'

LOCAL_B13={
    '12b5aba35b0bc85f2da958f839eed9f18251f2da30d47927c54c7cc1404854e8',
    'ad0f6c420c0441c686360d2d08a833c7ca2dde10fa9f441cc440ce5bd3e1ed55',
}
BASES={
    '0.6-b13':'f338f3a7eb9b4c63f566b18366796d2cbd860b19345bd39bb6bd6d859e0aa051',
    '0.6-b12':'5e2ed74635fc633cca4a78341c3db068f44b2a954c725f4afce4a715c8a7786d',
    '0.6-b11':'458bde55cdef4ed66c713856a59692b7988bf1fb836a1883ab140304f4b3d9bd',
    '0.6-b10':'7b07ac7cde68e13da8c063a19823a3bef5fea552e0ab5e2445ac07d9d0ad9316',
    '0.6-b9':'6bc62e3260eaaa371307d9705571941dd585ea88de3674348d958db6761eb208',
    '0.6-b8':'a85f6eddf45b6e9855c476f278738daf7509ac848c4e2105865e4bee30dd1da1',
    '0.6-b7':'0e8be658082495e418234396031c445fc9a9191ffbb2a461fc89de84dab1f22b',
    '0.6-b6':'985f0fae9a7ca9750fa7c09ccd0ef609a2fcefe644889806e7f69e5ab402142a',
    '0.6-b5':'aeae657fce2641be1c86265c4fa6b963a8bb453eae523c1b8706c970c559616a',
    '0.6-b4':'0cd427e49a6a2143b459ce8dd4a50bc0ab0f419c7181e58ba0c2687ea84b0db1',
    '0.6-b3':'a5b96f2eb669d8be1177eff0dd5cea056ba4cd3092d6ae9f1ab9a7051daf2e4f',
    '0.6-b2':'4ca50b60470c2c374eba2b25102aa4c0fe0718880edaa291b753ee7ecf18e81d',
    '0.6':'e5081f874f6d62ded4008e049fdd47947d4d428590b0382477c6979119b451c1',
    '0.5':'6336bba8f1b876e57ac416fba94b1b00a088cec71aca00588f393ef4ba5e9ecf',
    'r4.60':'a9522933f44166b19200b2e5582951639746086612089c0d51e633055cb6737b',
    'r4.59':'0a4450ac0f8e32c99fd4b81f4a93e5d74d053fe5f1c2caebcf6d64f1a32809d5',
    'r4.58':'a58d96065cc30dbf8563f7e61e13924a9431e1248c28ba47df77c06079ba0522',
    'r4.57':'7238e0dce0c1a49671307be3f32235a63276cd75bdfc2739df0ef109968445c2',
    'r4.56':'850e5326085a02fe2aeb56e0564930c66d145f3a13facd61df554b8fa2bcdad0',
    'r4.55':'345ee455df9fd7da1f10309bbb6fa6c09b57449462216339b90dd8dae6d1d276',
    'r4.54':'85b5a0ad84755657469fe7e83ee01424fb8aed48cb81f9b00cbc7b542ae240a5',
    'r4.53':'1bbeb12d80fc7ebe39e4cd59c66222f2089e2550e573dc5114327734cac18b4e',
    'r4.52':'882292d779b972b7739b71ef42cc67ed56c7f8f5118c58451d4b6e24bafd0793',
    'r4.51':'20215217942bd00133a6855ad77b394d3d353bd79d8cacca51993a37ef892aa6',
    'r4.50':'4e811b69113887383dcc021affb06c62fbfb726871cd8726b18b3fe8ad94debb',
    'r4.49':'2e1d6984fcbc5a5db4b78e9cc0696163285106d1ff4cd7513c311257c64b43a8',
    'r4.48':'7c0df3d6c082ad7b6169b7c9babadf8f62bdb840d3bfcbc5f1e5c24ee2d3b2e8',
    'r4.47':'1ace9aeac42c31edc9d578a8787f39fad0fc7b752474277692899a635d188414',
    'r4.46':'f27f6fbda655f6203b52099688b3d49a46a0d8f852155d7fb19bff4926e12515',
    'r4.45':'1e0024caf9cb3a6559cf3a6cc87451f387c48e88a6f4eb40708e071d575f9746',
    'r4.44':'9c06a4383208be199c9aa8c9e097c0716207c34af138eb3163a194c5246543c5',
    'r4.43':'438d652c1171649e51f9dce42f354b3325eeca1c19109da6bc65899d32039561',
    'r4.42':'9702388ba85a01920eea922b5cfbbd7652c1e3cefda57e422a4edb462033eab7',
    'r4.41':'f60b668ef3414123cd2d8fb20fd69e92ba1e0b0907ea9ca9714a073a7ec77e55',
    'r4.40':'3bb69a241f628e1a18b10198c9ad21d300a3f9b747effbb8621ba0d12ee35721',
    'r4.39':'49f337cfa384c4357c76cc5f1085cdfed39db14996029e2740fa56dfcbc5fb80',
    'r4.38':'2a26a6271d64ac1df7160a491f34a0befa141b752cdaeea22886bcc1a98075ee',
    'r4.37':'594566ee3f3eabff19feb0aec15d172a770ca2d7008b7dfd880b174cf60e2088',
    'r4.36':'dfc8ba60e18418da86ad5bb73edf500302757eb545896bc0e6a560bc7d1ec9e3',
    'r4.35':'4a0424ad321b7fbbbc4e8de4fc379d6b3946a5935476cf47d7d9111eb591bc70',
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
NEW={'Developer/AppEntry/frostupdates.py','Developer/AppEntry/frostroles.py','Developer/AppEntry/frostterrain.py','Developer/AppEntry/TerrainProfile.json','Developer/AppEntry/frostsnow.py','Developer/AppEntry/frostmesh.py','Developer/AppEntry/frostmaps.py','Developer/AppEntry/MapProfile.json','Developer/AppEntry/GameplayResearch.json','Developer/AppEntry/GameplayAccelerated.json','Developer/AppEntry/GameplayRange.json','Developer/AppEntry/GameplayExtended.json','Tools/update.py','Developer/AppEntry/gameplay_resources.py','Developer/AppEntry/GameplayProfile.json'}
NEW.update('Developer/AppEntry/'+n for n in ('frostcity.py','frostendless.py','EndlessProfile.json','TreeProfile.json','frosttrees.py','ui.py','menu_recipe.py','menu_catalog.py','frostmenu.py'))
NEW.update('Developer/AppEntry/tree_'+n+'.py' for n in
           'tables society scenarios difficulty economy modifiers agent_statistics abilities effects dilemmas gameevents'.split())
NEW.add('Developer/AppEntry/frostbuilding.py')
NEW.add('Developer/AppEntry/frostconfig.py')
NEW.update('Developer/AppEntry/'+n for n in (
    'session_composer.py','frostcampaign.py','tree_buildings.py','tree_messages.py',
    'tree_quests.py','Native/ScenarioGroupSelector.h'))
NEW.add('Developer/AppEntry/BuildingTypes.json')
NEW.add('Developer/AppEntry/NativeAuthors.json')
NEW.add('Developer/AppEntry/MapDocuments/native_icons.c')
NEW.update('Developer/AppEntry/Native/'+n for n in ('BuildingSheet.h','CityHUD.h','BehaviorHost.m','Behaviors.a','Behaviors.h','TrainerGate.h','LICENSE-Lua.txt'))
NEW.update('Developer/AppEntry/'+n for n in ('editor_menu.py','editor_resources.py'))
ALLOWED={'Developer/AppEntry/Native/ModLoader.m','Developer/AppEntry/Native/AutoMenu.m'}|NEW | {'Core/Content.lua','Developer/AppEntry/entry_host.py'} | {'Developer/AutoDevConsole/'+n for n in ('activation.py','developer.py','Manifest.json')} | {
    'Developer/AppEntry/DeveloperR2.json','Developer/AppEntry/auto_start.py','Console/Manifest.json','Console/Support/L3b/Bundle.json','loader.lua',
    'README.txt','Tools/setup.py','Tools/frostinstall.py'} | {
    'Developer/AppEntry/'+n for n in ('Manifest.json','Native/RegisterApp.c','RegisterApp',
                                     'Native/Interface.m','menu_resources.py','frost_ui.py','menu_templates.py','mods.py','integration.py','manage.py','universal_log.py')}



RETIRED={'Install.command','Uninstall.command','Update.command','Developer/AppEntry/MapDocuments.zip'}
LOCAL={api.MODULE+'/'+name for name in (*api.LOCAL_NATIVE,api.NATIVE_RECORD)}
LOCAL_FILE=api.MODULE+'/'+api.NATIVE_RECORD
ALLOWED.update(LOCAL | {'Tools/frostarchive.py','Tools/frostconfig.py'})


B14_BASES={
    '52d235758d82a2e334637c079818559fcbfc1b4288968e74aa80ea9e514c8e55',
    '4eb40bbdf228bfe037e5961df599071a7ee8102e9596c4bcd4a7c5b8380a1bf4',
    'b7736758c117fae48a2e3e7c5562f65be823c21c10eb430571a2e74894adc409',
    '15c15f58550cce0459322239896826e2bc7f67b8a3f4dad89653c53678732d6d',
    '6b835d72dc309f6b484746ad22c8b2688aeeb2d51e6e589e94d91f620151d0df',
    '3f3fea39e1670e9fe15e92792d483a45132cffc132cc6c4c0b9d3200e482c8ff',
    'c761df8fefa6e15fc9d24a35c6c9d574cdccf780d01d1890552fd1119a73e4ff',
    '51dafd695527943c48ce29eea908df0cf6af458ea9820595658ad8c651eefc66',
    '6f367ea2d851437917e2469a38a4a9d3388d213b31e4a439e6661f730ad478e0',
    'd9108cf1bb881042a2e36643e2f2e603353b44099ba045cb95b75b70ea5fde77',
    'c5f839e7f0d3ac219a82bb8bbf36d591716a5337c5a60d5ddcce3ceac20ed7a2',
    'fa041a76107471a54e98dd32402047c8054afc873509166b646e8b47236eb798',
    'd7b78843f5351feb20cc29c9f7460b0457af2e50a01765a58cb3d27fc2df4dd6',
}


def is_source(name):
    return re.fullmatch(r'Developer/AppEntry/(MapDocuments/[a-z_]+[.]py|Native/Behaviors/[a-z0-9_]+[.](c|h|lua))',name)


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
    build=new.get('build',1)
    api.require(type(build) is int and 1<=build<=9999,'Invalid build number.')
    label=version if version=='0.6' and build==14 else version+('-b'+str(build) if build>1 else '')
    before,after=api.installed_files(old['files']),api.installed_files(new['files'])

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
        api.verify_native(paths.module)
        manage.check_helpers(paths)
        print('Already up to date · '+label)
        return
    revision=old['release']+('-b'+str(old['build']) if old.get('build',1)>1 else '')
    trusted=BASES.get(revision)==old_record['sha256']
    if revision=='0.6-b14':
        trusted=version=='0.6' and build==14 and (
            old_record['sha256']==new.get('previous') or old_record['sha256'] in B14_BASES)
    if revision=='0.6-b13':
        trusted=build>=14 and version=='0.6' and (trusted or old_record['sha256'] in LOCAL_B13)
    stable=lambda files: {n for n in files if n not in RETIRED|LOCAL and not is_source(n)}
    api.require(trusted and stable(after)==stable(set(before)|NEW) and not (RETIRED|LOCAL)&after.keys(),
                'Unsupported installed package. Nothing changed.')
    api.require(source!=fw, 'Extract the update into a separate folder.')
    journal=paths.runtime/('Update-current.json' if version=='0.6' and build==14 else 'Update-'+label+'.json')
    saved=api.read_json(journal,0o600) if os.path.lexists(journal) else None


    if saved is not None and saved.get('to')==old_record:
        saved=None
    if saved is not None:
        api.require(saved['from']==old_record and saved['to']==new_record,
                    'A different update is pending. Keep the existing files.')
    if old.get('localBuild'):
        raw=(base64.b64decode(saved['files'][LOCAL_FILE],validate=True)
             if saved and LOCAL_FILE in saved['files'] else read(fw,LOCAL_FILE)[0])
        records=api.native_records(raw,before[api.MODULE+'/Manifest.json']['sha256'])
        before[LOCAL_FILE]=dict(sha256=api.sha(raw),bytes=len(raw),mode=0o600)
        before.update({api.MODULE+'/'+n:r for n,r in records.items()})
    for name in (set(before)|set(after))-LOCAL:
        current=read(fw,name)[1]
        api.require(current==before.get(name) or (saved and current==after.get(name)),
                    'Local change or name conflict · '+name)
    with tempfile.TemporaryDirectory(dir=paths.runtime) as work:
        generated=manage.compile_native(Path(work))
    after.update({name:record for name,(_,record) in generated.items()})
    for name in LOCAL:
        current=read(fw,name)[1]
        api.require(current==before.get(name) or (saved and current==after[name]),
                    'Local build changed · '+name)
    additions=set(after)-set(before)
    removals=set(before)-set(after)
    changes={name for name in set(before)|set(after) if before.get(name)!=after.get(name)}
    api.require(all(n in ALLOWED|RETIRED or is_source(n) for n in changes),
                'Update requires a different installer.')
    originals={}
    payload={}
    for name in sorted(changes):
        item=after.get(name)
        raw,current=read(fw,name)
        data,record=generated[name] if name in generated else read(source,name) if item else (None,None)
        api.require(record==item and (item is None or api.valid_item(item)),'Update file changed · '+name)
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
    print('Updating',old['release'],'→',label,'·',len(payload),'files',flush=True)
    closed()
    validate_target(paths,support)
    try:

        for name,data in payload.items():
            if name==PACKAGE:
                api.verify_native(paths.module)
                manage.check_helpers(paths)
            current=read(fw,name)[1]
            if current==after.get(name):
                continue
            api.require(current==before.get(name),'Concurrent change · '+name)
            path=api.safe_path(fw,name)
            if name in removals:
                path.unlink()
            else:
                path.parent.mkdir(exist_ok=True)
                replace(path,data,after[name]['mode'])
        for name,item in after.items():
            api.require(read(fw,name)[1]==item,'Verification failed · '+name)
        validate_target(paths,support)
        host=api.load_r2(paths)
        host.verify_backend(fw,host.components()[-1])
    except BaseException:
        for name in reversed(payload):
            if read(fw,name)[1]!=after.get(name):
                continue
            path=api.safe_path(fw,name)
            if name in additions:
                path.unlink()
            else:
                replace(path,originals[name],before[name]['mode'])
        for name in ('MapDocuments','Native/Behaviors'):
            path=api.safe_path(paths.module,name)
            if path.is_dir() and not any(path.iterdir()) and any(
                    n.startswith(api.MODULE+'/'+name+'/') for n in additions):
                path.rmdir()
        raise
    print('Updated and verified · '+label+' · Mods and the original game backup are unchanged.')


def update(source,support,version):
    link=support/'FrostFramework'
    api.require(link.is_symlink(),'No active installation. Run python3 -I -B FrostFramework/Tools/setup.py install in the game folder.')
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
        updates=api.safe_path(fw,'updates')
        api.require(not os.path.lexists(updates) or updates.is_dir(),'Invalid updates directory.')
        apply(source,paths,support,version)
        updates.mkdir(exist_ok=True)
        maps.mkdir(exist_ok=True)
