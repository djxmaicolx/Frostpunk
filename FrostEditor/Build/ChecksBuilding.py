"""Comparar el mod original, Cadencia y Construccion sin escribir en el juego."""
from pathlib import Path
import sys,os,subprocess,hashlib,zipfile,json
old=Path(sys.argv[1]).resolve()
directory=old/'Construccion'
key='acumulador_de_vapor'
kit=Path(os.environ['FROSTEDITOR_CODE'])/'BehaviorLab'
def read(path):
 with zipfile.ZipFile(path/(key+'.zip')) as z:
  m=json.loads(z.read(key+'/mod.json'))
  assert z.testzip() is None and len(z.namelist())==6
  for rel,h in m['content'].items():assert hashlib.sha256(z.read(key+'/'+rel)).hexdigest()==h
  data=json.loads(z.read(key+'/Behaviors/main.json'))
  assert data==json.loads(json.loads((path/(key+'.frostmod/Overrides/Editor.json')).read_text())['behaviors'])
  del m['content']['Behaviors/main.json']
  return m,data
v1,b1=read(old)
base,prior_doc=read(old/'Cadencia')
v2,b2=read(directory)
assert v2.pop('buildingProfile')=='MacHome/1'
assert base.pop('version')=='1.1.0' and base['content']==v1['content']
assert set(b2['building'])=={'description'} and len(b2['building']['description'])<=160
assert {k:v for k,v in b2.items() if k!='building'}==prior_doc
assert v1.pop('version')=='1.0.0' and v2.pop('version')=='1.2.0' and v1==v2
assert b1['template']==b2['template'] and b1['templates']==b2['templates']
assert b2['defaults']['coalCost']==1 and b2['interval']==10 and b2['defaults']['rate']==1
assert len(b2['panel']['lines'])+len(b2['panel']['buttons'])<=7 and len(b2['panel']['buttons'])==2
def frame(t,act=None,enabled=True,restore=None,n=2):
 data=dict(city='test',minutes=t,coal=200,canSpend=enabled,entities=[dict(id=str(i),template=k) for i,k in enumerate([b2['template'],*b2['templates']][:n])])
 if act:data['action']=dict(mod=key,id='0',event=act)
 if restore:data['restore']=restore
 return data
def run(b,*args):
 raw=subprocess.run([kit],input=json.dumps(dict(mods=[dict(id=key,behavior=b)],frames=args)).encode(),capture_output=True,check=True,timeout=10)
 d=json.loads(raw.stdout)
 assert not d['errors'] and all(not x['errors'] for x in d['results']),d
 return d['results']
def e(r):return r['state']['mods'][key]['entities']['0']['e']
r=run(b2,frame(0,'toggle'),frame(0),frame(9),frame(10),frame(30),frame(60),frame(80),frame(99),frame(100),frame(129),frame(130))
assert [e(x)['pressure'] for x in r]==[0,0,0,10,30,60,80,90,0,0,0]
assert [x['spend'] for x in r]==[0,0,0,1,2,3,2,1,1,0,0]
assert sum(x['spend'] for x in r[:6])==6 and e(r[6])['mode']=='Sobrepresión'
assert e(r[8])['mode']=='Emergencia' and e(r[9])['mode']=='Emergencia' and e(r[10])['mode']=='Inactivo'
assert all(x['state']['mods'][key]['entities']['1']['e']['pressure']==0 for x in r)
u=run(b2,frame(60,restore=r[5]['state']),frame(60,'release'),frame(70),frame(71,n=0))
assert e(u[0])['pressure']==60 and e(u[1])['pressure']==20 and e(u[1])['vented']==40 and e(u[2])['pressure']==30
assert not u[-1]['state']['mods'][key]['entities'] and u[-1]['state']['mods'][key]['city']['installed']==0
for event in ('toggle','test'):
 oldrun=run(b1,frame(0,event,enabled=event!='test'),frame(5,enabled=event!='test'))
 prior=oldrun[-1]['state']
 migrated=run(b2,frame(5,restore=prior),frame(10),frame(20))
 assert e(migrated[0])['pressure']==10 and e(migrated[0])['rate']==1 and 'testing' not in e(migrated[0])
 if event=='test':assert not e(migrated[0])['enabled'] and all(x['spend']==0 for x in migrated)
 else:assert [e(z)['pressure'] for z in migrated]==[10,20,30]
blocked=run(b2,frame(0,'toggle'),frame(10,enabled=False))
assert blocked[1]['spend']==0 and e(blocked[1])['pressure']==0
# Una tercera entidad puede compartir la plantilla construible del primer destino.
def instances(t,action=None):
 f=frame(t)
 f['entities'].append(dict(id='2',template=b2['template']))
 if action:f['action']=dict(mod=key,id='2',event=action)
 return f
r3=run(b2,instances(0,'toggle'),instances(10),instances(20,'release'),frame(21))
assert r3[1]['state']['mods'][key]['entities']['2']['e']['pressure']==10
assert e(r3[1])['pressure']==0 and r3[1]['spend']==1
assert r3[3]['state']['mods'][key]['city']['installed']==2
assert '2' not in r3[3]['state']['mods'][key]['entities']
print('OK · Proyecto, manifiesto, mapa y recursos. Dos instancias con la misma plantilla en banco.')
print('OK · Pausa, +10 en 10 min, 6 por hora, inventario denegado, sobrepresión, emergencia, válvula, otro proceso, retirada y migración 1 → 2 con y sin ensayo')
print(hashlib.sha256((directory/(key+'.zip')).read_bytes()).hexdigest())

if (old/'FichaNativa').is_dir():
    v3,b3=read(old/'FichaNativa')
    assert v3.pop('buildingProfile')=='MacHome/3' and v3.pop('version')=='1.2.0' and v3==v2
    assert b3['building']==dict(b2['building'],sheet='Vapor')
    assert b3['version']==3 and b3['template']==b2['template'] and b3['templates']==b2['templates']
    assert [b['event'] for b in b3['panel']['buttons']]==['toggle','release']
    result=run(b3,frame(0,'toggle'),frame(9),frame(10),frame(10,'release'),frame(10,'toggle'),frame(20))
    assert [e(x)['pressure'] for x in result]==[0,0,10,0,0,0]
    assert [x['spend'] for x in result]==[0,0,1,0,0,0]
    assert all(x['state']['mods'][key]['entities']['1']['e']['mode']=='Inactivo' for x in result)
    assert e(result[3])['vented']==10 and not e(result[-1])['enabled']
    for state in [oldrun[-1]['state'],r[5]['state'],r[6]['state'],r[8]['state']]:
        f=state['mods'][key]['entities']['0']['e']
        m=e(run(b3,frame(100,restore=state))[0])
        assert m['pressure']==f['pressure'] and 'alert' in m
    stress=run(b3,frame(0,'toggle'),frame(80),frame(100),frame(129,'toggle'),frame(130))
    assert 'Riesgo' in e(stress[1])['alert'] and 'Avería' in e(stress[2])['alert']
    assert e(stress[3])['mode']=='Emergencia' and not e(stress[3])['enabled']
    assert e(stress[4])['mode']=='Inactivo' and e(stress[4])['alert']=='Sin incidencias'
    assert e(stress[4])['failures']==1 and any('Reparación terminada' in m for m in stress[4]['messages'])
    denied=run(b3,frame(0,'toggle'),frame(10,enabled=False))[-1]
    assert denied['spend']==0 and 'carbón' in e(denied)['alert'] and e(denied)['pressure']==0
    print('OK · Vapor, parada, consumo, descarga, dos instancias, falta de carbón, avería, reparación y migración.')
