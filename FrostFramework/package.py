"""Write and verify framework distribution archives."""
import zipfile

RELEASE = "0.6"


def pack(folder,dest,*,relative_to_folder=False):
    base=folder if relative_to_folder else folder.parent
    with zipfile.ZipFile(dest,'x') as z:
        for p in sorted(folder.rglob('*')):
            assert not p.is_symlink() and not p.name.startswith('.')
            if p.is_dir():continue
            if p.name in ('common_001.dat','common_001.idx'):
                raise ValueError('Local data overlay in release')
            raw=p.read_bytes()
            for word in (b'/Users/',b'/Volumes/',b'djxmaicolx',b'Frostpunk-Research',b'/private/tmp',b'/private/var/folders'):
                if word in raw and not (p.name=='universal_log.py' and word==b'/Users/'):
                    raise ValueError((p,word))
            entry=zipfile.ZipInfo(p.relative_to(base).as_posix(),(2026,12,13,0,0,0))
            if (folder/'mod.dll').is_file():
                entry.create_system=3
                entry.external_attr=0o100644 << 16
            else:
                entry.external_attr=p.stat().st_mode << 16
            z.writestr(entry,raw,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(dest) as z:
        assert z.testzip() is None
        for n in z.namelist():
            assert z.read(n)==(base/n).read_bytes()
