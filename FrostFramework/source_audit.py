"""Audit the source-only macOS release and its two manifests."""
import hashlib
import json
from pathlib import PurePosixPath
import stat
import zipfile


def audit_source(path):
    def require(ok, name):
        if not ok:
            raise ValueError('Invalid source package · ' + name)
    records = {}
    prefix = 'FrostFramework/'
    app = 'Developer/AppEntry/'
    blocked = {'.zip','.7z','.rar','.tar','.gz','.dmg','.pkg','.command','.sh',
               '.a','.o','.dylib','.so','.exe','.dll','.pyc','.xz','.bz2','.tgz'}
    magic = tuple(bytes.fromhex(value) for value in (
        'feedface','feedfacf','cefaedfe','cffaedfe','cafebabe','bebafeca','cafebabf','bfbafeca',
        '377abcaf271c','52617221','1f8b','7f454c46','fd377a585a00'))
    with zipfile.ZipFile(path) as archive:
        for entry in archive.infolist():
            name = entry.filename
            p = PurePosixPath(name)
            mode = entry.external_attr >> 16
            require(name.startswith(prefix) and str(p)==name and not any(
                n.startswith('.') or n in ('__MACOSX','__pycache__') for n in p.parts)
                and '\\' not in name and p.suffix.lower() not in blocked and stat.S_ISREG(mode)
                and stat.S_IMODE(mode) in (0o600,0o644) and not entry.flag_bits & 1, name)
            raw = archive.read(entry)
            require(not raw.startswith(magic+(b'!<arch>\n',b'PK\x03\x04',b'PK\x05\x06',b'xar!',b'MZ'))
                    and raw[257:262]!=b'ustar' and raw[-512:-508]!=b'koly', name)
            rel = name[len(prefix):]
            require(rel not in records, name)
            records[rel] = dict(bytes=len(raw),mode=stat.S_IMODE(mode),sha256=hashlib.sha256(raw).hexdigest())
            if p.suffix=='.py' or rel in ('Bridge/frostcmd','Bridge/frostctl','Bridge/frostshell'):
                compile(raw, name, 'exec')
        package = json.loads(archive.read(prefix+'Tools/Package.json'))
        manifest = json.loads(archive.read(prefix+app+'Manifest.json'))
        require(package['release']=='0.6' and package['build']==14 and manifest['localBuild'] is True, 'version')
        require(package['files']=={n:r for n,r in records.items() if n!='Tools/Package.json'}, 'Package.json')
        files = {n[len(app):]:r for n,r in records.items() if n.startswith(app) and n!=app+'Manifest.json'}
        require(manifest['files']==files, 'Manifest.json')
        docs={n for n in files if n.startswith('MapDocuments/')}
        recipe={'MapDocuments/'+n for n in ('native_icons.c','map_recipe.py','native_build.py',
                'native_clock.py','native_dock.py','native_icons.py','native_instruments.py')}
        require(len(docs-recipe)==20 and all(n.endswith('.py') for n in docs-recipe)
                and (recipe<=docs if 'NativeAuthors.json' in files else not docs & recipe), 'MapDocuments')
        print('ZIP OK',len(records),'files,',len(files),'AppEntry,',sum(n.endswith('.py') for n in records),'Python')
        return {key:records[n]['sha256'] for key,n in [('package','Tools/Package.json'),('app',app+'Manifest.json')]}


if __name__=='__main__':
    import sys
    print(audit_source(sys.argv[1]))
