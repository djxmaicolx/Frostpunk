"""Objetos de escena y mallas estáticas del índice de la instalación local."""
import json
import re
from collections import Counter
from pathlib import Path

TITLES={
    'Stockpiles':'Almacén','Generator':'Generador','silo':'Arca','Tent':'Carpa',
    'Bunkhouse':'Barracón','GatheringPost':'Puesto de recolección','MedicalPost':'Puesto médico',
    'EngineersLab':'Taller','SteamHub':'Centro de vapor','HuntersHut':'Cabaña de cazadores',
    'FoodProcessing':'Cocina','FightClube':'Estadio de lucha','SteelMine':'Fundición',
    'Sawmill':'Aserradero','Beacon':'Baliza','SnowPit':'Fosa de nieve','Coal Thumper':'Tambor de extracción',
    'PublicHouse':'Taberna','ExpeditionCenter_Winterhome':'Centro de expediciones','plot':'Solar',
    'Elevator':'Ascensor','Vault':'Cámara','WallSpot_SettlementDepot_Reconquest':'Depósito',
    'CentralReloading':'Estación de carga'}
STREETS={'straight':'Calle recta','turn':'Curva','end':'Fin de calle','tee':'Intersección','cross':'Cruce'}


def export(atlas,folder):
    result={}
    def add(key,name,group,icon,kind='city',parts=None,source=''):
        result[key]=dict(id=key,name=name,group=group,icon=icon,kind=kind,parts=parts or [],source=source)
    donors={}
    for city in atlas['maps']:
        for kind,name,pos,parts,guid,_ in city['objects']:
            if not parts or parts[0][0] in donors:
                continue
            mesh=parts[0][0]
            donors[mesh]=(city['id'],guid)
            label=re.sub(r'_\d{3}$','',name)
            if kind=='forest':
                title='Árbol' if label.startswith('tree') else 'Bosque'
                group,icon='Naturaleza','tree.fill'
            elif kind=='rock':
                title='Montaña' if re.search('Main|Wall|Cliff|KingLion',label) else 'Roca'
                group,icon='Naturaleza','mountain.2.fill'
            elif kind=='ruin':
                title,group,icon='Restos','Decoración','hammer.fill'
            elif label.startswith(('RES_Metal_Half','RES_Wood_Half','RES_Wood_End','RES_Coal_0')):
                title='Restos de metal' if 'Metal' in label else 'Restos de madera' if 'Wood' in label else 'Roca de carbón'
                group,icon='Decoración','hammer.fill'
            elif kind!='city':
                title={'coal':'Carbón','steel':'Acero','core':'Núcleo de vapor','wood':'Madera'}.get(kind)
                if not title:
                    title='Veta de carbón' if 'Coal' in name else 'Mineral de hierro' if 'Steel' in name else 'Madera subterránea'
                group,icon='Recursos','cube.fill'
            elif 'Light' in name:
                title,group,icon='Luz colgante','Ambiente','lightbulb.fill'
            elif label.startswith('Construction_site'):
                title,group,icon='Obra','Decoración','hammer.fill'
            else:
                title=TITLES.get(label,label)
                group,icon='Construcciones','building.2.fill'
            local=[[key,m[:9]+[round(m[9+i]-pos[i],5) for i in range(3)]] for key,m in parts]
            add(mesh,title,group,icon,kind,local,label)
    for code,title in STREETS.items():
        mesh=atlas['street'][code][0]
        add(mesh,title,'Infraestructuras','road.lanes','road',[[mesh,[1,0,0,0,1,0,0,0,1,0,0,0]]],code)
    for key,title,group,icon in [
        ('bridge','Puente','Infraestructuras','point.topleft.down.to.point.bottomright.curvepath'),
        ('dock','Muelle','Infraestructuras','ferry.fill'),('vehicle','Vehículo','Decoración','car.fill'),
        ('machine','Maquinaria','Decoración','gearshape.2.fill'),('smoke','Humo','Ambiente','smoke.fill'),
        ('particles','Partículas','Ambiente','sparkles'),('light','Luz','Ambiente','lightbulb.fill'),
        ('spawn','Aparición','Jugabilidad','person.2.fill'),('goal','Objetivo','Jugabilidad','flag.fill')]:
        add(key,title,group,icon)
    counts=Counter(a['name'] for a in result.values())
    ordinal=Counter()
    for a in result.values():
        title=a['name']
        if counts[title]>1:
            ordinal[title]+=1
            a['name']=f'{title} {ordinal[title]:02}'
    complete(atlas,folder,result)
    map_roles(folder,result,donors)
    (folder/'Assets.json').write_text(json.dumps(list(result.values()),ensure_ascii=False,allow_nan=False))


