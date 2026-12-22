"""Simular dos mods de autor y la vida de un edificio recreado con plantilla compartida."""
from pathlib import Path
import sys
from frostbehavior import read_behavior,simulate

lab,folder=map(Path,sys.argv[1:])
docs=[folder/(n+'.zip') for n in ('acumulador_de_vapor','red_electrica')]
tank,definition=read_behavior(docs[0])
net,_=read_behavior(docs[1])
assert definition['interval']==10 and definition['building']['description']
templates=[definition['template'],*definition['templates']]
assert len(set(templates))==2

def frame(t,action=None,ids='abc',target='c',coal=50,restore=None):
    f=dict(minutes=t,city='test',entities=[dict(id=k,template=templates[int(k=='b')]) for k in ids],
           coal=coal,canSpend=True)
    if action:f['action']=dict(mod=tank,id=target,event=action)
    if restore:f['restore']=restore
    return f

def run(frames):
    result=simulate(lab.resolve(),docs,frames)
    assert not result['errors'] and all(not row['errors'] for row in result['results']),result
    return result['results']

def units(row):return row['state']['mods'][tank]['entities']
def e(row):return units(row)['c']['e']
def power(row):return row['state']['mods'][net]['resources']['power']

for step in (1,2,3,5,12,30,60):
    r=run([frame(0,'toggle'),frame(0),*[frame(t) for t in range(step,61,step)]])
    assert [row['spend'] for row in r[:2]]==[0,0]
    assert sum(x['spend'] for x in r)==6 and e(r[-1])['pressure']==60
    assert all(units(x)[k]['e']['pressure']==0 for x in r for k in 'ab')
    assert power(r[-1])==8
saved=r[-1]['state']
r=run([frame(60,restore=saved),frame(60,'release'),frame(61),frame(62,ids='ab'),frame(63,ids='abd')])
assert r[0]['state']==saved and not r[0]['spend']
assert e(r[1])['pressure']==20 and e(r[1])['vented']==40 and power(r[2])==18
assert set(units(r[-1]))==set('abd') and units(r[-1])['d']['e']['pressure']==0
r=run([frame(60,restore=saved),frame(80),frame(100),frame(129),frame(130)])
assert [e(x)['mode'] for x in r[1:]]==['Sobrepresión','Emergencia','Emergencia','Inactivo']
assert e(r[-1])['failures']==1 and sum(x['spend'] for x in r)==4
r=run([frame(0,'toggle',coal=0),frame(10,coal=0)])
assert not r[-1]['spend'] and not e(r[-1])['pressure']
print('OK · siete cadencias, pausa, inventario vacío, válvula, red, emergencia, recarga y reconstrucción simuladas')
