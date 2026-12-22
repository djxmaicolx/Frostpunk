"""Cruza la caché regenerada y los bancos que realmente se hayan ejecutado.

El grafo se comprueba con el modelo Swift de la aplicación. Las columnas de
interfaz, ciudad y exportación requieren evidencia independiente. La consulta
y el montaje de una receta no atribuyen la pulsación a un receptor concreto.
"""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

SRC=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(SRC/'Build'))
from CheckPendingReceivers import missing_reason
STATES={'PENDING','PARTIAL','BLOCKED','REJECTED','VALIDATED'}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_bytes())


def rows(path):
    if path:
        with path.open(newline='') as stream:
            yield from csv.DictReader(stream,delimiter='\t')


def save(path,heading,records):
    with tempfile.NamedTemporaryFile('w',dir=path.parent,delete=False) as stream:
        writer=csv.writer(stream,delimiter='\t',lineterminator='\n')
        writer.writerow(heading)
        writer.writerows(records)
    Path(stream.name).replace(path)


def graph_check(folder):
    with tempfile.TemporaryDirectory() as work:
        exe=Path(work)/'check'
        table=Path(work)/'links.tsv'
        subprocess.run(['swiftc','-O','-module-cache-path','/private/tmp/frostnative-cache',
                        SRC/'OriginalRecord.swift',SRC/'Build/ChecksGraph.swift','-o',exe],check=True)
        subprocess.run([exe,folder,table],check=True)
        with table.open() as stream:
            assert stream.readline().strip()==digest(folder/'OriginalIndex.json')
            return {r['id']:r for r in csv.DictReader(stream,delimiter='\t')}


def identity(key,variant):
    return key if variant in ('','Plantilla base') else key+'@'+variant


def tip_evidence(path,plans,selections,routes):
    """ChecksPointer monta la zona y mide una pulsación sin cambio. La burbuja queda pendiente."""
    variants=defaultdict(list)
    appearances=defaultdict(dict)
    for row in rows(path):
        guid,variant,panel=row['GUID'],row['variante'],row['ruta']
        key=identity(guid,variant)
        assert len(guid)==32 and variant and key in plans and selections[key]==panel
        route=routes[panel]
        matches=[b for b in route['buttons'] if b['name']==row['control'] and b['node']==row['nodo']]
        assert route['registration'] and len(matches)==1
        button=matches[0]
        pointer=button.get('pointer')
        assert not button['receivers'] and pointer and pointer['tips']
        assert [(r['event'],r['owner'],r['method']) for r in pointer['receivers']]==[
            (7,'FrostpunkTooltipController','OnElementWithTooltipMouseOverBegin'),
            (8,'FrostpunkTooltipController','OnElementWithTooltipMouseOverEnd')]
        evidence=row['evidencia'].strip()
        target=panel,button['node'],tuple(button['path'])
        assert key not in appearances[target] and evidence.endswith(' · Pulsación sin cambio')
        appearances[target][key]=evidence
        variants[key].append(button['name']+' · '+button['node']+' · '+evidence)
    if path:
        assert len(variants)==41 and sum(map(len,variants.values()))==44 and len(appearances)==10
    return variants,appearances


