"""Banco por proceso. También admite el ejecutable x64 bajo CrossOver."""
import copy,json,sys,subprocess
from pathlib import Path
ROOT=Path(__file__).parent
command=sys.argv[1:]
def run(mods,frames,*,errors=False):
    request=dict(mods=[dict(id=k,behavior=v) for k,v in mods.items()],frames=frames)
    p=subprocess.run(command,input=json.dumps(request,ensure_ascii=False).encode(),capture_output=True,timeout=10,check=True)
    data=json.loads(p.stdout)
    if errors:
        assert data['errors'],data
        return data
    assert not data['errors'],data
    for result in data['results']:
        assert not result['errors'],result
    return data['results']
def frame(minutes,action=None,ids='ab',**kw):
    d=dict(minutes=minutes,city='test',entities=[dict(id=i,template=acc['template']) for i in ids],coal=50,canSpend=True)
    if action:d['action']=dict(mod='tank',id='a',event=action)
    return dict(d,**kw)
def record(result):return result['state']['mods']['tank']
def entity(result,key='a'):return record(result)['entities'][key]['e']
acc=json.loads((ROOT/'Accumulator.json').read_text())
grid=json.loads((ROOT/'Grid.json').read_text())
mods={'tank':acc,'grid':grid}
r=run(mods,[frame(0,'toggle'),frame(0),frame(5),frame(40),frame(40,'release'),frame(40),frame(70),frame(99),frame(100)])
assert entity(r[1])['pressure']==0 and r[1]['spend']==0 and entity(r[2])['pressure']==10
assert r[3]['spend']==7 and entity(r[3])['mode']=='Sobrepresión' and entity(r[3],'b')['pressure']==0
assert entity(r[4])['pressure']==40 and record(r[4])['resources']['steam']==40
assert r[5]['state']['mods']['grid']['resources']['power']==14
assert entity(r[6])['mode']=='Emergencia' and entity(r[7])['mode']=='Emergencia'
assert entity(r[8])['mode']=='Inactivo' and entity(r[8])['failures']==1
assert record(r[8])['city']['installed']==2
reloaded=run(mods,[frame(40,restore=r[4]['state']),frame(45),frame(50,ids='b')])
assert entity(reloaded[0])==entity(r[4]) and entity(reloaded[1])['pressure']==50
assert record(reloaded[2])['city']['installed']==1 and list(record(reloaded[2])['entities'])==['b']
for stride in (1,2,5,10,20,40):
    rows=run(mods,[frame(0,'toggle')]+[frame(n) for n in range(stride,41,stride)])
    assert rows[-1]['state']==r[3]['state'] and sum(x['spend'] for x in rows)==8
assert entity(run(mods,[frame(0,'toggle'),frame(5,coal=0)])[-1])['pressure']==0
assert entity(run(mods,[frame(0,'toggle'),frame(5,canSpend=False)])[-1])['pressure']==0
up=dict(acc,version=2,script='if event=="migrate" then e.from=data end')
assert entity(run({'tank':up},[frame(41,restore=r[4]['state'])])[0])['from']==1
run(mods,[frame(1,restore=r[3]['state'])],errors=True)
run(mods,[frame(40,city='other',restore=r[3]['state'])],errors=True)
for source in ['while true do end','e.self=e','return os.execute("unexpected")','e.v=0/0','e.v=function()end','api.emit("self")','local a="a" while true do a=a..a end']:
    broken=dict(grid,script='api.spend(1) '+source)
    doc=dict(mods=[dict(id='bad',behavior=broken),dict(id='ok',behavior=grid)],frames=[frame(0),frame(15)])
    proc=subprocess.run(command,input=json.dumps(doc).encode(),capture_output=True,timeout=10,check=True)
    results=json.loads(proc.stdout)['results']
    assert all(x['errors'] and not x['spend'] for x in results) and results[-1]['state']['mods']['ok']['resources']['power']==2,results
for bad in [dict(grid,script='if'),dict(grid,nodes=[dict(op='on',event='tick',id='x',next='gone')]),dict(grid,interval=0)]:
    run({'bad':bad},[],errors=True)
virtual=dict(grid,script="""if event=='create' and id=='$city' then
    city.key=api.create('wire')
    api.find(city.key).v=3
    api.after(4,'drop')
elseif event=='drop' then
    api.remove(city.key)
end""")
x,y=run({'net':virtual},[frame(0),frame(4)])
assert x['state']['mods']['net']['entities']['@1']['e']['v']==3
assert len(y['state']['mods']['net']['entities'])==1
print('OK · tiempos, pausa, carbón, dos entidades, estados, averías, recarga en otro proceso, retirada, migración, nodos, mensajes, límites y errores')
mode=dict(grid,observe=['temperature'],script="""local c=api.component('sensor',{n=0})
if event=='create' then
    api.transition('ready')
    local token=api.after(1,'expired')
    assert(api.cancel(token))
elseif event=='expired' then assert(false)
elseif event=='world:temperature' then c.n=data.after-data.before end""")
a,b=run({'meter':mode},[frame(0,temperature=-20),frame(5,temperature=-40)])
assert b['state']['mods']['meter']['entities']['$city']['components']['sensor']['n']==-20
assert a['state']['mods']['meter']['entities']['$city']['e']['state']=='ready'
a,b=run(mods,[frame(0,'test',canSpend=False),frame(5,canSpend=False)])
assert b['spend']==0 and entity(b)['pressure']==10 and entity(b)['testing']
print('OK · sensor, transición, cancelación y ensayo explícito sin inventario')
timer=dict(grid,nodes=[
    dict(id='a',op='on',event='create',next='b'),
    dict(id='b',op='after',event='alarm',value='3'),
    dict(id='c',op='on',event='alarm',next='d'),
    dict(id='d',op='transition',value='"awake"',next='e'),
    dict(id='e',op='publish',event='steam',value='{units=8}')])
a,b,c=run({'timer':timer,'grid':grid},[frame(0),frame(3),frame(4)])
assert b['state']['mods']['timer']['entities']['$city']['e']['state']=='awake'
assert c['state']['mods']['grid']['resources']['power']==2
print('OK · temporizador, transición y mensaje visual entre mods')
change=dict(grid,script="""if event=='tick' then
    assert(not api.change('wood',4))
    if api.change('wood',3) then assert(not api.spend(1)) e.built=true end
end""")
x,y=run({'first':change,'second':change},[frame(0),frame(15,wood=7,woodCapacity=10)])
assert y['change']==dict(name='wood',delta=3)
assert y['state']['mods']['first']['entities']['$city']['e']['built']
assert 'built' not in y['state']['mods']['second']['entities']['$city']['e']
print('OK · control de capacidad y exclusión entre dos solicitudes de inventario')
