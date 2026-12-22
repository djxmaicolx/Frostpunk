"""Adaptación privada de la instalación de referencia al perfil de Mac. Solo datos."""
import re
import struct
import zlib
from unittest.mock import patch

from verify_162 import arc, check, gameevents, member
import scene_codec as graphics
import monument
import patchnotes
import scenarios
from archive_tables import parse_catalog, encode_catalog

STATUE = '63fb8ae8eb540cbff341e6ec8bf6b404'
SMOKE = 'graphics/effects/destructionsfx/sfx_pipefoundry_chimney_inactive.binarytemplate'
TEMPLATES = {'Statue','BLD_Statue','BLD_Statue_Construction','SFX_SnowCap_92_Statue',
             'SCM_92_Statue_01','SCM_92_Statue_03','SCM_92_Statue_04','SCM_92_Statue_05',
             'SFX_Monument','SFX_Monument_space','SFX_Monument_MainMenu','SFX_Monument_space_MainMenu'}
STORIES = {'DEFAULT','TechHaven','REFUGEES','WINTERHOME','BUILDERS','Reconquest'}


def economy(raw,codec):
    # ApplyDifficultySettings recorre incluso los controles ocultos. Conservar
    # un selector que escriba cada ajuste una vez, incluida la estación de otoño.
    ui = codec.parse(raw,'FrostpunkUIConfig')
    sliders = ui['DifficultySliders']
    regular, autumn = sliders[1:3]
    check(len(sliders)==6 and 'Definition475/' in regular['DifficultyName'] and
          'Definition019/' in autumn['DifficultyName'] and
          regular['Invisible in scenarios']==autumn['Visible in scenarios']==['0ceac2f7219f89964a45446bc21662c6'],
          'Perfil de dificultad')
    for a,b in zip(regular['Difficulty levels'],autumn['Difficulty levels']):
        check(len(a['Difficulty'])==6 and a['Difficulty']==b['Difficulty'][:-1], 'Economía distinta')
        a['Difficulty']=b['Difficulty']
    regular['Invisible in scenarios']=[]
    sliders.remove(autumn)
    result=codec.encode(ui['$type'],ui)
    check(len(codec.parse(result,ui['$type'])['DifficultySliders'])==5,'Selector de Economía')
    return result


def inactive(raw,codec):
    row=dict(id=SMOKE,key=raw[:16].hex(),kind=7)
    body=graphics.decode_template(raw,row,codec)
    effects=body['Element definitions']['Element definitions']
    smoke,=[e for e in effects if e.get('Description')=='Smoke_Gentle']
    check(smoke['Particle template']=='014d6a7688a577abd045692802300d4d' and len(effects)==4,
          'Emisor inesperado')
    effects.remove(smoke)
    target=raw[:24]+codec.encode(body['$type'],body)
    check(len(graphics.decode_template(target,row,codec)['Element definitions']['Element definitions'])==3,
          'Efectos del taller')
    return target


def start_event(raw,reference,scenarios_raw):
    # La condición nativa de Windows no existe en 1.6.1. Conservar solo
    # el disparador de nueva partida, la exclusión de campañas y su efecto.
    with patch.dict(gameevents.CONDITIONS,FrostpunkStatueIsActiveExpression={'statue':'id'}):
        model=gameevents.parse(reference)
    found=[]
    for group in model['directories']:
        for event in list(group['entries']):
            if event['name']=='DebugUnlockStatue':
                group['entries'].remove(event)
            elif event['name']=='Unlock Statue':
                found.append(event)
    event,=found
    gate,exclude=event['conditions']
    excluded={s['id'] for s in scenarios.parse(scenarios_raw)['scenarios'] if s['name'] in STORIES}
    check(gate['kind']=='FrostpunkStatueIsActiveExpression' and exclude['operator']==0 and
          len(excluded)==len(exclude['children'])==6 and
          {e['scenario'] for e in exclude['children'] if e['negate']}==excluded and
          [e['kind'] for e in event['triggers']]==['FrostpunkGameStartedEventTrigger'],'Ámbito del monumento')
    event['conditions']=[exclude]
    check([x['kind'] for x in event['effects']]==['FrostpunkAddUnlockEffect'], 'Efecto de desbloqueo')
    event['effects'].append(dict(kind='FrostpunkCreateMessageEffect',codec='effect',
                                 message=monument.CLAIM_ID,context=True))
    data=gameevents.serialize(model)
    check(gameevents.serialize(gameevents.parse(data))==data and b'StatueIsActive' not in data and
          b'DebugUnlockStatue' not in data,'Evento no compatible')
    for folder in model['directories']:
        if event in folder['entries']:
            folder['entries'].remove(event)
    check(gameevents.serialize(model)==raw,'Eventos ajenos')
    return data


def texture(pack,key):
    dat,index=pack
    (stored,size,offset,flag),=index[key]
    check(flag==1 and 0<stored<=64*1024**2 and 0<size<=64*1024**2,'Perfil de textura')
    with dat.open('rb') as f:
        f.seek(offset)
        block=f.read(stored)
    decoder=zlib.decompressobj(31)
    raw=decoder.decompress(block,size+1)
    check(len(block)==stored and len(raw)==size and not decoder.unused_data and not decoder.unconsumed_tail,
          'Textura incompleta')
    return raw


