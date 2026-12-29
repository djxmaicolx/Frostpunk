"""Verify the ZIP and two consecutive upgrades on a temporary installation."""
from pathlib import Path
import hashlib,io,json,sys,tempfile,zipfile

MANIFEST='FrostFramework/Package.json'
BANNED=set('.exe .cmd .bat .ps1 .vbs .msi .sh .command .zip .7z .rar .tar .gz .xz .bz2 .tgz .cab'.split())
USER={'mods','maps','updates','active','behaviors','frostframework.log','session.lock','retirar.txt'}
MAGIC=(b'PK\x03\x04',b'PK\x05\x06',b'7z\xbc\xaf\x27\x1c',b'Rar!\x1a\x07',b'\x1f\x8b',b'\xfd7zXZ\0',b'BZh')
sha=lambda raw:hashlib.sha256(raw).hexdigest()


def audit(package):
    with zipfile.ZipFile(package) as z:
        names=z.namelist()
        assert z.testzip() is None and len(set(n.casefold() for n in names))==len(names)
        assert {n.split('/')[0] for n in names}=={'dinput8.dll','dinput8.ini','FrostFramework'}
        files=json.loads(z.read(MANIFEST))['files']
        assert set(files)==set(names)-{MANIFEST}
        assert b'DontLoadFromDllMain=1' in z.read('dinput8.ini').splitlines()
        for name in names:
            parts=name.casefold().split('/')
            assert not set(parts)&{'','..','.','__macosx','.ds_store'} and not any(p.startswith('._') for p in parts)
            assert not set('\\:').intersection(name) and not Path(name).suffix.lower() in BANNED,name
            assert len(parts)==1 or parts[1] not in USER,name
            info=z.getinfo(name)
            assert not info.flag_bits&1 and info.compress_type in (0,8)
            raw=z.read(name)
            assert not raw.startswith(MAGIC) and raw[257:262]!=b'ustar',name
            if name!=MANIFEST:assert sha(raw)==files[name],name
            if name.endswith('.py'):compile(raw,name,'exec')
        print(len(names),'files ·',len(files),'SHA-256 · 0 forbidden entries · manifest',sha(z.read(MANIFEST)))
        return files


def overwrite(package):
    files=audit(package)
    with tempfile.TemporaryDirectory() as work,zipfile.ZipFile(package) as z:
        game=Path(work)
        home=game/'FrostFramework'
        for name in ('Mods/Enabled.json','Maps/test','updates/test/update.json','FrostFramework.log',
                     'Active/Session.json','Behaviors/latest.json','session.lock'):
            path=home/name
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(b'local')
        keep={p:(p.read_bytes(),p.stat().st_mtime_ns) for p in home.rglob('*') if p.is_file()}
        (home/'LEEME.txt').write_bytes(b'previous')
        for _ in range(2):
            z.extractall(game)
            assert all((p.read_bytes(),p.stat().st_mtime_ns)==v for p,v in keep.items())
            assert all(sha((game/k).read_bytes())==v for k,v in files.items())
            assert (game/MANIFEST).read_bytes()==z.read(MANIFEST)
        print('Two upgrades preserved user data and logs')


if __name__=='__main__':overwrite(Path(sys.argv[1]))
