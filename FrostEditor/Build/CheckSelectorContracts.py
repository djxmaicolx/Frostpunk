"""Verificación local de declaraciones y enlaces. No inicia Frostpunk ni escribe en el corpus."""
from pathlib import Path
from collections import Counter
import json,os,sys
src=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(src/'Readers'),str(src)]
import selection,editor_tool
from Build.RecipeDrawing import transform
def read(file):
    return json.loads(file.read_bytes())
def check(folder):
    art=folder/'PanelArt'
    routes=read(folder/'NativeRoutes.json')
    cards=read(Path(os.environ['FROSTEDITOR_RESOURCES'])/'BuildingCards.json')
    cards.update(read(art/'RevisedCards.json'))
    entities=read(art/'Entities.json')
    idx=read(folder/'OriginalIndex.json')
    profile=read(folder/'BuildingTypes.json')['types']
    assert read(art/'BuildingRoutes.json')=={k:v['panel'] for k,v in cards.items()}=={k:v['panel'] for k,v in profile.items()}
    assert len(cards)==113 and cards.keys().isdisjoint(entities)
    panels=read(art/'BuildingRoutes.json')

    tree=read(art/'Tree.json')
    nodes=tree['nodes']
    for key,panel in panels.items():
        target=nodes[routes[panel]['root']]['name']
        link=dict(route=target,tab='FF_test')
        report=dict(types=[dict(id='test',base=key)],typeSheets={'test':link})
        editor_tool.verify_sheet_routes(report,panels)
        for wrong in (dict(route='ADMINISTRATION_SUBPANEL'),dict(tab='FF_other')):
            report['typeSheets']['test']={**link,**wrong}
            try:editor_tool.verify_sheet_routes(report,panels)
            except ValueError:pass
            else:raise AssertionError(('Pestaña mal dirigida',panel,wrong))
    assert len(tree['missing'])==1 and tree['missing'][0]==['6df966a9:605003','ad25c361','HEADER']
    assert nodes[tree['missing'][0][0]]['fallback']=='Element'
    assert all((art/(name+'.png')).read_bytes()[:8]==b'\x89PNG\r\n\x1a\n' for name in tree['textures'])
    for node in nodes.values():
        p=node['attributes']
        assert all(child in nodes for child in node['children'])
        if 'link' not in node:continue
        assert not p['Disabled'] and node['kind']=='Extern'
        base=nodes[node['link']]
        assert base['name']==(p['Sub recipe name'] or '') and not base['attributes']['Disabled']
        attrs=node['instance']
        for field in ('Size','Scale','Selection frame'):
            assert attrs[field]==(base['attributes'] if p['Use recipe size'] else p)[field]
        for field in ('Hidden','Position','Anchor','Dock','Ignore layout'):
            assert attrs[field]==p[field]
    assert len(routes)==67
    assert {name for name,r in routes.items() if not r['registration']}=={
        'ADMINISTRATION','TRAIN_DEPOT','GOVERMENT_STATION','SELECTIVE_EFFECT_WORKPLACE_BUILDING','SETTLEMENT'}
    evidence=Counter()
    for table in (selection.CITY,selection.WORLD):
        for slot,name in enumerate(table):
            route=routes[name]
            info=route['registration']
            assert info['slot']==slot and info['world']==route['world']==(table is selection.WORLD)
            assert all(route['widgets'][page] for page in route['pages'])
            assert route['pages'] and (route['controller'] or len(route['pages'])==1)
            positions=set()
            for b in route['buttons']:
                path=tuple(b['path'])
                assert path not in positions
                positions.add(path)
                uid=route['root']
                for i in path:
                    parent=nodes[uid]
                    assert not parent['attributes']['Disabled'] and i>=-1
                    uid=parent['link'] if i==-1 else parent['children'][i]
                n=nodes[uid]
                assert uid==b['node'] and n['name']==b['name'] and n['kind']=='Button' and not n['attributes']['Disabled']
                pointer=b.get('pointer')
                if pointer:
                    assert not route['world'] and pointer['tips'] and all(t['text'] for t in pointer['tips'])
                    assert [x['event'] for x in pointer['receivers']]==[7,8]
                    edges=idx['UI-'+name]['edges']
                    path=b['name']+' · '+uid+' · '+'.'.join(map(str,b['path']))
                    for x in pointer['receivers']:
                        assert any(g=='Receptor nativo' and k==b['name'] and v.endswith(path)
                                   and x['method'] in v and x['address'] in v for g,k,v in edges)
                    assert ['Sin receptor demostrado',b['name'],path] not in edges
                evidence[bool(b['receivers']),bool(pointer)]+=1
            drawing=read(art/('Layers-'+name+'.json'))
            for item in drawing['draw']:
                assert item['id'] in nodes and item['texture'] in tree['textures']
                assert len(item['matrix'])==6 and all(len(c)==8 for c in item['clips'])
    assert evidence=={(True,False):857,(True,True):201,(False,True):56,(False,False):14},evidence
    for name in selection.WORLD:
        close,=[b for b in routes[name]['buttons'] if b['name']=='CLOSE_BUTTON']
        receiver,=close['receivers']
        assert receiver==dict(owner='FrostpunkUIWorldMapSelectionPanel',method='OnCloseButtonClicked',
                              address='0x10095b430',site='0x100019a28',receiver='0x1002e2bd9',
                              calls=['FrostpunkUIPanelControllerBase::Close'])
    assert all(not b['receivers'] and not b.get('pointer') for r in routes.values()
               if not r['registration'] for b in r['buttons'])
    assert sum(1 for r in routes.values() if r['registration'] for b in r['buttons'] if b['initializer'])==56
    for name in ('BUTTON_CANCEL','BUTTON_HOLD','DECONSTRUCT_BUTTON','INFINITY_BUTTON','CANCEL','CONFIRM'):
        panel='RESOURCE_PROCESSING' if name in ('INFINITY_BUTTON','CANCEL','CONFIRM') else 'BUILDING_WORK_SITE'
        b,=[b for b in routes[panel]['buttons'] if b['name']==name]
        definition=read(art/'ButtonLayers.json')[b['node']]
        assert len(definition['states'])==8
        m=transform(nodes[b['node']]['attributes'],(1,0,0,1,0,0))
        assert list(m[-2:])==definition['rect'][:2]
    allcards=cards|entities
    for key,r in idx.items():
        if not r['base'] and any(a=='Componente' and b=='Selection' for a,b,c in r['edges']):
            assert key in allcards,key
    counts=Counter()
    for key,s in allcards.items():
        route=routes[s['panel']]
        assert route['registration']
        if s['tabs']:assert route['pages']==s['tabs']
        for v in s['variants']:
            row=idx[key+('@'+v['scenario'] if v['scenario'] else '')]
            assert ['Panel de selección',s['panel'],'UI-'+s['panel']] in row['edges']
            counts['Con Selection' if 'Selection' in s['components'] else 'Sin Selection directo']+=1
    assert selection.city({'Building','BuildingWork'},26)=='BUILDING_WORK_SITE'
    assert selection.city({'Building','Workplace','ResourceGathering'})=='RESOURCE_PROCESSING'
    assert selection.city({'Building','Workplace','PassiveEffects'})=='AREA_EFFECT_WORKPLACE_BUILDING'
    assert selection.city({'Building','BurialPlace'},remove_costs=True)=='MORGUE'
    types={'ExpeditionSite','SettlementSlot'}
    assert selection.world(types)=='EXPEDITION_SITE' and selection.world(types,explored=True)=='FULL_SETTLEMENT_SUBPANEL_NEW'
    assert selection.world({'OutpostTransport'},transport_enabled=True)=='SETTLEMENT_TRANSPORT'
    assert selection.world({'WorldMapEntity','Expedition'}) is None
    print(len(nodes),'nodos',len(tree['textures']),'texturas',len(tree['fonts']),'fuentes')
    print(len(allcards),'plantillas',dict(counts))
    print(sum(evidence.values()),'botones',sum(n for (direct,_),n in evidence.items() if direct),'con receptor previo',
          evidence[False,True],'solo puntero',evidence[False,False],'sin receptor demostrado')
    print(sum(not v['edges'] for v in idx.values()),'registros sin datos adicionales')
if __name__=='__main__':check(Path(sys.argv[1]))
