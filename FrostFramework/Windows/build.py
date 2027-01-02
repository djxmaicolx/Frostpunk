"""Build the Windows x64 package from the matching macOS release and the Steam adapter."""
from pathlib import Path
import hashlib,io,json,tarfile,sys,tempfile,zipfile,subprocess
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
from package import pack, RELEASE as CORE_RELEASE

RELEASE=CORE_RELEASE
# ThirteenAG/Ultimate-ASI-Loader · v10.1.4 · Ultimate-ASI-Loader-NoPDB_x64.zip
UAL='d16e0fccf13b92c07baf41ef5b3394a085a03027f07186a1fc44085c574ca461'
LICENSE='ceca73c504e39084b0b80d2a437aea9988313d1915418d3c629c3e4a8313f5a1'


# https://www.python.org/downloads/release/python-31312/ · Windows embeddable package (64-bit)
PYTHON='76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0'
from shared_core import audit_pair, copy_core


PY_SOURCE='2a84cd31dd8d8ea8aaff75de66fc1b4b0127dd5799aa50a64ae9a313885b4593'
PY_FILES=('python313.dll','vcruntime140.dll','LICENSE.txt','libffi-8.dll','_ctypes.pyd',
          '_socket.pyd','select.pyd','pyexpat.pyd','unicodedata.pyd','_bz2.pyd','_lzma.pyd','_uuid.pyd')
OMIT={'ctypes/macholib/fetch_macholib','ctypes/macholib/fetch_macholib.bat'}


def install_python(source,target):
    assert hashlib.sha256(source.read_bytes()).hexdigest()==PYTHON
    with zipfile.ZipFile(source) as archive:
        for name in PY_FILES:
            (target/name).write_bytes(archive.read(name))
        pth=archive.read('python313._pth').replace(b'python313.zip',b'Lib')
        assert pth.splitlines()[:2]==[b'Lib',b'.']
        (target/'python313._pth').write_bytes(pth)
        with zipfile.ZipFile(io.BytesIO(archive.read('python313.zip'))) as lib:
            for name in lib.namelist():
                if name in OMIT:continue
                dest=target/'Lib'/name
                assert not Path(name).is_absolute() and '..' not in Path(name).parts
                dest.parent.mkdir(parents=True,exist_ok=True)
                dest.write_bytes(lib.read(name))


def compile_asi(source,dest):
    # Use the matching CPython headers for PyConfig.
    assert hashlib.sha256(source.read_bytes()).hexdigest()==PY_SOURCE
    with tempfile.TemporaryDirectory() as work,tarfile.open(source) as archive:
        include=Path(work)/'Include'
        for entry in archive:
            if not entry.isfile():continue
            name=Path(entry.name).relative_to('Python-3.13.12')
            if name.as_posix()=='PC/pyconfig.h.in':
                path=include/'pyconfig.h'
            elif name.parts[0]=='Include' and name.suffix=='.h':
                path=Path(work)/name
            else:continue
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(archive.extractfile(entry).read())
        plugin=Path(work)/dest.name
        subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-O2','-DNDEBUG','-s','-Wall','-Werror',
                        '-I'+str(include),'-shared','startup.c','-o',str(plugin)],cwd=HERE,check=True)
        dest.write_bytes(plugin.read_bytes())


def assemble(folder,mac,python,loader,headers):
    root=folder/'FrostFramework'
    target=root/'Runtime'
    target.mkdir(parents=True)
    install_python(python,target)
    source=hashlib.sha256(mac.read_bytes()).hexdigest()
    if source!='068a962ba162dee115e1f4cffacfe66cf480c9a595586283bdc8af0bd2bb4978':
        raise ValueError('Expected the matching FrostFramework 0.6 macOS ZIP.')
    with zipfile.ZipFile(mac) as archive:
        package=json.loads(archive.read('FrostFramework/Tools/Package.json'))
        assert package['release']==CORE_RELEASE and package['build']==14
    copy_core(mac,root)
    assert '[FFBOOT] FrostFramework '+RELEASE+'"' in (root/'loader.lua').read_text()
    (target/'release.py').write_text('RELEASE='+repr(RELEASE)+'\n')
    sdk=HERE.parents[1]/'sdk/Behaviors'
    with tempfile.TemporaryDirectory() as objects:
        dll=Path(objects)/'Behaviors.dll'
        subprocess.run([sys.executable,'-IB',sdk/'build.py','plugin',dll],check=True)
        (target/'Behaviors.dll').write_bytes(dll.read_bytes())
    (root/'ModAPI.h').write_bytes((HERE/'ModAPI.h').read_bytes())
    for name in ('city_windows.py','runtime.py','bridge_windows.py','panel_host.py','platform_windows.py','Steam20303936.json','BuildingWindows.json','selector_windows.py'):
        (target/name).write_bytes((HERE/name).read_bytes())
    (target/'panel_server.py').write_bytes((HERE/'Utilities/panel_server.py').read_bytes())
    with tempfile.TemporaryDirectory() as work:
        dll=Path(work)/'ScenarioGroups.dll'
        subprocess.run(['zig','cc','-target','x86_64-windows-gnu','-O2','-s','-Wall','-Werror',
                        '-shared','selector_windows.c','-luser32','-o',str(dll)],cwd=HERE,check=True)
        (target/dll.name).write_bytes(dll.read_bytes())
    (root/'LEEME.txt').write_bytes((HERE/'LEEME.txt').read_bytes().replace(b'@RELEASE@',RELEASE.encode()))
    assert hashlib.sha256(loader.read_bytes()).hexdigest()==UAL
    with zipfile.ZipFile(loader) as archive:
        (folder/'dinput8.dll').write_bytes(archive.read('dinput8.dll'))
    (folder/'dinput8.ini').write_bytes((HERE/'dinput8.ini').read_bytes())
    license_text=(HERE/'LICENSE-UAL.txt').read_bytes()
    assert hashlib.sha256(license_text).hexdigest()==LICENSE
    (root/'LICENSE-UAL.txt').write_bytes(license_text)
    assert RELEASE in (target/'release.py').read_text() and RELEASE in (root/'LEEME.txt').read_text()
    compile_asi(headers,root/'FrostFramework.asi')
    manifest={p.relative_to(folder).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
              for p in sorted(folder.rglob('*')) if p.is_file()}
    (root/'Package.json').write_text(json.dumps(dict(release=RELEASE,build=package['build'],core_build=package['build'],core_source=source,panel_api=1,files=manifest),indent=2)+'\n')
    return folder


if __name__=='__main__':
    if not __debug__:raise SystemExit('Run the packager without -O to validate its inputs.')
    sys.path.insert(0,str(HERE))
    from check_update import audit
    mac,python,loader,headers,out=map(Path,sys.argv[1:])
    dest=out/('FrostFramework-'+RELEASE+'-Windows.zip')
    with tempfile.TemporaryDirectory() as work:
        pack(assemble(Path(work),mac,python,loader,headers),dest,relative_to_folder=True)
    audit(dest)
    audit_pair(mac,dest)
    expected = 'a2fd870209061c6ed6a77755fa7ecdb44df624f11a88cd979a2b3772522c9647'
    if hashlib.sha256(dest.read_bytes()).hexdigest() != expected:
        raise ValueError('Windows ZIP differs from the reference release.')
    print(dest,hashlib.sha256(dest.read_bytes()).hexdigest())
