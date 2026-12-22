"""Verifica en memoria los destinos del exportador sin crear ni instalar un paquete."""
import json
import os
import sys
from pathlib import Path
src=Path(__file__).resolve().parents[2]
framework=Path(os.environ['FROSTPUNK_APP']).parent/'FrostFramework'
sys.path.insert(0,str(Path(__file__).resolve().parent))
from CheckTypeBank import activate
folder=Path(os.environ['FROSTEDITOR_RESOURCES'])
tool=activate(folder)
import gameplay_resources,frostbuilding as building
assert (src/'AppEntry/frostbuilding.py').read_bytes()==Path(building.__file__).read_bytes()
assert (src/'Unified/BuildingTypes.json').read_bytes()==(folder/'BuildingTypes.json').read_bytes()
types=building.profile_data()['types']
routes=json.loads((folder/'PanelArt/BuildingRoutes.json').read_bytes())
assert all(routes[key]==row['panel'] for key,row in types.items())
sheet=building.SHEET_PROFILE
raw=gameplay_resources.members(framework,sheet,{k:[] for k in sheet['members']})
def members(ff,profile,keys):
    assert ff==framework and profile==sheet and set(keys)==set(sheet['members'])
    return raw

def check():
    import ui
    panels={t['panel'] for t in types.values()}
    assert len(panels)==43 and sum(t['phase'] for t in types.values())==12
    for name in sorted(panels):
        route=name if '_SUBPANEL' in name else name+'_SUBPANEL'
        payload={'templates':{}}
        def insert(i):
            building.add_sheet(framework,members,payload,dict(lines=['Uno'],buttons=[{'label':'Pulsar','event':'event'}]),
                               'Ensayo '+str(i),route,'FF_'+str(i))
        for i in range(2):
            insert(i)
        data=payload['templates'][building.WINDOW]
        window=ui.parse(data)
        assert ui.serialize(window)==data
        target,=[n for n in ui.walk(window['screen']) if n['name']==route]
        def child(node,key):
            result,=[n for n in node['children'] if n['name']==key]
            return result
        ctrl=child(target,'TAB_CONTROLLER')
        assert ctrl['properties']['Class name']['value']=='FrostpunkUITabControl'
        tabs=child(ctrl,'CONTENT')['children']
        assert [n['name'] for n in tabs[-2:]]==['FF_0','FF_1']
        if name=='SETTLEMENT_CONTROL_BUILDING':
            assert [n['name'] for n in tabs[0]['children']]==['TAB_TITLE_DUMMY','container','tabs_container']
            try:insert(0)
            except Exception as error:assert str(error)=='BUILDING_SHEET_TAB'
            else:raise AssertionError('Se permitió una pestaña duplicada')
            assert payload['templates'][building.WINDOW]==data
    print(len(panels),'rutas con dos inserciones reversibles en memoria, incluidas Administración y las 12 fases')

if __name__=='__main__':check()
