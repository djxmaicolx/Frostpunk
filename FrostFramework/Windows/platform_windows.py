"""Perfil de Steam 20303936. El núcleo común sigue siendo dueño de los formatos."""
from copy import deepcopy
import os
from pathlib import Path
import re
import stat
import struct
import sys
import zlib

import city_windows as win
import bridge_windows
from city_windows import INDEX, PANEL, MAIN, direct, read
import integration as api
from integration import require, sha
import gameplay_resources as gp
import frost_ui
import frostcity
import frostmaps
import frostmenu
import frostupdates
import frostconfig
import menu_recipe
import menu_templates
import mods
import tree_gameevents
import ui

READY='FROST FRAMEWORK · READY'
# Donantes ausentes del catálogo de Steam 20303936. No reemplazar con otro modelo.
UNAVAILABLE_ASSETS={
    '149b44e7':'d0dbc658a93bb8accc4444c0c4a12a47',
    '8461098c':'c7633bd6ddca97bde94f5a17bfca4480',
    '8e219341':'d0dbc658a93bb8accc4444c0c4a12a47',
    'b4c427ef':'883b9338103053b2d24f11be0cf6fab3',
}
MENU={PANEL:win.BASE[PANEL],menu_templates.SELECTOR:menu_templates.ENDLESS,
      0x27f609fb:'b8e6987cb40d4c77d4d1f4499c81785dd3241b8c35b7819f0da262f58623bee6',
      0xfee9c48e:'9351832a45ddaf1f3d0efa7945812a5e6b4c533cdd57250d6273606a724876ff',
      **dict([frost_ui.INPUT,frost_ui.CITY])}
DIFF=api.parse_json(read(Path(__file__).with_name('Steam20303936.json'),32768))
DIFF.update({
    '3763b071':['templates',win.BASE[PANEL],'004de70cf8a7d4a51bf28e6b3dae35b02ae83291ada9dd4f611fb3b3233ab426'],
    'faae2b7c':['templates','9b1623b885c5463a1f5d594ec34ca23a38fa1b307881ab733426078257ccce23',
                'b5512259740a775d453327ad43dd05e24de8b8dc4fcd62e3a56d05ef05428918']})
MAC_INDEX={'common':'ab525e3d02bd8bbff5dbc0d77cdbea76f797f6319aba81250e6311bf6f884f9a',
           'templates':'e3745cf6a8ddcb3572d3fd4851e042c51a1b88f2328f458a81383225b248d434',
           'localizations':'3f328f81c46cb65eef9d736be1f1e786bc8028c1cd4914dbc24d019984b3b271',
           'scenes':'9030fc5e819e65784f84cd254733f57c1f2f68d00d37b3d8bda8c5601b139534',
           'textures-s3':frost_ui.TEXTURE_INDEX}


