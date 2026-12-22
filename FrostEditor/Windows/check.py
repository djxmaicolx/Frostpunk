"""Ensayo sobre una distribución extraída. Solo escribe ejemplos nuevos en el destino temporal."""
import copy,hashlib,io,json,sys,zipfile
from pathlib import Path

folder,game,project,output=map(lambda v:Path(v).resolve(),sys.argv[1:5])
sys.path.insert(0,str(folder/'Runtime'))
import editor

for name,digest in json.loads((folder/'Package.json').read_bytes())['files'].items():
    assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest,name
if len(sys.argv)>5 and sys.argv[5]!='--matrix':editor.LAB=Path(sys.argv[5]).resolve()
app=editor.Editor(game)
output.mkdir()
data=app.catalog
trees=json.loads(app.trees())
assert len(trees['campaigns'])==6 and len(trees['catalog']['law'])==112 and len(trees['catalog']['tech'])==176
assert len(trees['catalog']['event'])==1510 and not editor.WINDOWS_EVENTS.intersection(x['id'] for x in trees['catalog']['event'])
print('Tablas de Steam:',{k:len(v) for k,v in trees['catalog'].items()})
assert len(data['types'])==100 and sum(len(v['points']) for v in data['maps'].values())==4978
assert sum(len(v['fields']) for v in data['objects'].values())==406


def reject(fn,arg):
    try:fn(arg)
    except (KeyError,ValueError,RuntimeError):return
    raise AssertionError('Se admitió una entrada incompatible')


files={project.name+'/'+p.relative_to(project).as_posix():p.read_bytes() for p in project.rglob('*.json')}
state=app.open(editor.pack(files))
assert app.open(editor.pack({**files,'__MACOSX/._Manifest.json':b'ignored'}))==state
assert app.open(app.project(state))==state
assert app.export(state)==app.export(state)
files[project.name+'/'+editor.EDITOR]+=b' '
reject(app.open,editor.pack(files))
reject(app.open,editor.pack({'../Manifest.json':b'{}'}))
logic=json.loads(state['extras']['behaviors'])
frame=dict(minutes=0,city='13c36b98',entities=[],coal=100,paused=False)
out=editor.simulate(dict(behavior=logic,frames=[frame,dict(frame,minutes=15)]))
assert len(out['log'])==2 and not out['log'][-1]['errors']
reject(editor.simulate,dict(behavior=dict(logic,script='if true then'),frames=[]))
mod=state['project']['mods'].pop('red_electrica')
state['project']['mods']['banco_norte']=mod
extra=state['extras']
extra.update(name='Banco del norte',author='Banco')
mod['changes']['6373a47b5aae7aad2d40767fbe2a88e2.construction.wood']=dict(before=10,after=5)
base='a7377de655c61d9b3745e66c0f2ec651'
extra['types']=[dict(base=base,id='c01dbace'*4,asset='',title='Casa del norte',description='Casa de prueba',costs=data['types'][base]['costs'])]
state['scene']['scene']='5c086a66'
city=data['maps']['5c086a66']
state['scene']['sha']=city['sha']
guid='0a7404fed5fc8db0ca4e9fff8295c583'
state['scene']['moves'][guid]=dict(before=city['points'][guid]['pos'],after=[-75,-25])
assert app.open(app.project(state))==state
bad=copy.deepcopy(state)
bad['project']['mods']['con']=bad['project']['mods'].pop('banco_norte')
reject(app.export,bad)
bad=copy.deepcopy(state)
bad['scene']['moves'][guid]['before']=[0,0]
reject(app.export,bad)
bad=copy.deepcopy(state)
bad['extras']['types'][0]['asset']='modelo'
reject(app.export,bad)
bad=copy.deepcopy(state)
bad['extras']['typeLogic']={}
reject(app.project,bad)
bad=copy.deepcopy(state)
bad['extras']['trees']=json.dumps({'schema':'FrostTrees/1','changes':[dict(id=next(iter(editor.WINDOWS_EVENTS)))]})
reject(app.export,bad)
with zipfile.ZipFile(io.BytesIO(app.project(state))) as z:z.extractall(output)
(output/'banco_norte.zip').write_bytes(app.export(state))
if '--matrix' in sys.argv[5:]:
    rows=[dict(id=editor.sha((k+(s or '')).encode())[:32],base=k,title='Ensayo',description='Banco',asset='',
               costs=v['costs'],**({'scenario':s} if s else {}))
          for k,v in data['types'].items() for s in [None,*v['scenarios']]]
    assert len(rows)==112
    for i in range(0,len(rows),16):
        sample=copy.deepcopy(state)
        del sample['extras']['behaviors']
        sample['extras']['types']=rows[i:i+16]
        (output/f'types{i}.zip').write_bytes(app.export(sample))
del extra['types']
state['scene']['moves']={}
extra['trees']=json.dumps(dict(schema='FrostTrees/1',changes=[dict(type='law',id='bc488c39c99517b38f4755d3645b289f',set=dict(hope=.1))]))
items=[dict(id=k,text='CARGAR' if k=='LOADGAME_BUTTON' else '',visible=k not in ('CONTINUE_BUTTON','CUSTOM_SCENARIO_BUTTON')) for k in data['buttons']]
extra.update(exportMenu=True,menu=json.dumps(dict(schema='FrostMenu/1',items=items,x=638,y=369,scale=95,gap=2)))
(output/'banco_menu.zip').write_bytes(app.export(state))
print('FrostEditor · proyecto, ZIP, mapa, tipos, menú, ley, economía, VM y negativos OK')