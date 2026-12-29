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


def register_types(payload,rows):
    """Steam ya contiene la tabla equivalente a Frost162. No instalar el parche de Mac."""
    import frostbuilding as fb
    profile=api.read_json(Path(__file__).with_name('BuildingWindows.json'))
    source=gp.members(current_home,profile,dict.fromkeys(profile['members'],[]))
    require(set(source['common'])=={fb.BUILDINGS} and len(source['localizations'])==12,
            'TYPES_WINDOWS_PROFILE')
    common=payload.setdefault('common',{})
    require(fb.BUILDINGS not in common,'TYPES_WINDOWS_CONFLICT')
    common.update(source['common'])
    languages=payload.setdefault('localizations',{})
    for key,value in source['localizations'].items():
        languages.setdefault(key,value)
    return fb.register_types(payload,rows)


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


def discover(home):
    root=direct(home/'Mods',True)
    config=mods.enabled(root)
    menus,plugins,bundles,native=[],SessionPlugins(),[],[]
    plugins.panels={}
    seen=set()
    packed_bytes=0
    def activate(spec,folder,path,digest):
        mods.validate(dict(spec,type='native'),win.EXE)
        require(spec['id']==folder.name and len(plugins)<16,'Identidad o límite de DLL.')
        binary,record=read_verified(safe_path(folder,path),max_bytes=4*1024**2)
        require(record['sha256']==digest and len(binary)>=64 and binary[:2]==b'MZ','DLL modificada.')
        at=struct.unpack_from('<I',binary,60)[0]
        require(binary[at:at+6]==b'PE\0\0d\x86' and struct.unpack_from('<H',binary,at+24)[0]==523
                and struct.unpack_from('<H',binary,at+22)[0]&8192,'Se requiere DLL x64.')
        if 'mainMenu' in spec:
            menu_templates.validate(spec['mainMenu'])
            menus.append(frost_ui.bind(spec['mainMenu'],binary))
        if 'cityHUD' in spec:
            hud=spec['cityHUD']
            frost_ui.validate_hud(hud)
            menus.append(dict(prefix=hud['prefix'],cityHUD=hud))
        if 'panel' in spec:
            from panel_host import verify_panel
            plugins.panels[len(plugins)]=verify_panel(folder,spec['panel'])
        plugins.append((folder.name,binary))
    for folder in sorted(root.iterdir()):
        checked=None
        if folder.name.startswith('.') or folder.name.lower().endswith('.disabled'):continue
        if folder.is_dir():
            direct(folder,True)
            safe_path(root,folder.name)
            name=folder.name
            if not mods.ID.fullmatch(name):
                checked=mods.manifest(folder)
                folder=mods.NamedBundle(folder,checked[0])
                name=folder.name
        elif folder.suffix.lower()=='.zip':
            folder=mods.read_archive(read_verified(folder,max_bytes=64*1024**2)[0])
            packed_bytes+=mods.archive_size(folder)
            require(packed_bytes<=128*1024**2,'ZIP_SESSION_SIZE')
            name=folder.name
        else:continue
        require(name.casefold() not in seen,'Mod duplicado · '+name)
        seen.add(name.casefold())
        entry=config.get(name)
        if name in config:
            require(isinstance(entry,dict) and type(entry.get('enabled')) is bool,'Enabled.json inválido.')
            if not entry['enabled']:continue
            require(isinstance(entry.get('sha256'),str) and mods.HASH.fullmatch(entry['sha256']),'Falta la huella de mod.json.')
        require(name in config or name.casefold() not in {k.casefold() for k in config},'Mayúsculas de mod.')
        if isinstance(folder,(mods.CityArchive,api.PackedFolder)):
            spec,digest=folder.spec,folder.digest
        else:
            spec,digest=checked or mods.manifest(folder)
        require(not entry or digest==entry['sha256'],'Manifiesto cambiado · '+name)
        if spec.get('type','native')=='native':
            spec=native_target(folder,spec)
            require(spec.get('game_uuid')==win.EXE,'Mod nativo de otra plataforma o versión · '+name)
            require('tool_sha256' not in spec,'Panel antiguo con Python externo. Actualiza o desactiva '+name)
            # La carpeta activa el mod. Las preferencias explícitas se aplican arriba.
            activate(spec,folder,'mod.dll',spec.get('sha256'))
            native.append(spec)
        else:
            content=spec.get('content',{})
            require(isinstance(content,dict),'Contenido inválido · '+name)
            require(not any(mods.CAMPAIGN.fullmatch(k) or mods.CAMPAIGN_ASSET.fullmatch(k) for k in content),
                    'FrostCampaign is only supported on macOS · '+name)
            require(not any(k.lower().endswith(('.dylib','.m')) for k in content),
                    'El módulo nativo de macOS requiere una DLL x64 · '+name)
            bundles.append((folder,spec))
    packages=list(mods.resolve(bundles,native))
    for folder,spec,content in packages:
        if mods.NATIVE in content:activate(spec,folder,mods.NATIVE,content[mods.NATIVE])
    mods.check_session(packages,[name for name,_ in plugins])
    mods.check_menus(menus)
    return packages,menus,plugins


def merge(payload,family,pair):
    data,index=pair
    for key,size,n,at,flag in gp.ENTRY.iter_unpack(index[11:]):
        dest=payload.setdefault(family,{})
        require(key not in dest and flag==1,'Conflicto de interfaz · %08x'%key)
        body=zlib.decompress(data[at:at+size],31)
        require(len(body)==n,'FrostUI incompleto.')
        dest[key]=body


class SessionPlugins(list):
    behaviors=None


def initialize(root,home):
    global current,current_home
    current=win.originals(root)
    current_home=home
    api.platform_io=sys.modules[__name__]
    mods.NATIVE='Native/mod.dll'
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
    payload,report=gp.compile_content(home,packages)
    if menus:
        merge(payload,'templates',menu_templates.compile_menu(root,menus,digests=MENU))
        merge(payload,'textures-s3',frost_ui.compile_textures(root,menus,gp.ENTRY,gp.HEADER))
    payload,report=frostupdates.compose(updates,(payload,report))
    panels=payload.setdefault('templates',{})
    panels[PANEL]=badge(panels.get(PANEL,base[PANEL]))
    report['menu_template_sha256']=sha(panels[PANEL])
    common=payload.setdefault('common',{})
    require(MAIN not in common,'GameMain reservado.')
    common[MAIN]=base[MAIN]+b'\ngLua:ExecuteFile("FrostFramework/Bootstrap/entry", "project");\n'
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
    if 'behaviors' in report:
        data=mods.behavior_plan(packages)
        require(data and sha(data)==report['behaviors'] and len(binaries)<16,'BEHAVIOR_CHANGED')
        dll,digest=read_verified(safe_path(home,'Runtime/Behaviors.dll'),distributed=True)
        require(digest['sha256']==meta['files']['FrostFramework/Runtime/Behaviors.dll'],'BEHAVIOR_PLUGIN')
        binaries.append(dll)
        binaries.behaviors=data
    return win.pack(payload),report,binaries