def map_roles(folder,assets,donors):
    """Separar la clonación directa de la composición de una instancia FrostRoles."""
    import sqlite3
    from contextlib import closing
    import campaigns as c
    import frost
    direct=set(json.loads((folder/'ExportableAssets.json').read_bytes()))
    lots=json.loads((folder/'Construction.json').read_bytes())['lots']
    cards=json.loads((folder/'BuildingCards.json').read_bytes())
    codec=c.scenes.entities.Codec(c.scenes.profile.schema())
    with closing(frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        refs={r['key']:r for r in c.spatial.graphics.inventory(db)}
    meshes={r['id']:k for k,r in refs.items() if r['kind']==1}
    # Huella de roles.meshes de MapProfile.json en FrostFramework 0.6.
    # Una etiqueta, una miniatura o tener ocho dígitos no acreditan un modelo.
    c.check(frost.identity(meshes)=='90cabc3cf722e09731d376770ec0adb64e8da72fdc9649e8a52dfa9ddeb93eee'
            and meshes.keys()=={k for k,v in assets.items() if v['parts']}
            and lots.keys()<=direct<=donors.keys(),'Perfil de mallas de FrostMaps incompatible')
    # En su propia escena el clon directo conserva la capa del donante.
    # Reutilizar la máscara original del terreno, incluidos los bosques.
    masks={}
    for city in json.loads((folder/'Maps.json').read_bytes()):
        if city['preset'] is None or len(city['variants'])<2:
            continue
        scene=city['id']
        data=json.loads((folder/'Terrain'/scene/'Scene/scene.json').read_bytes())
        c.check(data['sha']==city['sha'] and data['variants']==city['variants'],'Capas de '+scene)
        masks[scene]=(data['variants'],data['masks'])
    for mesh in direct:
        scene,guid=donors[mesh]
        if scene not in masks:
            continue
        names,layers=masks[scene]
        hidden=[scene+'/'+name for i,name in enumerate(names) if not layers[guid] & (1<<i)]
        if hidden:
            assets[mesh]['mapHidden']=hidden
    # La Casa tiene sector propio en FrostRoles. Para los demás edificios
    # distinguir la plantilla donante de otras que reutilizan la misma fachada.
    buildings={}
    for guid,card in cards.items():
        base=card['models'][0][0]
        name=card['template']
        if name!='House' and not (base in lots and assets[base]['source']==name):
            continue
        role='Vivienda' if name in ('Tent','Bunkhouse','House') else 'Construcción'
        row=refs[guid]
        body=codec.decode_template(frost.load(row),row)['body']
        # Seguir los reemplazos de la malla principal. Las ruinas, accesorios y
        # modelos de obra de una misma carpeta no heredan la función del edificio.
        variants={v['Source compound'] for group in body['Components']
                  if group['$type']=='FrostpunkCompoundElementReplacerComponentTemplate'
                  for v in c.scenes.entities.atlas.walk(group) if 'Source compound' in v}
        for variant in variants|{guid}:
            row=refs[variant]
            part=body if variant==guid else codec.decode_template(frost.load(row),row)['body']
            main,=[v for v in c.scenes.entities.atlas.walk(part) if v['$type']=='CompoundTemplateElement'
                   and v['Name'].lower().lstrip('~') in ('mesh','mesh_one')]
            mesh=frost.key(main['Template name'].lower().replace('\\','/')+'.binarytemplate')
            c.check(mesh in meshes and (variant!=guid or mesh==base)
                    and buildings.setdefault(mesh,(role,guid))==(role,guid),'Variante ambigua · '+name)
    c.check(len(set(buildings.values()))==14 and lots.keys()<=buildings.keys(),'Sectores de FrostMaps')
    groups={'Naturaleza':'Naturaleza','Ambiente':'Ambiente','Infraestructuras':'Infraestructura'}
    for mesh in meshes.keys()-direct:
        entry=assets[mesh]
        row=refs[meshes[mesh]]
        raw=frost.load(row)
        body=c.spatial.graphics.decode_template(raw,row,codec)
        components={v['$type'] for v in body['Components']}
        if any(abs(point[axis])>10000 for point in body['Static bounding box'] for axis in (0,2)):
            # FrostMaps verifica la huella local antes de aplicar la escala.
            entry['mapLimit']='La huella supera el límite de FrostMaps.'
            continue
        if 'GraphMeshComponentTemplate' in components:
            # La instancia estática no genera Graph entity ni sus vértices.
            entry['mapLimit']='Requiere un grafo de contorno.'
            continue
        if 'LightProbeComponentTemplate' in components and b'MeshSolidDebugView' in raw[body['$end']:]:
            entry['mapLimit']='Sonda visible solo en depuración.'
            continue
        if 'EntityArrangerComponentTemplate' in components:
            entry['mapWarning']='Distribuidor de sondas de luz.'
        if components & {'FrostpunkStreetWorkComponentTemplate','FrostpunkCellOccupierComponentTemplate'}:
            entry['mapWarning']='Control de obra de calle.'
        kind,key=buildings.get(mesh,(groups.get(entry['group'],'Decoración'),''))
        entry['mapRole']=dict(kind=kind,template=key)


# Estas entradas se cargan al colocarlas. El atlas inicial mantiene su tamaño.
BUILDING_NAMES = {
    'house':'Casa', 'tent':'Carpa', 'bunkhouse':'Barracón', 'generator':'Generador',
    'prison':'Cárcel', 'docks':'Muelles', 'stockpiles':'Almacén', 'carehouse':'Hospicio',
    'steamcoalmine':'Mina de carbón a vapor', 'coalmine':'Mina de carbón',
    'advancedcoalmine':'Mina de carbón avanzada', 'medicalpost':'Puesto médico',
    'cookhouse':'Cocina', 'infirmary':'Enfermería', 'factory':'Fábrica',
    'gatheringpost':'Puesto de recolección', 'resourcedepot':'Depósito de recursos',
    'sawmill':'Aserradero', 'steamsawmill':'Aserradero a vapor', 'beacon':'Baliza',
    'publichouse':'Taberna', 'bridge':'Puente', 'docksfishing':'Puerto de pescadores',
    'cathedral':'Catedral', 'steelworks':'Fundición', 'steamhub':'Centro de vapor',
    'hunterslodge':'Cabaña de cazadores','inventorshouse':'Taller','walldrill':'Perforadora',
    'brazier':'Brasero','foodplantation':'Invernadero','snowpit':'Fosa de nieve',
    'cemetery':'Cementerio','coalthumper':'Tambor de extracción','guardpost':'Puesto de guardia',
    'largewarehouse':'Almacén grande','mechanizedhunters':'Plataforma de cazadores'
}

def describe(path,label):
    parts=path.split('/')
    group,icon,kind='Decoración','cube','city'
    title=label.replace('_',' ')
    if path.startswith('graphics/buildings/'):
        group,icon='Construcciones','building.2.fill'
        base=BUILDING_NAMES.get(parts[2])
        if base:
            if label=='BLD_House_001_LV1':title=base
            elif label.startswith('BLD_House_001_LV1_0'):title=base+' · Variante '+label[-1]
            else:
                variant=re.sub(r'^BLD_[^_]+_','',label).replace('destroyed','ruinas').replace('construction','obra')
                title=base+' · '+variant.replace('_',' ')
    elif path.startswith('graphics/resources/'):
        group,icon='Recursos','cube.fill'
    elif path.startswith('graphics/characters/'):
        group,icon='Personajes','person.2.fill'
        if label=='CHR_automaton_00':title='Autómata'
    elif path.startswith(('graphics/snowmetlquads/','graphics/effects/','graphics/lights/')):
        group,icon='Ambiente','snowflake'
    elif path.startswith('graphics/environment/'):
        group,icon='Naturaleza','mountain.2.fill'
        if 'tree' in path:kind='forest'
    elif path.startswith(('system/','#liquidengine/','graphics/tests/','graphics/primitives/','ui/')):
        group,icon='Auxiliares','wrench.and.screwdriver'
    return title[:100],group,icon,kind

def complete(atlas,folder,result):
    import base64,sqlite3
    from contextlib import closing
    import campaigns as c
    models=folder/'Models'
    models.mkdir()
    with closing(c.spatial.frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        paths=dict(db.execute('select id,path from template where kind=1 and id is not null'))
        codec=c.scenes.entities.Codec(c.scenes.profile.schema())
        palette=c.Palette(db)
        # El visor solicita el relieve solo para las piezas visibles. Las variantes
        # que comparten material reutilizan el mismo archivo de imagen.
        for row in c.spatial.graphics.inventory(db):
            if row['kind']!=1:continue
            key=row['id']
            if key in result:continue
            if key not in atlas['meshes']:
                mesh=c.geometry(row,codec,palette,preview=True)
                mesh['relief']={k:palette.normals[k] for _,_,k in mesh['parts'] if k in palette.normals}
                (models/(key+'.json')).write_text(json.dumps(mesh,allow_nan=False,separators=(',',':')))
            name,group,icon,kind=describe(paths[key] or '',row['label'])
            result[key]=dict(id=key,name=name,group=group,icon=icon,kind=kind,
                parts=[[key,[1,0,0,0,1,0,0,0,1,0,0,0]]],source=row['label'],external=key not in atlas['meshes'])
        for key,data in palette.images.items():
            (models/(key+'.image')).write_bytes(base64.b64decode(data,validate=True))
        c.check(set(paths)<=result.keys(),'Faltan modelos del índice local')
        print(len(paths),'mallas de Steam con ficha en Objetos',flush=True)
