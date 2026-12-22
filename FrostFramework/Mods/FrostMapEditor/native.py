"""Compilar el mod con AppEntry del perfil de prueba y sus dos escenas privadas."""
import json
from pathlib import Path
import shutil
import subprocess

from menu import menu_spec, sync_menu

HERE = Path(__file__).resolve().parent
ID = 'FrostMapEditor'
VERSION = '0.4.0'
UUID = '381A9DB7-5849-39B1-85BC-208861544E41'


class Writer:
    @staticmethod
    def write_bytes(p, data):
        with p.open('xb') as f:
            f.write(data)
        p.chmod(0o600)


def compile_module(work, report, files, title):
    import manage
    import mods
    import integration as api

    spec = dict(id=ID, version=VERSION, api=1, game_uuid=UUID, mainMenu=menu_spec(title))
    folder = work/'compile'
    folder.mkdir()
    (folder/'mod.json').write_text(json.dumps(spec, ensure_ascii=False))
    args = dict(ME_CUSTOM_SOURCE=str(report['customSource']), ME_STORY=json.dumps(report['story'],ensure_ascii=False,separators=(',',':')),
                ME_BANK=report['bank']['path'],ME_BANK_DAT=report['bank']['dat'],ME_BANK_IDX=report['bank']['idx'],
                ME_NATIVE_BUILD=json.dumps(report['bar'],separators=(',',':')),ME_PLAYS=json.dumps(report['plays']), ME_CATALOG=json.dumps(report['buildings'],ensure_ascii=False),
                ME_BLANK_ROUTE=report['new']['route'], ME_CUSTOM_ROUTE=report['custom']['route'],
                ME_IDX=api.sha(files['scenes_001.idx']), ME_DAT=api.sha(files['scenes_001.dat']),
                ME_CUSTOM_TITLE=title, ME_OBJECTS=json.dumps(report['catalog'],separators=(',',':')),
                ME_INITIAL=json.dumps(report['initial'],separators=(',',':')),
                ME_NEW_TERRAIN=report['primary']['guid'],ME_NEW_STEM=report['primary']['stem'],
                ME_CUSTOM_TERRAIN=report['ground']['guid'],ME_CUSTOM_STEM=report['ground']['stem'])
    (folder/'Mod.m').write_text(''.join(f'#define {k} {json.dumps(v,ensure_ascii=False)}\n'
                                        for k,v in args.items()) + '#include "' + str(HERE/'Mod.m') + '"\n')
    dest = work/'build'
    try:
        manage.build_mod(folder, dest)
    except (RuntimeError,subprocess.CalledProcessError):
        for log in (dest/'Build').glob('*.stderr.txt'):
            print(log.read_text(errors='replace')[-3500:])
        raise
    subprocess.run(['/usr/bin/lipo','-verify_arch','x86_64',dest/'mod.dylib'], check=True)
    return dest


def staged(work, report, files):
    import mods
    dest=compile_module(work,report,files,report['title'][:64])
    spec, _, _=mods.package(dest,UUID)
    folder=work/ID
    (folder/'Native').mkdir(parents=True)
    shutil.copyfile(dest/'mod.dylib',folder/mods.NATIVE)
    content={mods.NATIVE:spec.pop('sha256')}
    spec.update(name='Editor de mapas',type='bundle',framework='>=0.6',
                dependencies=[],gameVersion='1.6.1',content=content)
    (folder/'mod.json').write_text(json.dumps(spec,ensure_ascii=False))
    return [(folder,spec)]


def build(fw,report,files,title):
    import integration as api
    import mods
    dest=compile_module(fw.parent,report,files,title)
    package = fw/'Mods'/ID
    package.mkdir()
    for name in ('mod.json', 'mod.dylib'):
        shutil.copyfile(dest/name, package/name)
    run = fw.parent/'run'
    run.mkdir(mode=0o700)
    menus = []
    plan = mods.prepare(fw, run, Writer, UUID, menus)
    api.require(not plan['skipped'] and [m['id'] for m in plan['load']] == [ID]
                and len(menus)==1 and menus[0]['prefix']=='FFME', 'EDITOR_MOD_ADMISSION')
    api.require(sync_menu(fw, menus)=='PREPARED', 'EDITOR_MENU')
    return package