def append_log(home,component,message,run,level,limit):
    """Un único escritor por sesión. No seguir enlaces ni puntos de reanálisis."""
    from datetime import datetime
    folder=direct(Path(home),True)/'Logs'
    folder.mkdir(exist_ok=True)
    path=direct(folder,True)/'FrostFramework.log'
    if os.path.lexists(path):
        require(direct(path).lstat().st_nlink==1,'LOG_LINK')
    stamp=datetime.now().astimezone().isoformat(timespec='milliseconds')
    line=f'{stamp}  {level:6}  {run[:8] or "--------"}  [{component}] {message}\n'.encode('utf-8','replace')
    with path.open('a+b') as out:
        info=os.fstat(out.fileno())
        require(info.st_nlink==1 and os.path.samestat(info,direct(path).stat()),'LOG_CHANGED')
        if info.st_size+len(line)>limit:
            out.seek(-limit//2,os.SEEK_END)
            tail=out.read().partition(b'\n')[2]
            out.truncate(0)
            out.write(tail)
        out.write(line)
    return path


def verify_signature(public,signature,message):
    """Validar la firma del manifiesto mediante las bibliotecas de Windows."""
    import base64
    import ctypes as c
    import hashlib
    lines=public.strip().splitlines()
    if lines[0]!=b'-----BEGIN PUBLIC KEY-----' or lines[-1]!=b'-----END PUBLIC KEY-----':
        return False
    der=base64.b64decode(b''.join(lines[1:-1]),validate=True)
    crypt=c.WinDLL('crypt32')
    bcrypt=c.WinDLL('bcrypt')
    size=c.c_ulong()
    # X509_ASN_ENCODING, X509_PUBLIC_KEY_INFO. El búfer pertenece a Python.
    decode=crypt.CryptDecodeObjectEx
    decode.argtypes=[c.c_ulong,c.c_void_p,c.c_char_p,c.c_ulong,c.c_ulong,c.c_void_p,
                     c.c_void_p,c.POINTER(c.c_ulong)]
    args=(1,8,der,len(der),0,None)
    if not decode(*args,None,c.byref(size)) or not 0<size.value<=65536:
        return False
    info=c.create_string_buffer(size.value)
    if not decode(*args,info,c.byref(size)):
        return False
    key=c.c_void_p()
    if not crypt.CryptImportPublicKeyInfoEx2(1,info,0,None,c.byref(key)):
        return False
    try:
        algorithm=c.c_wchar_p('SHA256')
        digest=hashlib.sha256(message).digest()
        return bcrypt.BCryptVerifySignature(key,c.byref(algorithm),digest,len(digest),
                                             signature,len(signature),2)==0
    finally:
        bcrypt.BCryptDestroyKey(key)


def safe_path(root,relative):
    require(api.canonical(relative) and not set('\\:').intersection(relative),'Ruta de mod inválida.')
    p=direct(Path(root).absolute(),True)
    parts=relative.split('/')
    for i,part in enumerate(parts):
        require(not part.endswith((' ','.')) and not re.fullmatch(
            r'(?i)(?:aux|con|prn|nul|com[0-9]|lpt[0-9])(?:\..*)?',part),'Nombre de dispositivo.')
        p=p/part
        if os.path.lexists(p):
            require(not getattr(p.lstat(),'st_file_attributes',0)&0x400 and not p.is_symlink(),
                    'Ruta indirecta · '+part)
            if i<len(parts)-1:direct(p,True)
    return p


def read_verified(path,required_mode=None,max_bytes=2097152,*,distributed=False):
    path=direct(Path(path))
    before=path.lstat()
    # Un gestor puede desplegar los ficheros de distribución mediante enlaces
    # físicos. Solo se leen. Mantener el rechazo en las entradas de usuario.
    profile=path.parent==Path(__file__).parent and path.suffix=='.json'
    require((before.st_nlink==1 or distributed or profile) and required_mode is None,
            'Archivo compartido · '+path.name)
    raw=read(path,max_bytes)
    after=path.lstat()
    fields=lambda s:(s.st_dev,s.st_ino,s.st_size,s.st_mtime_ns,s.st_nlink)
    require(fields(before)==fields(after) and len(raw)==before.st_size,'Lectura inestable · '+path.name)
    return raw,dict(sha256=sha(raw),bytes=len(raw),mode=stat.S_IMODE(before.st_mode))


# Colección Templates de cada ResourceList en Steam 20303936. check_core
# vuelve a medir cada límite sobre los miembros originales verificados.
PRELOAD={
  "2c9fbdd3": [51965, 94957],
  "1f35b360": [42977, 104291],
  "23e6ec67": [50041, 90001],
  "3e285c0c": [72931, 137098],
  "adb27476": [60530, 122671],
  "d371b355": [56498, 111831],
  "779506cb": [71725, 135989],
  "0d4d8ac6": [60897, 109466],
  "42e11c68": [53252, 98374],
  "f2c2d27c": [66190, 129893],
  "53d5237a": [56392, 113019],
  "d2d83e22": [48820, 105692],
  "cd91dce6": [77405, 188852],
  "7acf64a6": [70932, 128313]
}

# En Al límite, los cuerpos de estas siete entidades empiezan 28 bytes después.
# Se comprueban por GUID y posición, no por el desplazamiento de otra edición.
POINTS={'0a7404fed5fc8db0ca4e9fff8295c583':331467,'1e36a6bc1bb65a8c2b48dc5c76a6730f':326446,
        '2addd6acbc050888f149ba2fd744b275':330567,'5fb1837a31a96b89a74b333378c53bf4':334367,
        '9d66eb3e75dd0dafc0455488bc41c41a':327566,'bd7b216b5c5119aa104e51f7c8bce8b9':333027,
        'f9e9a66c43c020a7c6421225a13ed520':328466}


# Estos valores proceden del perfil de Steam 20303936, no del formato del mod.
ARCHIVE_LIMIT=64*1024**2
SESSION_LIMIT=128*1024**2
scenario_groups=True


def local_profile(name,data):
    if name=='MapProfile.json':
        points=data['points']['5c086a66']
        require(all(points[key]+28==at for key,at in POINTS.items()),'MAP_POINTS_ORIGIN')
        points.update(POINTS)
        require({city['reslist'][0] for city in data['cities'].values()}==PRELOAD.keys(),'CITY_LIST_ORIGIN')
        for city in data['cities'].values():
            city['reslist'][1:]=PRELOAD[city['reslist'][0]]
    else:
        require(name=='EndlessProfile.json','PROFILE_NAME')
    origin=data['indices']
    require(all(MAC_INDEX.get(k)==v for k,v in origin.items()),'PROFILE_ORIGIN')
    return dict(data,origin_indices=origin,indices={k:INDEX[k] for k in origin})


def profile(source):
    # No modificar las huellas elegidas por un manifiesto de actualización.
    origin=source.get('origin_indices')
    if origin is not None:
        require(origin and source['indices']=={k:INDEX.get(k) for k in origin},'Índices locales incompatibles.')
    elif all(INDEX.get(k)==v for k,v in source['indices'].items()):
        return source
    else:
        origin=source['indices']
    require(all(MAC_INDEX.get(k)==v for k,v in origin.items()),'Perfil desconocido.')
    return dict(source,indices=INDEX,members={k:DIFF.get(k,v) for k,v in source['members'].items()})


def read_member(home,family,ident):
    """Leer bajo demanda un miembro original de Steam 20303936 verificado por índice."""
    require(family in ('common','templates','localizations'),'CONFIG_FORBIDDEN_FAMILY')
    base,occupied=current
    require(ident in occupied.get(family,()),'CONFIG_MISSING_MEMBER %s/%08x'%(family,ident))
    if ident in base:
        return base[ident]
    root=home.parent
    idx=read(root/(family+'.idx'),2*1024*1024)
    require(sha(idx)==INDEX[family] and idx.startswith(gp.HEADER) and
            len(idx)==11+gp.ENTRY.size*int.from_bytes(idx[3:11],'little'),
            'CONFIG_INVALID_INDEX '+family)
    found=None
    with direct(root/(family+'.dat')).open('rb') as stream:
        length=os.fstat(stream.fileno()).st_size
        for key,size,expanded,offset,flag in gp.ENTRY.iter_unpack(idx[11:]):
            if key!=ident:continue
            require(found is None and flag==1 and 0<size<=gp.LIMIT and
                    0<expanded<=gp.LIMIT and offset+size<=length,
                    'CONFIG_INVALID_MEMBER %s/%08x'%(family,ident))
            stream.seek(offset)
            raw=stream.read(size)
            require(len(raw)==size,'CONFIG_INVALID_MEMBER %s/%08x'%(family,ident))
            codec=zlib.decompressobj(31)
            body=codec.decompress(raw,expanded+1)
            require(not codec.unused_data and not codec.unconsumed_tail and len(body)==expanded,
                    'CONFIG_INVALID_GZIP %s/%08x'%(family,ident))
            found=body
    require(found is not None,'CONFIG_MISSING_MEMBER %s/%08x'%(family,ident))
    return found


def city(home,payload,path,digest,name):
    base,occupied=current
    data,labels=frostcity.read(path,digest,name)
    original={'templates':{0xfdf27723:base[0xfdf27723]},
              'common':{k:base[k] for k in (0x10c5b7d5,0xe4b887d4)}}
    def steel(catalog):
        return frostmaps.steel_templates(lambda key:base[int(key,16)],windows=True)
    return frostcity.compose(payload,data,labels,name,original,occupied,base[0x93d6426a],steel,windows=True)


def badge(raw):
    tree=ui.parse(raw)
    require(ui.serialize(tree)==raw,'Menú incompatible.')
    frame,=[n for n in ui.walk(tree['screen']) if n['name']=='FRAME']
    require(not any(n['name']=='FF_READY' for n in ui.walk(frame)),'Indicador duplicado.')
    label=deepcopy(next(n for n in ui.walk(frame) if n['name']=='MENU_OPTION_TEXT'))
    label.update(name='FF_READY',offset=-1000000,children=[],presets=[],sounds=[],events={},animations=[])
    style={**menu_templates.LABEL_STYLE,
           'Position':[164,28,0,20],'Size':[304,32,0,0],'Text':READY,'Font size':17,
           'Vertical alignment':2,'Ignore layout':True,'Adjust width':False,
           'Color':'ffffffff0000803f','Bottom color':'ffffffff0000803f',
           'Character spacing':1.0,'Shadow position':[1.5,2,0,0]}
    for key,value in style.items():
        menu_recipe.assign(label,key,value)
    frame['children'].append(label)
    result=ui.serialize(tree)
    check=ui.parse(result)
    saved,=[n for n in ui.walk(check['screen']) if n['name']=='FF_READY']
    require(ui.serialize(check)==result and check['guid']==tree['guid'] and
            all(saved['properties'][key]['value']==value for key,value in style.items()),
            'Error al verificar READY.')
    return result


def seed_buildings(payload,rows,*,composer):
    """Steam ya contiene la tabla equivalente a Frost162. No instalar el parche de Mac."""
    import frostbuilding as fb
    profile=api.read_json(Path(__file__).with_name('BuildingWindows.json'))
    source=gp.members(current_home,profile,dict.fromkeys(profile['members'],[]))
    require(set(source['common'])=={fb.BUILDINGS} and len(source['localizations'])==12,
            'TYPES_WINDOWS_PROFILE')
    # Las plantillas se derivan de originales de huella cerrada. Un Update
    # que sustituya una base impediría conservar ese cambio en el nuevo tipo.
    types=fb.profile_data()['types']
    require(not any(composer.has_base_update('templates',int(types[row['base']]['member'],16))
                    for row in rows),'TYPES_UPDATE_CONFLICT')
    common=payload.setdefault('common',{})
    require(fb.BUILDINGS not in common or ('common',fb.BUILDINGS) in getattr(composer,'config_entries',{})
            or composer.has_base_update('common',fb.BUILDINGS),'TYPES_WINDOWS_CONFLICT')
    common.setdefault(fb.BUILDINGS,source['common'][fb.BUILDINGS])
    languages=payload.setdefault('localizations',{})
    names={('buildings/ff'+row['id']+'/'+field).encode() for row in rows for field in ('name','description')}
    for key,value in source['localizations'].items():
        current=languages.setdefault(key,value)
        if current!=value:
            require(not any(k.lower() in names for _,k,_ in fb.lang.parse_lang(current)),
                    'BUILDING_TEXT_CONFLICT')


def native_target(folder,spec):
    # La cabecera sigue siendo compatible con el lector Mac de 0.6.
    if 'windows' not in spec:
        return spec
    target=spec['windows']
    require(isinstance(target,dict) and set(target)=={'game_uuid','sha256'}
            and target['game_uuid']==win.EXE and isinstance(target['sha256'],str)
            and mods.HASH.fullmatch(target['sha256']),'Destino Windows inválido.')
    mods.validate(spec,'381A9DB7-5849-39B1-85BC-208861544E41')
    require('panel' not in spec and 'tool_sha256' not in spec,'Panel de plataforma incompatible.')
    mac,info=read_verified(safe_path(folder,'mod.dylib'),max_bytes=mods.MAX_BINARY)
    require(mac[:4]==bytes.fromhex('cffaedfe') and info['sha256']==spec.get('sha256'),
            'Paquete universal incompleto o modificado.')
    return dict(spec,**target)


def native_package(folder,spec,digest):
    spec=native_target(folder,spec)
    mods.validate(spec,win.EXE)
    require('tool_sha256' not in spec,'Panel de plataforma incompatible.')
    binary,record=read_verified(safe_path(folder,'mod.dll'),max_bytes=4*1024**2)
    require(record['sha256']==spec.get('sha256'),'DLL modificada.')
    return spec,binary,digest


def stage_native(output,slot,folder,spec,binary):
    require(slot==len(output) and slot<16,'Identidad o límite de DLL.')
    require(64<=len(binary)<=4*1024**2 and binary[:2]==b'MZ','DLL modificada.')
    at=struct.unpack_from('<I',binary,60)[0]
    require(at+26<=len(binary) and binary[at:at+6]==b'PE\0\0d\x86'
            and struct.unpack_from('<H',binary,at+24)[0]==523
            and struct.unpack_from('<H',binary,at+22)[0]&8192,'Se requiere DLL x64.')
    if 'panel' in spec:
        from panel_host import verify_panel
        output.panels[slot]=verify_panel(folder,spec['panel'])
    if 'mapDocuments' in spec:
        require(spec['mapDocuments']=='FrostMapDocuments/1' and output.documents is None,
                'MAP_DOCUMENTS_CONFLICT')
        output.documents=slot
    output.append((folder.name,binary))


def discover(home):
    direct(home/'Mods',True)
    menus,plugins,packages=[],SessionPlugins(),[]
    plugins.panels={}
    plan=mods.prepare(home,plugins,None,win.EXE,menus,packages)
    plugins.skipped=plan['skipped']
    return packages,menus,plugins


class SessionPlugins(list):
    name='Active'
    behaviors=None
    scenarios=None
    documents=None


def supports_building_sheet():
    # initialize valida los originales de Steam antes de descubrir los mods.
    # prepare coteja además la DLL instalada con el manifiesto del paquete.
    return globals().get('current') is not None and api.platform_io is sys.modules[__name__]


def initialize(root,home):
    global current,current_home
    current=None
    current=win.originals(root)
    current_home=home
    api.platform_io=sys.modules[__name__]
    mods.NATIVE=mods.WINDOWS_NATIVE
    menu_recipe.BASE=MENU[PANEL]
    frost_ui.TEXTURE_INDEX=INDEX['textures-s3']
    # GameEvents de Steam 20303936 añade esta condición con un GUID de estatua.
    tree_gameevents.CONDITIONS['FrostpunkStatueIsActiveExpression']={'statue':'id'}


def prepare(root,home):
    require(home.parent==root,"La carpeta del framework no corresponde al juego.")
    initialize(root,home)
    base,_=current
    updates=frostupdates.load(home,'1.6.2')
    packages,menus,plugins=discover(home)
    compiled=gp.compile_content(home,packages,base_updates=updates,native_menus=menus)
    payload,report=frostupdates.compose(updates,compiled)
    if plugins.skipped:
        report['skipped']=plugins.skipped
    panels=payload.setdefault('templates',{})
    panels[PANEL]=badge(panels.get(PANEL,base[PANEL]))
    report['menu_template_sha256']=sha(panels[PANEL])
    common=payload.setdefault('common',{})
    require(MAIN not in common,'GameMain reservado.')
    common[MAIN]=base[MAIN]+bridge_windows.bootstrap()+b'\ngLua:ExecuteFile("FrostFramework/Bootstrap/entry", "project");\n'
    from release import RELEASE
    meta=api.parse_json(read_verified(home/'Package.json',distributed=True)[0])
    require(meta['release']==RELEASE,'Versión incoherente.')
    for name in ('Bootstrap/entry.lua','Bootstrap/options.lua','loader.lua','Core/Core.lua',
                 'Core/Content.lua','Core/HookManager.lua','Core/Logger.lua','Core/LifecycleManager.lua',
                 'Bridge/bridge.lua','Bridge/session.lua'):
        require(read_verified(safe_path(home,name),distributed=True)[1]['sha256']==meta['files']['FrostFramework/'+name],
                'Script alterado · '+name)
    report['native']=[name for name,_ in plugins]
    report['menus']=[m['prefix'] for m in menus]
    binaries=SessionPlugins(raw for _,raw in plugins)
    binaries.panels=plugins.panels
    binaries.documents=plugins.documents
    if plugins.documents is not None:
        report['mapDocuments']={'schema':'FrostMapDocuments/1','slot':plugins.documents}
    if 'behaviors' in report:
        data=mods.behavior_plan(packages)
        require(data and sha(data)==report['behaviors'] and len(binaries)<16,'BEHAVIOR_CHANGED')
        dll,digest=read_verified(safe_path(home,'Runtime/Behaviors.dll'),distributed=True)
        require(digest['sha256']==meta['files']['FrostFramework/Runtime/Behaviors.dll'],'BEHAVIOR_PLUGIN')
        if 'buildingSheet' in report:
            require(b'BEHAVIOR SHEET 58 READY' in dll,'BUILDING_SHEET_PLUGIN')
        binaries.append(dll)
        binaries.behaviors=data
    if 'scenarioGroups' in report:
        from selector_windows import encode_groups
        require(len(binaries)<16,'SCENARIO_GROUP_PLUGIN_LIMIT')
        data=encode_groups(report['scenarioGroups'])
        dll,record=read_verified(safe_path(home,'Runtime/ScenarioGroups.dll'),distributed=True)
        require(record['sha256']==meta['files']['FrostFramework/Runtime/ScenarioGroups.dll'],'SCENARIO_PLUGIN')
        binaries.append(dll)
        binaries.scenarios=data
    return win.pack(payload),report,binaries
