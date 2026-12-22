"""Diagnóstico por aparición de los controles pendientes. Solo lectura en el banco local."""
from collections import Counter
import json
import os
from pathlib import Path
import struct
import sys

UNREGISTERED={'ADMINISTRATION','TRAIN_DEPOT','GOVERMENT_STATION',
              'SELECTIVE_EFFECT_WORKPLACE_BUILDING','SETTLEMENT'}
BLOCK='UIButton consume la pulsación si recibe el foco y el permiso. Comprobar el orden del bloqueo y su retirada al activar el edificio.'
REASONS={
    'BUTTON':'La selección de la unidad está vinculada al hermano BUTTON_SELECT. Comprobar la pulsación del retrato y la identidad del equipo elegido.',
    'RESOURCE_CHECK_MESSAGE':'El contenedor muestra BEFORE_CHOICE y AFTER_CHOICE al cambiar receta. Probar el fondo y sus hijos CANCEL y CONFIRM por separado.',
    'input_block':BLOCK,
    'input_blocker':'Comprobar si EMPTY_LIST_ELEMENT bloquea la pulsación hasta que haya una habilidad de calor disponible.',
    'BUTTON_MAX':'El hijo puede consumir la pulsación antes que BUTTON_DISMANTLE. Contrastar el centro con la franja del padre tras resolver el orden de foco.',
    'IMPROVEMENT_BUTTON':'SETTLEMENT_PANEL empieza oculto. Falta demostrar la creación de la lista y la conexión de esta fila con OnImprovementButtonClicked.',
    'OUTPOST_RESOURCE_ELEMENT':'GetOutpostResourceIcon actualiza al hijo OUTPOST_RESOURCE. Contrastar la ayuda o pulsación del padre con y sin puesto.',
    'MULTI_SITE_BUTTON':'Oculto al inicio. Identificar cuándo se muestra y qué sitio recibe la orden con varios destinos disponibles.',
}


def missing_reason(panel,b):
    if b['receivers'] or b.get('pointer'):return ''
    if panel in UNREGISTERED:
        return 'Receta sin ranura en los dos selectores. Localizar el contexto que instancia la receta antes de atribuir un receptor.'
    if b['name']=='input_block' and panel in ('GENERATOR_CONSTRUCTION','RESOURCE_PROCESSING_SUBPANEL_BUILDERS'):
        return 'Contrastar el foco del bloqueo de ON_STRIKE_PANEL durante la huelga y tras resolverla.'
    return REASONS[b['name']]