def order_directory(node,names):
    # FindSubdir y FindStub hacen búsquedas binarias con strcasecmp.
    # La tabla global tiene otro orden, determinado por SimpleGUID::Cmp.
    node['children'].sort(key=lambda child:child['name'].encode('ascii').lower())
    node['keys'].sort(key=lambda key:names[key])
    for child in node['children']:
        order_directory(child,names)


def assets(mac,windows,codec,add_file):
    left,right=[arc.read_index(root/'templates.idx') for root in (mac,windows)]
    base=parse_catalog(member(left,'templateinfo.bin'))
    ref=parse_catalog(member(right,'templateinfo.bin'))
    extra=[e for e in ref['entries'] if e['name'] in TEMPLATES]
    check(len(extra)==len(TEMPLATES) and {e['name'] for e in extra}==TEMPLATES,'Plantillas incompletas')
    available={e['key'] for e in base['entries']}
    check(not available.intersection(e['key'] for e in extra),'GUID ocupado')
    textures={patchnotes.ART}
    for e in extra:
        folder,=e['folders']
        node=base['root']
        for part in folder.split('/')[1:]:
            matches=[c for c in node['children'] if c['name']==part]
            if not matches:
                check(part=='Statue','Carpeta no prevista')
                matches=[dict(name=part,keys=[],children=[])]
                node['children'].extend(matches)
            node,=matches
        node['keys'].append(e['key'])
        name=(folder.split('/',1)[1]+'/'+e['name']+'.binarytemplate').lower()
        raw=member(right,name)
        row=dict(e,id=name)
        if e['kind']==1281:
            obj=codec.decode_template(raw,row)
            check(e['key']==STATUE and codec.serialize(obj)==raw,'Entidad del monumento')
            monument.static_building(obj['body'],member(arc.read_index(mac/'common.idx'),'componentsets.bin'),codec)
            raw=codec.serialize(obj)
            check(codec.serialize(codec.decode_template(raw,row))==raw,'Reconstrucción de Statue')
            parts=[p for g in obj['body']['Element groups']+[obj['body']] for p in g['Elements']]
            check(sum(p['Name']=='CollisionBox' for p in parts)==1,'Colisión del monumento')
            for p in parts:
                k=arc.murmur2((p['Template name'].lower()+'.binarytemplate').encode())
                check(k in left[1] or p['Template name'].split('/')[-1] in TEMPLATES,'Dependencia ausente')
        else:
            body=graphics.decode_template(raw,row,codec)
            check(raw[:24]+codec.encode(body['$type'],body)==raw[:body['$end']],'Plantilla gráfica')
        for s in re.findall(rb'[A-Za-z0-9_ ./\\-]+\.dds',raw,re.I):
            textures.add(s[:-4].lower().replace(b'\\',b'/')+b'.texture')
        add_file('templates',arc.murmur2(name.encode()),raw,False)
    base['entries'].extend(extra)
    base['entries'].sort(key=lambda e:bytes.fromhex(e['key'])[::-1])
    order_directory(base['root'],{e['key']:e['name'].encode('ascii').lower() for e in base['entries']})
    target=encode_catalog(base)
    check(encode_catalog(parse_catalog(target))==target,'Catálogo de Mac')
    add_file('templates',arc.murmur2(b'templateinfo.bin'),target,True)
    local,other=[arc.read_index(root/'textures-s3.idx') for root in (mac,windows)]
    added=0
    for name in sorted(textures):
        key=arc.murmur2(name)
        if key not in local[1]:
            check(key in other[1] and (b'/statue/' in name or b'/monument' in name),str(name))
            add_file('textures-s3',key,texture(other,key),False)
            added+=1
    check(added==17,'Texturas del monumento')
    # Icono 14,5 del atlas compartido de construcción.
    key=0xb97ba46d
    before,after=texture(local,key),texture(other,key)
    check(len(before)==len(after) and before[:144]==after[:144],'Atlas incompatible')
    # En niveles menores de 64x32 un bloque BC3 abarca varios iconos.
    icon=bytearray(before)
    pos=144
    for i in range(13):
        width,height,size=struct.unpack_from('<HHI',before,16+8*i)
        if width>=64:
            stride=width//4*16
            tile=width//64
            for y in range(5*tile,6*tile):
                start=pos+y*stride+14*tile*16
                stop=start+tile*16
                icon[start:stop]=after[start:stop]
        pos+=size
    check(pos==len(icon) and icon!=before,'Icono del monumento')
    add_file('textures-s3',key,bytes(icon),True)


ACTIVE_SMOKE = 'graphics/effects/buildings/charcoalkiln/sfx_pipefoundry_smoke_01_001.binarytemplate'


def smoke_curve(raw,reference,codec):
    row=dict(id=ACTIVE_SMOKE,key=raw[:16].hex(),kind=7)
    body=graphics.decode_template(raw,row,codec)
    item,=[e for e in body['Element definitions']['Element definitions'] if e.get('Description')=='FeatherySmoke']
    rate=item['Spawn rate multiplier']
    check(not rate['Envelope enabled'] and [k[0] for k in rate['Keys']]==[0,1,1,0] and
          rate['Constant value'][0]==1.5, 'Emisor activo inesperado')
    rate['Envelope enabled']=True
    data=raw[:24]+codec.encode(body['$type'],body)
    check(data==reference and sum(a!=b for a,b in zip(data,raw))==1, 'Cambio de humo adicional')
    return data
