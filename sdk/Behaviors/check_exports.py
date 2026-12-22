"""Probar exactamente los documentos de las dos entregas de FrostEditor."""
from pathlib import Path
import json,sys,tempfile
from frostbehavior import read_behavior,simulate

cli,folder=map(Path,sys.argv[1:])
docs=[folder/(n+'.zip') for n in ('acumulador_de_vapor','red_electrica')]
tank,b=read_behavior(docs[0])
net,_=read_behavior(docs[1])
targets=[b['template'],*b['templates']]
assert len(set(targets))==2
def frame(t,action=None,ids='ab'):
    f=dict(minutes=t,city='test',entities=[dict(id=k,template=targets[ord(k)-97]) for k in ids],coal=50,canSpend=True)
    if action:f['action']=dict(mod=tank,id='a',event=action)
    return f
frames=[frame(0,'toggle'),frame(5),frame(40),frame(40,'release'),frame(45),frame(70)]
def run(batch):
    result=simulate(cli.resolve(),docs,batch)
    assert not result['errors'] and all(not row['errors'] for row in result['results']),result
    return result['results']
r=run(frames)
def units(row):return row['state']['mods'][tank]['entities']
assert [x['e']['pressure'] for x in units(r[1]).values()]==[10,0]
assert r[2]['spend']==7 and units(r[2])['a']['e']['mode']=='Sobrepresión'
assert r[4]['state']['mods'][net]['resources']['power']==16
assert units(r[5])['a']['e']['mode']=='Emergencia'
after=run([dict(frame(70),restore=r[5]['state']),frame(100),frame(101,ids='b')])
assert units(after[0])==units(r[5])
assert units(after[1])['a']['e']['mode']=='Inactivo'
assert list(units(after[2]))==['b']
print('ZIP verificados en la VM',tank,net,targets)
