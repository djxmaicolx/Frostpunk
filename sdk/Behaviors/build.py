"""Build the behavior VM for the macOS and Windows releases."""
import hashlib
from pathlib import Path
import os, subprocess, sys, tarfile, tempfile

ROOT=Path(__file__).resolve().parent
DIGEST='4f18ddae154e793e46eeab727c59ef1c0c0c2b744e7b94219710d76f530629ae'


def runtime_bundle(kind):
    filename = 'runtime_editor_039.lua' if kind == 'windows' else 'runtime.lua'
    runtime = (ROOT / filename).read_bytes()
    if kind == 'windows':
        # The Windows 0.39.0 editor still limits each graph to 256 nodes.
        marker = b"    local nodes=list(b.nodes or {})\n"
        limit = b"    assert(#nodes<=256,'node count')\n"
        if runtime.count(marker) != 1 or limit in runtime:
            raise ValueError('Unexpected behavior graph validation code')
        runtime = runtime.replace(marker, marker + limit)
    return (ROOT / 'json.lua').read_bytes() + b'\n' + runtime


def build(kind, output):
    archive=ROOT/'lua-5.4.8.tar.gz'
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=DIGEST:
        raise ValueError('Lua source mismatch')
    dest=Path(output).resolve()
    with tempfile.TemporaryDirectory() as work:
        tmp=Path(work)
        with tarfile.open(archive) as source:
            for file in source:
                name=Path(file.name)
                if file.isfile() and name.parent.as_posix()=='lua-5.4.8/src' and name.suffix in ('.h','.c'):
                    (tmp/name.name).write_bytes(source.extractfile(file).read())
        bundle=runtime_bundle(kind)
        (tmp/'runtime.h').write_text('static const unsigned char code[]={'+','.join(map(str,bundle))+'};\n')
        for src in [ROOT/'host.c',ROOT.parents[1]/'FrostFramework/Developer/AppEntry/Native/Behaviors.h']:
            (tmp/src.name).write_bytes(src.read_bytes())
        skip='lua luac linit liolib loadlib loslib lcorolib'.split()
        files=sorted(p.name for p in tmp.glob('*.c') if p.stem not in skip)
        flags=['-O2','-fvisibility=hidden','-DNDEBUG','-std=c11']
        if kind in ('plugin','fixture'):
            win=ROOT.parents[1]/'FrostFramework/Windows'
            cmd=['zig','cc','-target','x86_64-windows-gnu','-s','-DFF_WINDOWS_UI','-I.', '-I'+str(win),
                 '-luser32','-lgdi32','-lbcrypt','-shared',win/'behavior_windows.c']
            if kind=='fixture':cmd.append('-DFF_TEST_CLOCK')
        elif kind=='windows':
            cmd=['zig','cc','-target','x86_64-windows-gnu','-s','-DFF_LAB']
        elif kind=='mac':
            cmd=['/usr/bin/clang','-arch','x86_64','-mmacosx-version-min=10.13','-c']
        elif kind=='editor':
            # Use the same bounded context for the editor test city and the game adapter.
            flags.remove('-fvisibility=hidden')
            cmd=['/usr/bin/clang','-arch','arm64','-dynamiclib','-mmacosx-version-min=14.0',
                 '-install_name','@rpath/BehaviorCity.dylib']
            for name in ('FFBehaviorOpen','FFBehaviorStep','FFBehaviorClose'):
                cmd.extend(['-Xlinker','-exported_symbol','-Xlinker','_'+name])
        elif kind in ('lab','intel'):
            cmd=['/usr/bin/clang','-arch','arm64' if kind=='lab' else 'x86_64','-DFF_LAB','-mmacosx-version-min=11.0']
        else:
            raise ValueError(kind)
        subprocess.run(cmd+flags+files+([] if kind=='mac' else ['-o',dest]),cwd=tmp,check=True)
        if kind=='mac':
            subprocess.run(['/usr/bin/libtool','-static','-o',dest,*sorted(tmp.glob('*.o'))],
                           cwd=tmp,check=True,env=dict(os.environ,ZERO_AR_DATE='1'))
if __name__=='__main__':
    build(*sys.argv[1:])
