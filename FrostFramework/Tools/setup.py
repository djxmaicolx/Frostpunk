'Install FrostFramework in the chosen game folder.'
from pathlib import Path
import os
import stat
import subprocess
import sys
import uuid

TOOLS = Path(__file__).resolve().parent
FW = TOOLS.parent
GAME = FW.parent
SUPPORT = Path.home()/'Library/Application Support/11bitstudios/Frostpunk'
sys.path[:0]=[str(TOOLS),str(FW/'Developer/AppEntry')]
import frostinstall as vfs
import integration as api
import manage
import universal_log as log


def check_package():
    manifest = api.read_json(TOOLS/'Package.json')
    api.require(manifest['version']==api.VERSION and manifest.get('localBuild') is True,'Incompatible package.')
    modes = []
    api.require(api.BRIDGE_COMMANDS <= manifest['files'].keys(), 'Missing bridge commands.')
    for rel, item in manifest['files'].items():
        api.require(api.valid_item(item) and item['mode'] in (0o600,0o644), 'Invalid package permissions.')
        path=api.safe_path(FW,rel)
        raw=api.file_record(path)
        api.require(raw['sha256']==item['sha256'] and path.stat().st_nlink==1 and
                    path.stat().st_uid==os.geteuid(), 'Package file mismatch · '+rel)
        if raw['mode']!=item['mode'] and not (rel in api.BRIDGE_COMMANDS and raw['mode']==0o755):
            modes.append((path,item['mode']))
    for path,mode in modes:
        path.chmod(mode)
    app = api.module_manifest(package_only=True)
    api.require(app.get('localBuild') and app['files']=={
        name[len(api.MODULE)+1:]:item for name,item in manifest['files'].items()
        if name.startswith(api.MODULE+'/') and name!=api.MODULE+'/Manifest.json'},
        'AppEntry inventory mismatch.')
    api.verify_r2(FW)


def private(folder):
    folder.mkdir(mode=0o700,exist_ok=True)
    s=folder.lstat()
    api.require(folder.resolve()==folder and stat.S_ISDIR(s.st_mode) and
                stat.S_IMODE(s.st_mode)==0o700 and s.st_uid==os.geteuid(),
                'Invalid installation directory · '+str(folder))


def say(text):
    print(text,flush=True)
    log.event(FW,'Installation',text)


