"""Compare the PE files with upstream packages and check dynamic symbols."""
from pathlib import Path
import hashlib,io,json,re,subprocess,sys,tempfile,zipfile

package,python,loader=map(Path,sys.argv[1:])
sha=lambda raw:hashlib.sha256(raw).hexdigest()
with zipfile.ZipFile(package) as z,zipfile.ZipFile(python) as cp,zipfile.ZipFile(loader) as ual:
    assert z.read('dinput8.dll')==ual.read('dinput8.dll')
    assert sha(z.read('dinput8.dll'))=='badc560e509eb3dc416b9c0aa9d17541ab297fb38d2fdfae52d9699d8c8aed1b'
    root='FrostFramework/Runtime/'
    with zipfile.ZipFile(io.BytesIO(cp.read('python313.zip'))) as lib:
        expected=set(lib.namelist())-{'ctypes/macholib/fetch_macholib','ctypes/macholib/fetch_macholib.bat'}
        assert {n.removeprefix(root+'Lib/') for n in z.namelist() if n.startswith(root+'Lib/')}==expected
        for n in expected:assert lib.read(n)==z.read(root+'Lib/'+n)
    assert z.read(root+'python313._pth')==cp.read('python313._pth').replace(b'python313.zip',b'Lib')
    files=json.loads(z.read('FrostFramework/Package.json'))['files']
    reports={}
    binaries=[name for name in z.namelist() if name.endswith(('.dll','.pyd','.asi'))]
    with tempfile.TemporaryDirectory() as work:
        for name in binaries:
            path=Path(work)/Path(name).name
            raw=z.read(name)
            assert sha(raw)==files[name]
            if name.startswith(root) and path.name!='Behaviors.dll':
                assert raw==cp.read(path.name)
            path.write_bytes(raw)
            report=subprocess.check_output(['xcrun','llvm-objdump','-p',path],text=True)
            assert 'coff-x86-64' in report
            reports[path.name]=report
            print(files[name],name,sep='  ')
    report=reports['FrostFramework.asi']
    asi=z.read('FrostFramework/FrostFramework.asi')
    for symbol in ('InitializeASI','LoadLibraryExW','GetProcAddress','GetCurrentProcessId'):
        assert symbol in report
    for symbol in ('CreateProcess','TerminateProcess','ShellExecute','WinExec','python.exe','.cmd','python313.dll'):
        assert symbol.lower() not in report.lower()
    for word in ('python.exe','.cmd','powershell.exe','cmd.exe','rundll32.exe','wscript.exe'):
        for codec in ('ascii','utf-16le'):assert word.encode(codec) not in asi.lower()
    assert 'python313.dll'.encode('utf-16le') in asi
    symbols=set(re.findall(rb'\bPy[A-Za-z0-9_]+\x00',asi))
    assert len(symbols)>=18
    for symbol in symbols:assert symbol[:-1].decode() in reports['python313.dll'],symbol
    for name,report in reports.items():
        for dll in re.findall(r'DLL Name: (\S+)',report):
            if dll.lower() in {n.lower() for n in cp.namelist()}:
                assert dll.lower() in {n.lower() for n in reports}
    print(len(binaries),'PE x64 ·',len(symbols),'CPython symbols ·',len(expected),'original library files',file=sys.stderr)