def evidence(args,plans,selections):
    history=defaultdict(list)
    for row in rows(args.clicks):
        key=identity(row['GUID'],row['variante'])
        assert row['ruta']==selections[key] and row['resultado'] in ('OK','REVISAR')
        history[key].append(row['acción']+' · '+row['resultado'])
    previews=defaultdict(set)
    for row in rows(args.panels):
        key=identity(row['id'],row['variante'])
        assert row['ruta']==selections[key] and row['pestaña'] not in previews[key]
        png=args.panels.parent/row['png']
        if row['png']=='memoria':
            assert len(row['sha256'])==64 and len(bytes.fromhex(row['sha256']))==32
        else:
            assert png.name==row['png'] and digest(png)==row['sha256']
        previews[key].add(row['pestaña'])
    if args.panels:
        assert previews.keys()==selections.keys() and sum(map(len,previews.values()))==895
    if args.clicks:
        assert sum(map(len,history.values()))==1902 and history.keys()==selections.keys()
        assert sum("Cerrar ficha · OK" in values for values in history.values())==351
        assert sum("Confirmar nombre · OK" in values for values in history.values())==23
    placements=defaultdict(list)
    if args.panels and args.panels.with_name('Mapa.tsv').is_file():
        for row in rows(args.panels.with_name('Mapa.tsv')):
            key=row['GUID']
            assert key in selections
            placements[key].append(row['activo']+' · '+row['paso'])
    packages={}
    for row in rows(args.catalog):
        key=identity(row['GUID'],row['variante'])
        assert key in plans and key not in packages and row['perfil']=='dev1'
        assert all(row[k] in STATES for k in ('autoría','persistencia','exportación'))
        packages[key]=row
    if args.catalog:assert plans.keys()==packages.keys()
    effects=defaultdict(list)
    for file in args.city:
        for row in rows(file):
            key=identity(row['GUID'],row['variante'])
            assert key in selections and row['efecto'] in STATES and row['evidencia'].strip()
            effects[key].append(row)
    return history,previews,packages,effects,placements


def applicability(key,item,card,route,plan):
    if not item['member']:return 'Declaración sin miembro físico en el catálogo Steam'
    if key.startswith('UI-'):
        return 'Receta con ranura en el selector' if route['registration'] else 'Receta fuera de los dos registros'
    if card:
        if plan:return 'Edificio derivable por contrato de tipo'
        if 'Selection' in card['components']:return 'Selection declarado. Sin alta de edificio en el perfil'
        return 'Candidata por clase sin Selection directo. Confirmar contexto de selección'
    if item['kind']=='Tierrahelada · Sorteo':return 'El sorteo precede a la selección de un sitio'
    if item['kind'] in ('Plantilla 1284','Plantilla 1285','Plantilla 1286'):
        return 'Árbol de tareas. Confirmar ramas activas y efectos en el propietario'
    if item['kind'].startswith('Plantilla '):
        return 'Sin destino de selección autónomo identificado. Verificar el propietario'
    return 'Configuración de '+item['kind'].split(' · ')[0]+'. Consultar el consumidor'


def control_test(button):
    """Próxima observación que distinguiría un receptor estático de un efecto demostrado."""
    if not button['receivers'] and button.get('pointer'):
        if button['name']=='SINGLE_BUTTON_RIGOR':
            return 'Verificar horas, ayuda y ausencia de cambio al pulsar el turno único. Repetir con turno de emergencia y sin PlaceActivity.'
        side='este edificio' if button['name']=='left_resource_tooltip' else 'todos los edificios del tipo'
        return 'Verificar entrada y salida del puntero sobre el consumo de '+side+'. Comparar con la ayuda dinámica de ITEM.'
    methods=' '.join(r['method'] for r in button['receivers'])
    probes=[
        ('Ability','Activar la habilidad con y sin requisito. Cotejar coste, duración, espera y segunda instancia.'),
        ('Scroll','Mantener pulsado, soltar dentro y fuera y verificar el desplazamiento y sus límites.'),
        ('Employees Assignment Dismiss','Comparar la categoría, el cupo y el personal libre antes y después en dos edificios.'),
        ('Rigor','Cambiar turno y contrastar el horario, la plantilla y la producción al cruzar el límite.'),
        ('Deconstruct Dismantle','Comparar la orden, el tiempo, las devoluciones y la retirada del objeto seleccionado.'),
        ('ShipmentQuantity','Identificar la categoría por fila y comprobar cantidad, límites y saldo antes de confirmar.'),
        ('Previous Next','Alternar A/B/A y cotejar identificador, página y estado propio de cada destino.'),
        ('Focus ShowBuilding ShowEntity','Cotejar la identidad seleccionada con la posición de cámara y el objeto enfocado.'),
        ('SelectExpedition SendExpedition DisbandExpedition Expedition Outpost','Verificar equipo, destino, coste y retorno con y sin plaza disponible.'),
        ('Tab','Recorrer las páginas y volver. Localizar la copia del botón que abre cada una y contrastar el contenido.'),
        ('Select Table','Ensayar una fila, varias y ninguna. Contrastar el conjunto de identificadores tras cambiar de ficha.'),
        ('TurnOff','Conmutar en dos instancias y cotejar permiso, producción y consumo tras un intervalo de trabajo.'),
        ('Blueprint ProductionQueue','Verificar receta, cantidad, insumos y producción antes y después de un ciclo.'),
        ('Heat Steam Temperature','Cambiar potencia o radio y comprobar carbón y temperatura a ambos lados del límite.'),
        ('Bodies','Identificar una baja y comprobar el destino del traslado y el cambio de ocupación.'),
        ('Technology','Seleccionar una investigación y comprobar requisitos, coste y momento de desbloqueo.'),
        ('Settlement Communicate Improvement','Cotejar destino regional, relación, recursos, espera y resultado de la orden.'),
        ('Artifact','Entregar una reliquia identificada y contrastar la exposición y el rechazo de duplicados.'),
        ('Repair Malfunction','Provocar una avería identificada. Comparar requisitos y estado anterior y posterior a la reparación.'),
        ('Cancel Confirm Abort','Probar la acción y su rechazo con un segundo destino. Comparar reservas y estado final.'),
    ]
    for words,test in probes:
        if any(word in methods for word in words.split()):return test
    return 'Localizar la aparición por su ruta. Contrastar la llamada a '+methods+' y los cambios de estado en el destino y un control.'