def contracts(image,selector):
    """Ramas del ejecutable x86_64 identificado por SelectorImage. Direcciones previas a ASLR."""
    def code(site,pattern):
        assert image.data.startswith(bytes.fromhex(pattern),site-selector.BASE),hex(site)
    def jump(site,target,opcode=b'\xe8'):
        assert selector.relative(image,site,opcode)==target,hex(site)
    def literal(site,text):
        address=selector.relative(image,site,b'\x48\x8d\x35')
        assert address in image.strings and image.data.startswith(text.encode()+b'\0',address-selector.BASE)

    # La receta identifica el campo y el motor filtra por Hidden y permiso.
    literal(0x1002ad9b1,'Hidden')
    code(0x1002ad9b8,'ba29000000')
    literal(0x1002ad9cd,'Ability activation')
    code(0x1002ad9d4,'ba2a000000')
    code(0x100343c85,'4d85ff7408')                    # Sin PlaceActivity se omite InitButtons.
    code(0x100343dcb,'807c1f2900755b')
    jump(0x100343e07,0x1002609aa)                    # IsRigorAllowed
    code(0x100343e0c,'84c0741d')
    jump(0x100343e28,0x100344910)                    # Add
    code(0x100343e80,'807c012a00410f95c6')
    code(0x100343edc,'83fb020f94c04489f180f10120c1') # Dos, sin activación por habilidad
    code(0x100343f11,'83fb030f9dc04489f180f10120c1') # Tres o más, sin activación
    for site in (0x100343ebf,0x100343ef4,0x100343f29):jump(site,0x100c36530)
    code(0x100343f53,'be01000000ba01000000')
    jump(0x100343f5d,0x100c367c0)
    code(0x10034417a,'483b04d6744348ffc24839d175f231c0eb3e')
    code(0x1003441c3,'0fbae21f0f93c00fb6f0')
    jump(0x1003441d5,0x100c367c0)

    # La ayuda dinámica del recurso se asigna a ITEM. Las ayudas laterales
    # se obtienen de las propiedades de la receta, con su propia localización.
    literal(0x10016d82b,'ITEM')
    code(0x10016d84e,'4881c310030000')
    code(0x10016dccb,'488b8010030000')
    jump(0x10016dd6c,0x1000f691e)
    for site,n in [(0x100c35ea7,7),(0x100c35f47,8)]:
        code(site,'c745b8'+n.to_bytes(4,'little').hex())
        jump(site+14,0x100c34f20)
    for site in (0x1004111de,0x1004111ef):jump(site,0x100c36260)

    # El contenedor del cambio de receta está en +340. Cancelar oculta,
    # elegir entra en 1, confirmar entra en 2 y vacía la cola seleccionada.
    code(0x1008700b6,'4c8db340030000')
    code(0x1008721e4,'488b8740030000')
    code(0x10087220c,'85f6747683fe010f848600000083fe02')
    code(0x10087228c,'31f631c9')
    jump(0x10087229a,0x100c36530,b'\xe9')
    for visible,setter,name,preset in [(0x10087222b,0x100872248,'AFTER_CHOICE',0x10087227f),
                                       (0x1008722a8,0x1008722c5,'BEFORE_CHOICE',0x1008722fc)]:
        code(visible,'be0100000031c9')
        jump(visible+7,0x100c36530)
        literal(setter,name)
        jump(preset,0x100e0e3e0)
    code(0x1008701ef,'31f631d2')
    code(0x1008720eb,'8078510074284889dfbe0100000031d2')
    code(0x100870217,'be0200000031d2')
    code(0x1008709d2,'0fb6f001f6')
    jump(0x1008709cd,0x1008e0360)  # IsBlueprintChangeInProgress
    for site in (0x1008701f3,0x1008720fb,0x10087021e,0x1008709df,0x100871e30):jump(site,0x1008721d4)
    jump(0x100870298,0x1008e0e4e)
    code(0x1008702bd,'b9ffffff7f')
    jump(0x1008702c5,0x1008e0a84)

    # Las unidades se seleccionan desde BUTTON_SELECT. El icono del puesto
    # pertenece a un UIPicture hijo y se actualiza al cambiar el estado.
    for name,method,site in [(0x1004f076d,0x1004f077c,0x1004f0793),(0x1004f0af0,0x1004f0aff,0x1004f0b17)]:
        literal(name,'BUTTON_SELECT')
        jump(method,0x1004f0c56,b'\x48\x8d\x0d')
        jump(site,0x1002e2bf6)
    for site in (0x1004f0cd9,0x1004f0d2e):jump(site,0x1007276fc)
    literal(0x1001362f2,'OUTPOST_RESOURCE')
    code(0x100135c6b,'488d83c800000048894580')
    jump(0x100136314,0x1002e3427)
    code(0x100136319,'488b7d804889c6')
    jump(0x100136320,0x1000fc9e0)
    jump(0x100137067,0x1001392ee)
    code(0x100139305,'488b83c8000000')
    jump(0x100139327,0x1006e103c)
    jump(0x100139336,0x100242ce0,b'\xe9')

    # El foco aporta un candidato. Solo si se alcanza UIButton::Event y hay
    # permiso, la pulsación se consume aun sin callback propio del panel.
    literal(0x100d1e9da,'Focusable with mouse')
    code(0x100d1e9f3,'41c7462825010000')
    code(0x10107989a,'83ce1081ca10020000')
    code(0x1010798a3,'4180be25010000000f45f1')
    code(0x100ea4de7,'41f6c410741f')
    jump(0x100ea4e03,0x100ea5d50)
    jump(0x100ea61b0,0x100dae250)
    jump(0x10108fe1d,0x10108f490)
    jump(0x10108fe66,0x100c35680)
    code(0x10108fe72,'84c00f85e8000000488b074c8ba030020000')
    jump(0x101090327,0x100c35800)
    for site,event,call in [(0x100c356dd,3,0x100c356f9),(0x100c3590d,4,0x100c3591b)]:
        code(site,'c745a8'+event.to_bytes(4,'little').hex())
        jump(call,0x100c34f20)
    code(0x100c34f95,'ff90c0030000')
    code(0x10190f718+16+0x3c0,(0x100f107d0).to_bytes(8,'little').hex())
    table=selector.relative(image,0x100f107ee,b'\x48\x8d\x0d')
    assert [table+d for d in struct.unpack_from('<ii',image.data,table-selector.BASE)]==[0x100f107fe,0x100f1081c]
    for site in (0x100f10815,0x100f1082a):jump(site,0x100c36b80)
    code(0x100f10805,'41bf01000000')
    code(0x100f10862,'41bf01000000')
    jump(0x100f1086e,0x100c35240)
    code(0x100f10873,'0fb6c04409f8')


