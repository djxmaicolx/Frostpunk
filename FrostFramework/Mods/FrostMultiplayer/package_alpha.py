"""Build and verify the macOS multiplayer alpha, alone and with FrostTrainer."""
from pathlib import Path
import hashlib, json, shutil, sys, tempfile, zipfile, subprocess

here=Path(__file__).resolve().parent
framework = here.parents[1]
downloads = framework.parent / 'downloads'
sys.path[:0] = [str(framework), str(framework / 'Developer/AppEntry'), str(framework.parent / 'sdk')]
from package import pack
from frost_ui_build import compile_images,bind_images
from manage import api, build_mod, mods

class Writer:
    @staticmethod
    def write_bytes(p,data):
        with p.open('xb') as f:
            f.write(data)
        p.chmod(0o600)

def main(dest):
    spec=api.read_json(here/'mod.json')
    name=f"{spec['id']}-{spec['version']}-alpha-macOS.zip"
    final=dest/name
    with tempfile.TemporaryDirectory(prefix='mp-package-') as tmp:
        root=Path(tmp).resolve()
        # Embed only the reviewed lobby in the signed library.
        src=root/'source'
        src.mkdir()
        shutil.copyfile(here/'mod.json',src/'mod.json')
        lua=(here/'Lobby.lua').read_text()
        assets,records=compile_images(root,{'create':(here/'Art/Create.png','top-left'),
                                            'join':(here/'Art/Join.png','bottom-right')})
        (src/'Mod.m').write_text(assets+'#define MP_LUA_SOURCE '+json.dumps(lua,ensure_ascii=False)+'\n#include "'+
                                 str(here/'Mod.m')+'"\n')
        build_mod(src,root/'build')
        bind_images(root/'build',records)
        folder=root/spec['id']
        folder.mkdir()
        for file in ('mod.json','mod.dylib'):
            shutil.copyfile(root/'build'/file,folder/file)
        assert lua.encode('utf-8') + b'\0' in (folder/'mod.dylib').read_bytes(), 'Lobby.lua missing from the library'
        pack(folder,root/name)
        empty=root/'standalone'
        with zipfile.ZipFile(root/name) as z:
            assert sorted(z.namelist())==[folder.name+'/mod.dylib',folder.name+'/mod.json'] and z.testzip() is None
            z.extractall(empty/'Mods')
        for case in ('standalone','combined'):
            if case=='combined':
                trainer = downloads/'FrostTrainer-1.4.0.zip'
                assert hashlib.sha256(trainer.read_bytes()).hexdigest() == 'ae8d26f03b990e7a3e054409812f1b3f4b8dbdebeb2e1dff43bca174e7567cdf'
                with zipfile.ZipFile(trainer) as t:
                    assert t.testzip() is None
                    t.extractall(empty/'Mods')
            stage=root/case/'run'
            stage.mkdir(parents=True)
            menus=[]
            plan=mods.prepare(empty,stage,Writer,spec['game_uuid'],menus)
            assert len(menus)==(2 if case=="combined" else 1) and menus[0].pixels==records,plan
            if case=="combined":
                assert menus[1]["cityHUD"]["prefix"]=="FFTR" and plan["load"][1]["version"]=="1.4.0"
            assert not plan['skipped'],plan
            expected=['FrostMultiplayer']+(['FrostTrainer'] if case=='combined' else [])
            assert [m['id'] for m in plan['load']]==expected
            assert (stage/'Mod-0.dylib').read_bytes()==(folder/'mod.dylib').read_bytes()
            print(case,plan)
        subprocess.run(['/usr/bin/lipo','-verify_arch','x86_64',folder/'mod.dylib'],check=True)
        if not final.exists():
            with final.open('xb') as f:
                f.write((root/name).read_bytes())
        assert final.read_bytes()==(root/name).read_bytes()
        print(name,api.file_record(final))

if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Assertions must be enabled.')
    if len(sys.argv) != 2:
        raise SystemExit('Usage: package_alpha.py OUTPUT_DIRECTORY')
    main(Path(sys.argv[1]).resolve(strict=True))
