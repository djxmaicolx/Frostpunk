"""Run only in the temporary copy of the startup test."""
import ast
import importlib

def check_imports():
    code=HOME/'Runtime'
    assert sys.version_info[:3]==(3,13,12)
    assert sys.flags.isolated and sys.flags.utf8_mode and sys.flags.dont_write_bytecode
    assert sys.flags.no_site and [Path(p).resolve() for p in sys.path]==[code/'Lib',code]
    paths=sorted(code.glob('*.py'))
    modules=set()
    for path in paths:
        raw=path.read_bytes()
        compile(raw,str(path),'exec')
        for node in ast.walk(ast.parse(raw)):
            if isinstance(node,ast.Import):
                modules.update(alias.name for alias in node.names)
            elif isinstance(node,ast.ImportFrom):
                modules.add(node.module)
                source=__import__(node.module,fromlist=[a.name for a in node.names])
                for alias in node.names:assert hasattr(source,alias.name),(node.module,alias.name)
        importlib.import_module(path.stem)
    for name in sorted(modules):importlib.import_module(name)
    import frostconfig
    for key in frostconfig._F4_CODEC_SPECS:assert frostconfig.get_f4_codec(*key),key
    loaded=sorted(n for n,v in sys.modules.items() if str(getattr(v,'__file__','')).endswith('.pyd'))
    log(f'IMPORT OK · {len(paths)} files · {len(modules)} imports · {loaded}')

check_imports()