def panel_rows(routes,owners,conditional,args,tip_cases):
    simulated={}
    toggles=Counter()
    direct=Counter()
    def record(panel,name,method):
        matches=[b for b in routes[panel]['buttons'] if b['name']==name and any(x['method']==method for x in b['receivers'])]
        assert len(matches)==1 and routes[panel]['registration']
        direct[panel,matches[0]['node'],tuple(matches[0]['path'])]+=1
    for row in rows(args.switches):
        if row['panel'] in ('FULL_SETTLEMENT_SUBPANEL_NEW','SETTLEMENT_TRANSPORT') and row['resultado']=='VALIDATED':
            record(row['panel'],'CLOSE_BUTTON','OnCloseButtonClicked')
    for row in rows(args.orders):
        panel,name,method=row['panel'],row['botón'],row['método']
        controls=[b for b in routes[panel]['buttons'] if b['name']==name and any(x['method']==method for x in b['receivers'])]
        if row.get('nodo') or row.get('ruta'):
            controls=[b for b in controls if b['node']==row['nodo'] and '.'.join(map(str,b['path']))==row['ruta']]
        assert len(controls)==1 and routes[panel]['registration'] and row['evidencia']
        assert (panel,controls[0]['node'],tuple(controls[0]['path'])) not in simulated
        simulated[panel,controls[0]['node'],tuple(controls[0]['path'])]=row['evidencia']
    for row in rows(args.clicks):
        if row['resultado']=='OK':
            if row['acción']=='Cerrar ficha':record(row['ruta'],'CLOSE_BUTTON','OnCloseButtonClicked')
            elif row['acción']=='Editar nombre':record(row['ruta'],'EDIT_NAME_BUTTON','OnEditNameButtonClicked')
            elif row['acción']=='Explorar en el banco':record(row['ruta'],'REVEAL_BUTTON','OnRevealSiteButtonClicked')
        if row['acción'] in ('Apagar','Encender') and row['resultado']=='OK':
            panel=row['ruta']
            controls=[b for b in routes[panel]['buttons'] if b['name']=='BUTTON_TURN_OFF' and
                      any(x['method']=='OnTurnOffButtonToggled' for x in b['receivers'])]
            assert len(controls)==1 and routes[panel]['registration']
            toggles[panel,controls[0]['node'],tuple(controls[0]['path'])]+=1
    panels=[]
    controls=[]
    for name,r in sorted(routes.items()):
        reg=r['registration'] or {}
        missing=0
        for b in r['buttons']:
            links=b['receivers']
            pointer=b.get('pointer',{})
            hover=pointer.get('receivers',[])
            missing+=not (links or hover)
            key=(name,b['node'],tuple(b['path']))
            evidence=simulated.get(key,'')
            history=str(toggles[key])+' pulsaciones de encendido y apagado en vista previa' if toggles[key] else ''
            if direct[key]:
                observed={'CLOSE_BUTTON':'cierre y reapertura','EDIT_NAME_BUTTON':'nombre temporal y restauración',
                          'REVEAL_BUTTON':'exploración local y comprobación de ruta'}
                history=str(direct[key])+' casos en vista previa · '+observed[b['name']]
            step=missing_reason(name,b)
            if not step and not evidence:step=control_test(b)
            tips=tip_cases.get(key,{})
            if tips and b['name']=='SINGLE_BUTTON_RIGOR':
                step='Contrastar la aparición y retirada de la ayuda, el permiso de turno y el caso sin PlaceActivity.'
            controls.append([name,b['node'],'.'.join(map(str,b['path'])),b['name'],
                             ' | '.join(x['owner']+'::'+x['method']+' '+x['address'] for x in links),
                             'PARTIAL' if links or hover else 'PENDING',
                             'Inicialización sin acción' if b['initializer'] else '',
                             'VALIDATED' if evidence or history else 'PENDING',
                             'VALIDATED' if evidence else 'PENDING','PENDING',
                             ' | '.join(str(x['event'])+' · '+x['owner']+'::'+x['method']+' '+x['address'] for x in hover),
                             ' | '.join(x['key']+' · '+x['site'] for x in pointer.get('tips',[])),
                             'PARTIAL' if tips else 'PENDING',
                             ' | '.join(k+' · '+v for k,v in sorted(tips.items())),
                             ' · '.join(filter(None,[history,evidence,step]))])
        panels.append([name,r['root'],reg.get('slot',''),reg.get('owner',''),len(owners[name]),
                       ', '.join(r['pages']),len(r['buttons']),missing,
                       'Registro estático' if reg else 'Solo receta',len(conditional[name]),
                       ('La receta carece de ranura' if not reg else
                        'Comprobar el disparador del cambio de panel' if conditional[name] else
                        'Comprobar una instancia por contexto' if owners[name] else
                        'Sin propietario directo identificado en este inventario')])
    assert len(panels)==67 and sum(bool(r['registration']) for r in routes.values())==62
    assert sum(r[6] for r in panels if r[3])==1128 and sum(r[7] for r in panels if r[3])==14
    assert sum(bool(r[4]) for r in controls)==1058
    assert sum(bool(r[10]) and not r[4] for r in controls)==56
    assert len({tuple(r[:3]) for r in controls})==len(controls)
    assert len(controls)==1218 and sum(r[6] for r in panels if not r[3])==90
    assert all(r[-1] for r in controls)
    return panels,controls