def check(folder):
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Readers'))
    import selector_profile as selector
    image=selector.SelectorImage()
    contracts(image,selector)
    profile=selector.tooltip_profile(image)
    initializers=selector.initializers(image)
    routes=json.loads((folder/'NativeRoutes.json').read_bytes())
    nodes=json.loads((folder/'PanelArt/Tree.json').read_bytes())['nodes']
    assert UNREGISTERED=={p for p,v in routes.items() if not v['registration']}
    unresolved=Counter()
    hover=Counter()
    for panel,r in routes.items():
        for b in r['buttons']:
            pointer=b.get('pointer')
            assert bool(missing_reason(panel,b))== (not b['receivers'] and not pointer)
            if not r['registration']:
                assert not pointer
                continue
            if b['receivers'] and not pointer:continue
            key=b['name']
            node=nodes[r['root']]
            parents=[]
            for n in b['path']:
                parents.append(node)
                node=nodes[node['link'] if n==-1 else node['children'][n]]
            assert node==nodes[b['node']] and node['name']==key and node['kind']=='Button'
            if init:=b['initializer']:
                assert initializers[init['owner']][key]==init
                assert any(p['attributes']['Class name']==init['owner'] for p in parents)
            if pointer:
                hover[key]+=1
                assert not r['world'] and pointer['receivers']==profile['receivers']
                assert all(tip['text'] for tip in pointer['tips'])
                tips=[(t['key'],t['site']) for t in pointer['tips']]
                if key=='SINGLE_BUTTON_RIGOR':
                    assert not b['receivers'] and init['owner']=='FrostpunkUIWorkRigorInfoControl'
                    assert tips==[('UI/SelectionPanel/Controls/WorkRigorInfo/'+mode+'RigorTooltip',site)
                                  for mode,site in [('Ability','0x100344152'),('Single','0x1003442b7')]]
                    for kind in ('Toggle','Multi'):
                        sibling,=[v for v in r['buttons'] if v['path'][:-1]==b['path'][:-1] and v['name']==kind.upper()+'_BUTTON_RIGOR']
                        assert [x['method'] for x in sibling['receivers']]==['On'+kind+'RigorClicked']
                else:
                    assert node['attributes']['Tooltip localized'] and tips==[(node['attributes']['Tooltip'],'0x10062c017')]
                    if not b['receivers']:
                        assert panel in ('GENERIC_BUILDING_UPKEEP','SOUL_KITCHEN')
                        assert key in ('left_resource_tooltip','right_resource_tooltip')
                        assert any(p['attributes']['Class name']=='FrostpunkUIResourceUpkeepDetailsControl' for p in parents)
                        assert parents[-2]['name']=='ITEM'
                        assert tips[0][0]=='UI/SelectionPanel/Controls/SoulKitchen/'+key.split('_')[0].title()+'ResourceTooltip'
                continue
            unresolved[key]+=1
            assert node['attributes']['Focusable with mouse'] and not node['attributes']['Tooltip']
            if key in ('input_block','input_blocker'):
                assert not node['events'] and any(p['attributes']['Hidden'] for p in parents)
                assert any(p['name'] in ('disabled_building_element','EMPTY_LIST_ELEMENT') for p in parents)
            if key=='BUTTON_MAX':
                assert parents[-1]['name']=='BUTTON_DISMANTLE'
                parent,=[v for v in r['buttons'] if v['path']==b['path'][:-1]]
                assert [v['method'] for v in parent['receivers']]==['OnDismantleButtonClicked']
            if key=='RESOURCE_CHECK_MESSAGE':
                assert node['attributes']['Hidden'] and node['events'].keys()=={'OnShow','OnHide'}
                assert {'BEFORE_CHOICE','AFTER_CHOICE'}<={v['name'] for v in node['presets']}
                children={v['name']:v for v in r['buttons'] if v['path'][:len(b['path'])]==b['path'] and v!=b}
                assert set(children)=={'CONFIRM','CANCEL'}
                for name,child in children.items():
                    assert [x['method'] for x in child['receivers']]==['On'+name.title()+'ButtonClicked']
            if key=='BUTTON':
                assert panel in ('TRANSPORT_DEPOT','EXPEDITION_BUILDING')
                slot=next(i for i,p in enumerate(parents) if p['name']=='UNIT_SLOT')
                select,=[v for v in r['buttons'] if v['name']=='BUTTON_SELECT' and v['path'][:-1]==b['path'][:slot]]
                assert {x['method'] for x in select['receivers']}=={'OnSelectExpeditionButtonClicked'}
            if key=='OUTPOST_RESOURCE_ELEMENT':
                icon,=[nodes[c] for c in node['children'] if nodes[c]['name']=='OUTPOST_RESOURCE']
                assert icon['kind']=='Picture' and not icon['attributes']['Focusable with mouse']
            if key=='IMPROVEMENT_BUTTON':
                assert any(p['name']=='SETTLEMENT_PANEL' and p['attributes']['Hidden'] for p in parents)
            if panel=='EXPEDITION_SITE' and key=='MULTI_SITE_BUTTON':assert node['attributes']['Hidden']
    assert sum(hover.values())==257 and hover['SINGLE_BUTTON_RIGOR']==52
    assert hover['left_resource_tooltip']==hover['right_resource_tooltip']==2
    assert unresolved==dict(BUTTON=2,RESOURCE_CHECK_MESSAGE=2,input_block=5,input_blocker=1,
                            BUTTON_MAX=1,IMPROVEMENT_BUTTON=1,OUTPOST_RESOURCE_ELEMENT=1,MULTI_SITE_BUTTON=1)
    # Contrastar los sitios de registro. Un método homónimo o una llamada a una
    # acción desde otro panel no demuestran la vinculación a la receta del sitio.
    improve=0x1001385b4
    select=0x1008e51e0
    assert image.symbols[improve]==['FrostpunkUIExpeditionSiteSelection::OnImprovementButtonClicked(UIAdditionalEventInfo*)']
    assert any(op=='call' and 'FrostpunkSettlementSystem::OrderImprovement(' in symbol
               for _,op,_,symbol in image.refs(improve))
    assert image.symbols[select][0].startswith('FrostpunkUIExpeditionControl::SetCustomSelectAction(')
    refs={(symbol,op,target) for address,symbol in image.rows if 'FrostpunkUI' in symbol
          for _,op,target,_ in image.refs(address) if target in (select,improve)}
    assert refs=={('FrostpunkUIExpeditionsPanel::Update()','call',select)},refs
    assert any('::OnExpeditionButtonClicked(' in s and op=='lea'
               for _,op,_,s in image.refs(0x1006e68ba))
    print(sum(hover.values()),'apariciones con eventos 7 y 8, 52 de turno y 4 de consumo solo con ayuda')
    print(sum(unresolved.values()),'apariciones sin receptor del controlador demostrado',dict(unresolved))


if __name__=='__main__':
    check(Path(sys.argv[1] if len(sys.argv)>1 else os.environ['FROSTEDITOR_RESOURCES']))