def setup(action):
    api.require(sys.platform=='darwin' and os.geteuid()!=0 and sys.version_info>=(3,9),
                'Requires macOS, Apple Command Line Tools and Python 3.9 or later. Run without sudo.')
    if action in ('install','update'):
        manage.require_toolchain()
    if action=='update':
        import update
        check_package()
        update.update(FW,SUPPORT,'0.6')
        return
    api.require(FW.name=='FrostFramework','Keep the folder name FrostFramework.')
    if action=='remove' and not (GAME/'Frostpunk.app').exists():
        paths=api.Paths(GAME,GAME/'Frostpunk.app',FW,FW/api.MODULE,FW/api.RUNTIME,GAME/'Frostpunk.app'/api.INFO)
    else:
        paths=api.paths_for_game(GAME)
    api.require(paths.module==manage.HERE,'Place the FrostFramework folder next to Frostpunk.app before running the installer.')
    manage.game_closed()
    if action=='install':
        check_package()
        api.require((SUPPORT/'config.bin').is_file(),
                    'Open Frostpunk once, reach the main menu, quit the game and run python3 -I -B FrostFramework/Tools/setup.py install again.')
    for d in ('Runtime','Runtime/Developer','Runtime/Developer/AutoDevConsole',api.RUNTIME):
        private(FW/d)
    with manage.lock(FW/'Runtime/Developer/AutoDevConsole/session.lock'), manage.lock(paths.runtime/'install.lock'):
        manage.game_closed()
        app_state=paths.runtime/'InstallState.json'
        repo_state=FW/'Runtime/InstallState.json'
        if action=='remove':
            with manage.lock(paths.runtime/'launch.lock'):
                import gameplay_resources
                gameplay_resources.recover(FW)
                if (FW/"Runtime/MenuResources.json").exists():
                    import menu_resources
                    menu_resources.sync(FW,[])
                if app_state.exists():
                    state=api.read_json(app_state,0o600)
                    if state['status'] not in ('REMOVED','ROLLED_BACK'):
                        manage.verify_registration_helper(paths.module)
                    manage.restore(paths,state)
                if repo_state.exists():
                    vfs.uninstall(FW,paths.app,SUPPORT)
            say('Uninstall complete. You can now remove the FrostFramework folder.')
            return
        api.require(action=='install','Unknown action.')
        api.safe_path(FW,'Repository').mkdir(mode=0o700,exist_ok=True)
        api.safe_path(FW,'Maps').mkdir(exist_ok=True)
        api.safe_path(FW,'updates').mkdir(exist_ok=True)
        old=api.read_json(app_state,0o600) if os.path.lexists(app_state) else None
        manage.prepare_native(paths)
        for name in api.BRIDGE_COMMANDS:
            api.safe_path(FW,name).chmod(0o755)
        retired=sum(1 for p in (paths.runtime/'Transactions').glob('*/Retired-*/Frostpunk.app')
                    if p.resolve()==p and p.is_dir())
        if retired:
            say(f'Previous app copies retained for review · {retired}. Keep the original backup.')
        if old is None or old['status'] in ('ROLLED_BACK','REMOVED','REGISTRATION_PENDING'):
            say('Checking helper signatures and permissions before copying any game files…')
            manage.check_helpers(paths)
        if old and old['status']=='REGISTRATION_PENDING':
            with manage.lock(paths.runtime/'launch.lock'):
                say('Resuming registration with the existing backup. No new game copy.')
                vfs.verify_pending(FW,paths.app,SUPPORT,api.read_json(repo_state,0o600))
                manage.resume_registration(paths,old)
            say('FrostFramework 0.6 installed and verified.')
        elif old and old['status']=='INSTALLED':
            api.load_installed(paths.module)
            api.require(repo_state.is_file(),'Missing Repository record.')
            vfs.verify_overlay(FW/'Repository')
            say('FrostFramework is already installed.')
        else:
            api.require(not repo_state.exists(),'Previous installation detected. Run python3 -I -B FrostFramework/Tools/setup.py remove first.')
            if old is not None:
                api.require(old['status'] in ('ROLLED_BACK','REMOVED'),'Run python3 -I -B FrostFramework/Tools/setup.py remove to recover.')
                folder,backup=manage.transaction_paths(paths,old)
                api.require(not os.path.lexists(backup),'Original backup still present. Files preserved.')
                manage.require_tree(paths.app,api.read_json(folder/'OriginalManifest.json'))
                app_state.rename(folder/('RetiredState-'+uuid.uuid4().hex+'.json'))
            for name in ('Entries','Failures'):
                private(paths.runtime/name)
            api.safe_path(FW,'Mods').mkdir(exist_ok=True)
            api.safe_path(FW,'Bridge/.frostcmd.lock').touch(mode=0o600,exist_ok=True)
            say('Installing FrostFramework 0.6 with Lua, FrostShell, console and mod support…')
            try:
                vfs.install(FW,paths.app,SUPPORT)
                manage.install(paths,resumable=True)
            except BaseException:
                status=api.read_json(app_state,0o600)['status'] if app_state.exists() else None
                if status=='REGISTRATION_PENDING':
                    say('Registration pending. Keep the game closed and retry python3 -I -B FrostFramework/Tools/setup.py install in the game folder. Use remove to restore the original.')
                if repo_state.is_file() and status in (None,'ROLLED_BACK'):
                    vfs.uninstall(FW,paths.app,SUPPORT,rollback=True)
                raise
            say('FrostFramework 0.6 installed and verified.')
        say('Open Frostpunk.app to play. See FrostFramework/Logs/FrostFramework.log for details.')


if __name__=='__main__':
    try:
        setup(*sys.argv[1:])
    except (OSError,ValueError,TypeError,RuntimeError,KeyError,EOFError,subprocess.SubprocessError) as error:
        log.event(FW,'Installation',str(error),'ERROR')
        print('FrostFramework ·',error,file=sys.stderr)
        sys.exit(2)
