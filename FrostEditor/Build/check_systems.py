"""Test all 149 recipes with a second owner and startup composition."""
from pathlib import Path
import base64, json, os, sys, tempfile, zipfile

code = Path(os.environ['FROSTEDITOR_CODE'])
sys.path.insert(0,str(code))
import editor_tool as tool
tool.verify('Developer/')
sys.path.append(str(tool.CODE))
import system_recipes, mods, gameplay_resources as gp, frostconfig, frostupdates

catalog = code/'Systems.json'
rows = json.loads(catalog.read_bytes())
layer = frostupdates.load(tool.ROOT)
owner='prueba_sistemas'


def make(values):
    files=system_recipes.compile_files(tool.ROOT,catalog,owner,values,frostconfig)
    decoded={k:base64.b64decode(v) for k,v in files.items()}
    manifest=dict(id=owner,name='Sistemas',author='Banco',version='1.0.0',type='bundle',
                  gameVersion='1.6.1',framework='>=0.6',dependencies=[],
                  content={k:system_recipes.sha(v) for k,v in decoded.items()})
    return dict(decoded,**{'mod.json':json.dumps(manifest).encode()})


def check(values):
    with tempfile.TemporaryDirectory() as work:
        folder=Path(work)/'Output/Mods'/owner
        files=make(values)
        for k,raw in files.items():
            dest=folder/k
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(raw)
        tool.main('zip',str(folder.parents[1]))
        packet=mods.read_archive((Path(work)/'export.zip').read_bytes())
        assert packet.name==owner and len(packet.files)==len(files)-1


def individual():
    from io import BytesIO
    for row in rows:
        stream=BytesIO()
        with zipfile.ZipFile(stream,'w',zipfile.ZIP_DEFLATED) as out:
            for k,raw in make({row['id']:row['example']}).items():
                out.writestr(owner+'/'+k,raw)
        packet=mods.read_archive(stream.getvalue())
        packages=list(mods.resolve([(packet,packet.spec)],[]))
        compiled=gp.compile_content(tool.ROOT,packages,base_updates=layer,legacy=False)
        _,report=frostupdates.compose(layer,compiled)
        assert report['configs']['splices']==1
    print('SYSTEMS_SINGLE_OK',len(rows))


if __name__=='__main__':
    check({'002':425,'003':8,'019':0})
    check({r['id']:r['example'] for r in rows})
    for bad in [{'002':60},{'003':1.5},{'199':25},{'001':1},{'019':2}]:
        try:make(bad)
        except ValueError:continue
        raise AssertionError(bad)
    individual()