def check(args):
    folder=args.folder
    out=args.output
    assert out.suffix=='.tsv' and '0.39.0' not in out.name and '0.38.0' not in out.name
    changes={}
    for row in rows(args.switches):
        pair=row['id'],row['panel']
        assert pair not in changes and row['resultado']=='VALIDATED'
        changes[pair]=row['resultado']
    graph=graph_check(folder)
    index=read(folder/'OriginalIndex.json')
    routes=read(folder/'NativeRoutes.json')
    cards=read(folder/'BuildingCards.json') | read(folder/'PanelArt/RevisedCards.json')
    extra=read(folder/'PanelArt/Entities.json')
    plans=read(folder/'TestCityRules.json')['plans']
    assert index.keys()==graph.keys() and len(index)==30484 and len(plans)==125
    assert sum(r['kind'].startswith('Plantilla ') and not r['base'] for r in index.values())==6304
    assert not cards.keys() & extra.keys()
    selections={}
    owners=defaultdict(set)
    for k,s in (cards|extra).items():
        for v in s['variants']:
            key=identity(k,v['scenario'])
            assert key not in selections and ['Panel de selección',s['panel'],'UI-'+s['panel']] in index[key]['edges']
            selections[key]=s['panel']
            owners[s['panel']].add(key)
    assert len(selections)==689 and plans.keys()<=selections.keys()
    history,previews,packages,effects,placements=evidence(args,plans,selections)
    tips,tip_cases=tip_evidence(args.tips,plans,selections,routes)
    tree=read(folder/'PanelArt/Tree.json')['nodes']
    conditional=defaultdict(set)
    for key,pkg in packages.items():
        assert tree[routes[selections[key]]['root']]['name']==pkg['ruta']
    assert len({p['tipo'] for p in packages.values()})==len(packages)
    data=[]
    for key,item in sorted(index.items()):
        edges=item['edges']
        g=graph[key]
        assert int(g['relaciones'])==len(edges)
        card=(cards.get(item['base'] or key) or extra.get(item['base'] or key))
        panel=key[3:] if key.startswith('UI-') else selections.get(key,'')
        route=routes.get(panel)
        pending='PENDING' if item['member'] else 'BLOCKED'
        observation=[b+' → '+c for a,b,c in edges if a.startswith('Evento observado')]
        triggers=[label+' → '+value+' · cambio en el visor '+changes.get((key,value[3:]),'PENDING')
                  for a,label,value in edges if a=='Selección condicional']
        for a,label,value in edges:
            if a=='Selección condicional':
                assert value.startswith('UI-') and value[3:] in routes
                conditional[value[3:]].add(key)
        if previews[key]:assert previews[key]==set(route['pages'])
        click_state=('REJECTED' if any(r.endswith('REVISAR') for r in history[key])
                     else 'PARTIAL' if history[key] else pending)
        city=effects[key]
        statuses={r['efecto'] for r in city}
        state=(next(iter(statuses)) if len(statuses)==1 else
               'REJECTED' if 'REJECTED' in statuses else
               'PARTIAL' if statuses & {'PARTIAL','VALIDATED'} else
               'BLOCKED' if 'BLOCKED' in statuses else pending)
        package=packages.get(key,{})
        data.append([key,item['kind'],item['name'],item['member'],item['variant'] or 'Plantilla base',
                     applicability(key,item,card,route,key in plans),panel,' | '.join(triggers),
                     'PARTIAL' if previews[key] else pending,len(previews[key]),click_state,' | '.join(history[key]),
                     state,' | '.join(r['efecto']+' · '+r['evidencia'] for r in city),
                     'PARTIAL' if edges else pending,g['relaciones'],g['enlaces'],g['tareas'],
                     'Tipo' if key in plans else 'Sin contrato de tipo. Otras operaciones pendientes',
                     package.get('autoría',pending),package.get('persistencia',pending),
                     package.get('exportación',pending),package.get('ZIP',''),package.get('tipo',''),
                     package.get('ruta',''),'PARTIAL' if observation else pending,' | '.join(observation),' | '.join(placements[key]),
                     'PARTIAL' if key in tips else pending,' | '.join(tips.get(key,[]))])
    if args.switches:
        assert len(changes)==231 and set(changes)=={(k,panel) for panel,keys in conditional.items() for k in keys}
    panels,controls=panel_rows(routes,owners,conditional,args,tip_cases)
    save(out.with_name(out.stem+'-paneles.tsv'),
         ['panel','nodo','ranura','clase','propietarios directos','páginas','botones','sin receptor','registro','casos condicionales','siguiente paso'],panels)
    save(out.with_name(out.stem+'-controles.tsv'),
         ['panel','nodo','ruta','nombre','receptores','enlace','inicialización','interacción','efecto','partida',
          'receptores de puntero','origen de ayuda','puntero','evidencia de puntero por variante','prueba o paso siguiente'],controls)
    columns=['id','clase','nombre','miembro','variante','aplicabilidad','panel','selección condicional',
             'dibujo','vistas','interacción','pulsaciones','efecto','evidencia de ciudad','grafo',
             'relaciones','destinos por nodo','tareas','escritura','autoría','persistencia','exportación',
             'ZIP','tipo','ruta en ZIP','partida','observación b7','sesiones en Mapa','puntero','evidencia de puntero']
    assert all(len(row)==len(columns) for row in data)
    save(out,columns,data)
    for column in ('dibujo','interacción','efecto','grafo','autoría','persistencia','exportación','partida','puntero'):
        print(column,dict(Counter(r[columns.index(column)] for r in data)))


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('folder',type=Path)
    parser.add_argument('output',type=Path)
    for field in ('panels','clicks','catalog','orders','switches','tips'):parser.add_argument('--'+field,type=Path)
    parser.add_argument('--city',type=Path,action='append',default=[])
    check(parser.parse_args())
