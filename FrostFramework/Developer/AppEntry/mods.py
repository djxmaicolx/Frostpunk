"""Descubrimiento, dependencias y carga de mods por carpeta. Detección al inicio con preferencias explícitas opcionales."""
import os
from pathlib import Path
import unicodedata
import re
import subprocess
import shutil
import integration as api
import frostmesh

MAX_BINARY = min(0xffffffff,api.ARCHIVE_BYTES)
ID = re.compile(r'[A-Za-z][A-Za-z0-9_-]{0,47}')
HASH = re.compile(r'[0-9a-f]{64}')


def validate(spec, game_uuid):
    api.require(isinstance(spec, dict) and isinstance(spec.get('id'), str) and ID.fullmatch(spec['id'])
                and isinstance(spec.get('version'), str) and re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', spec['version'])
                and len(spec['version']) <= 24, 'INVALID_MOD_IDENTITY')
    api.require(spec.get('type','native')=='native', 'UNSUPPORTED_MOD_TYPE')
    api.require(type(spec.get('api')) is int and spec['api'] == 1, 'INCOMPATIBLE_MOD_API')
    api.require(spec.get('game_uuid') == game_uuid, 'INCOMPATIBLE_GAME')


def enabled(root):
    path = api.safe_path(root, 'Enabled.json')
    if not os.path.lexists(path):
        return {}
    config = api.parse_json(api.read_verified(path, max_bytes=api.MANIFEST_BYTES)[0])
    api.require(isinstance(config, dict), 'INVALID_MOD_LIST')
    require(len({name.casefold() for name in config})==len(config),'DUPLICATE_MOD_ID')
    return config


def manifest(folder, pin=None):
    raw, record = api.read_verified(folder / 'mod.json', max_bytes=api.MANIFEST_BYTES)
    api.require(pin is None or pin == record['sha256'], 'MOD_MANIFEST_CHANGED')
    spec = api.parse_json(raw)
    api.require(isinstance(spec,dict), 'INVALID_MOD_MANIFEST')
    if spec.get('type')=='bundle' and 'windows' in spec:


        check_windows_target(spec)
        if api.platform_io:
            target=spec.pop('windows')
            content=spec['content']
            for entry in ('Native/mod.dylib',NATIVE_SOURCE):
                _,item=api.read_verified(api.safe_path(folder,entry),
                                         max_bytes=256*1024 if entry==NATIVE_SOURCE else MAX_BINARY)
                require(item['sha256']==content.pop(entry),'MOD_BINARY_CHANGED '+spec['id'])
            content[WINDOWS_NATIVE]=target['sha256']
            spec.update(game_uuid=target['game_uuid'],nativeSignature=target['nativeSignature'])
    return spec,record['sha256']


def package(folder, game_uuid, pin=None, checked=None):
    spec, digest = checked if checked is not None else manifest(folder,pin)
    if api.platform_io:
        return api.platform_io.native_package(folder,spec,digest)
    validate(spec, game_uuid)
    binary, info = api.read_verified(folder / 'mod.dylib', max_bytes=MAX_BINARY)
    api.require(info['sha256'] == spec.get('sha256'), 'MOD_BINARY_CHANGED')
    return spec, binary, digest


require = api.require


def version(text):
    require(isinstance(text,str) and re.fullmatch(r'[0-9]{1,6}(?:\.[0-9]{1,6}){2}',text),
            'MOD_INVALID_VERSION')
    return tuple(map(int,text.split('.')))


NATIVE = 'Native/mod.dylib'
NATIVE_SOURCE = 'Native/Mod.m'
WINDOWS_NATIVE = 'Native/mod.dll'


def check_windows_target(spec):
    target=spec['windows']
    content=spec.get('content')
    require(isinstance(content,dict) and {'Native/mod.dylib',NATIVE_SOURCE}<=content.keys()
            and WINDOWS_NATIVE not in content and spec.get('framework')=='>=0.6'
            and isinstance(spec.get('nativeSignature'),str)
            and re.fullmatch('[a-f0-9]{768}',spec['nativeSignature'])
            and isinstance(target,dict) and set(target)=={'game_uuid','sha256','nativeSignature'}
            and all(isinstance(v,str) for v in target.values())
            and HASH.fullmatch(target['game_uuid']) and HASH.fullmatch(target['sha256'])
            and re.fullmatch('[a-f0-9]{768}',target['nativeSignature']),'MOD_WINDOWS_TARGET')
GAMEPLAY = 'Gameplay/Gameplay.json'
BEHAVIOR = 'Behaviors/main.json'
TYPES = 'Buildings/Types.json'
TYPES_PROFILE = 'Frost162/1.0.0+MacTypes/dev1'
CITY_PROFILE = 'Frost162/1.0.0+MacCity/dev1'
MAP = re.compile(r'Maps/[A-Za-z0-9_-]{1,96}\.frost(?:design|map)\.json')
MENU = re.compile(r'Menu/[A-Za-z0-9_-]{1,96}\.frostmenu\.json')
CITY = re.compile(r'Maps/[a-z][a-z0-9_]{0,45}\.frostscene')
ENDLESS = re.compile(r'Maps/[A-Za-z0-9_-]{1,96}\.frostendless\.json')
TERRAIN = re.compile(r'Maps/[A-Za-z0-9_-]{1,96}\.frostterrain')
TREE = re.compile(r'(?:Laws|Events|Technologies|Campaigns)/[A-Za-z0-9_-]{1,96}\.frosttree\.json')
SELECTOR = re.compile(r'Menu/[A-Za-z0-9_-]{1,96}\.frostselector\.json')
SELECTOR_ASSET = re.compile(r'Menu/Assets/[A-Za-z0-9_-]{1,96}\.(?:bin|dds)')
CAMPAIGN = re.compile(r'Campaigns/[A-Za-z0-9_-]{1,96}\.frostcampaign\.json')
CAMPAIGN_ASSET = re.compile(r'Campaigns/Assets/[A-Za-z0-9_-]{1,96}\.(?:bin|dds|texture)')
CONFIG = re.compile(r'Config/[A-Za-z0-9_-]{1,96}\.frostconfig\.json')


def read_archive(raw):
    """Un solo bundle de datos, sin extracción ni carga de código nativo."""
    import io, stat, zipfile
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        items=archive.infolist()
        require(2<=len(items) and sum(i.file_size for i in items)<=api.ARCHIVE_BYTES,'ZIP_SIZE')
        names={i.filename for i in items}
        require(len({n.casefold() for n in names})==len(items),'ZIP_DUPLICATE')
        for i in items:
            require(i.orig_filename==i.filename and api.canonical(i.filename) and
                    not set('\\:').intersection(i.filename) and 0<i.file_size<=api.ARCHIVE_BYTES and
                    i.compress_type in (0,8) and not i.flag_bits&1 and
                    stat.S_IFMT(i.external_attr>>16) in (0,stat.S_IFREG),'ZIP_MEMBER')
            require(all(not re.fullmatch(r'(?i)(con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\..*)?',part)
                        for part in i.filename.split('/')),'ZIP_DEVICE')
        manifests=[n for n in names if re.fullmatch('[A-Za-z][A-Za-z0-9_-]{0,63}/mod[.]json',n)]
        require(len(manifests)==1 and archive.getinfo(manifests[0]).file_size<=api.MANIFEST_BYTES,'ZIP_MANIFEST')
        folder=api.PackedFolder(manifests[0].split('/')[0])
        manifest=archive.read(manifests[0])
        folder.digest=api.sha(manifest)
        folder.spec=spec=api.parse_json(manifest)
        require(isinstance(spec,dict) and spec.get('type')=='bundle' and isinstance(spec.get('content'),dict)
                and not any(k.startswith('Native/') or k.casefold().endswith('.dylib') for k in spec['content'])
                and not any(n.casefold().startswith(folder.name.casefold()+'/native/') or n.casefold().endswith('.dylib')
                            for n in names),'ZIP_DATA_ONLY')
        city_key='Maps/'+folder.name+'.frostscene'
        if (len(items)==2 and list(spec['content'])==[city_key] and CITY.fullmatch(city_key)
                and spec.get('dependencies')==[] and re.fullmatch(r'[a-z][a-z0-9_]{0,45}',folder.name)):
            return CityArchive(raw)
        declared=contents(folder,spec)
        require(names=={manifests[0]}|{folder.name+'/'+k for k in declared},'ZIP_FILES')
        for key,digest in declared.items():
            data=archive.read(folder.name+'/'+key)
            require(api.sha(data)==digest,'ZIP_CHANGED '+key)
            folder.files[key]=api.PackedMember(key.split('/')[-1],data,digest)
        return folder


class CityArchive:
    """Ciudad en memoria. Nunca se extraen rutas ni se admiten módulos ejecutables."""
    def __init__(self, raw):
        import io, stat, zipfile
        with zipfile.ZipFile(io.BytesIO(raw)) as archive:
            items=archive.infolist()
            require(len(items)==2 and len({i.filename for i in items})==2,'CITY_ZIP_FILES')
            def read(name,limit):
                item=archive.getinfo(name)
                require(item.orig_filename==name and 0<item.file_size<=limit and
                        item.compress_type in (0,8) and not item.flag_bits&1 and
                        stat.S_IFMT(item.external_attr>>16) in (0,stat.S_IFREG),'CITY_ZIP_MEMBER')
                return archive.read(item)
            manifests=[i.filename for i in items if re.fullmatch('[a-z][a-z0-9_]{0,45}/mod[.]json',i.filename)]
            require(len(manifests)==1,'CITY_ZIP_MANIFEST')
            self.name=manifests[0].split('/')[0]
            require(not re.fullmatch('con|nul|aux|prn|(?:com|lpt)[1-9]',self.name),'CITY_ZIP_ID')
            manifest=read(manifests[0],api.MANIFEST_BYTES)
            self.digest=api.sha(manifest)
            self.spec=api.parse_json(manifest)
            key='Maps/'+self.name+'.frostscene'
            require(isinstance(self.spec,dict) and self.spec.get('type')=='bundle' and
                    self.spec.get('dependencies')==[] and isinstance(self.spec.get('content'),dict)
                    and list(self.spec['content'])==[key],'CITY_ZIP_CONTENT')
            declared=contents(self,self.spec)
            self.packed=read(self.name+'/'+key,api.ARCHIVE_BYTES)
            require(api.sha(self.packed)==declared[key],'CITY_CHANGED')


class NamedBundle(os.PathLike):
    """El nombre legible se valida en disco. La identidad y las dependencias siguen siendo ASCII."""
    def __init__(self, path, spec):
        self.path = path
        self.name = spec.get('id')
        require(spec.get('type') == 'bundle' and isinstance(self.name, str) and ID.fullmatch(self.name)
                and isinstance(spec.get('name'), str)
                and unicodedata.normalize('NFC', path.name) == unicodedata.normalize('NFC', spec['name']),
                'MOD_FOLDER_NAME ' + path.name)

    def __fspath__(self):
        return os.fspath(self.path)

    def __truediv__(self, child):
        return self.path / child


def contents(folder,spec):
    """Normalizar la declaración antigua sin buscar archivos implícitos en un paquete nuevo."""
    name=folder.name
    base={'id','name','version','type','gameVersion','framework','dependencies','content'}
    legacy=spec.get('type')=='gameplay'
    content=spec.get('content')
    require(isinstance(content,dict) and content,'MOD_CONTENT '+name)
    stable=not legacy and spec.get('framework') in ('>=0.5','>=0.6')
    extra={'author'} if not legacy else set()
    if 'typesProfile' in spec or 'cityProfile' in spec:
        import frostbuilding
        require(not api.platform_io and frostbuilding._bank_types is not None,'EDITOR_ONLY '+name)
    if 'typesProfile' in spec:
        require(not legacy and TYPES in content and spec['typesProfile']==TYPES_PROFILE,'TYPES_PROFILE '+name)
        extra.add('typesProfile')
    if 'cityProfile' in spec:
        require(not legacy and not api.platform_io and spec.get('framework')=='>=0.6' and
                name=='paso_del_acorazado' and list(content)==['Maps/'+name+'.frostscene'] and
                spec['cityProfile']==CITY_PROFILE,'CITY_LOCAL_PROFILE')
        extra.add('cityProfile')
    if 'buildingProfile' in spec:
        import frostbuilding
        require(not legacy and spec['buildingProfile'] in ('MacHome/1','MacHome/3')
                and (spec['buildingProfile']!='MacHome/3' or frostbuilding.supports_building_sheet())
                and BEHAVIOR in content and any(MAP.fullmatch(k) for k in content),
                'BUILDING_PROFILE '+name)
        extra.add('buildingProfile')
    if not legacy and NATIVE in content:
        extra.update(('api','game_uuid','mainMenu','cityHUD'))
        if 'windows' in spec:
            check_windows_target(spec)
            extra.add('windows')
        if (NATIVE_SOURCE in content or api.platform_io) and 'nativeSignature' in spec:
            extra.add('nativeSignature')
    require(re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',name) and base<=spec.keys()<=base|extra and spec['id']==name and isinstance(spec['name'],str)
            and 0<len(spec['name'])<=96 and isinstance(spec.get('author',''),str)
            and len(spec.get('author',''))<=128 and spec['gameVersion']=='1.6.1'
            and (stable or (isinstance(spec['framework'],str) and re.fullmatch(r'>=4\.[0-9]{1,4}',spec['framework'])
            and (int(spec['framework'][4:])<=34 or spec['framework'] in ('>=4.40','>=4.41','>=4.42','>=4.43','>=4.44','>=4.45','>=4.46','>=4.47','>=4.48','>=4.49','>=4.50','>=4.51')))),'MOD_MANIFEST '+name)
    version(spec['version'])
    packed=isinstance(folder,CityArchive) or isinstance(folder,getattr(api,'PackedFolder',()))
    require(packed or (not os.path.lexists(folder/'mod.dylib') and not os.path.lexists(folder/'mod.dll')
            and (NATIVE in content or not os.path.lexists(folder/'Native'))),'MOD_UNDECLARED_NATIVE '+name)
    if legacy:
        require(set(content)=={'gameplay','sha256'} and content['gameplay']=='Gameplay.json',
                'GAMEPLAY_CONTENT '+name)
        content={'Gameplay.json':content['sha256']}
    else:
        require(spec['type']=='bundle' and (stable or int(spec['framework'][4:])>=34) and
                (packed or not os.path.lexists(folder/'Gameplay.json')),'MOD_FORMAT '+name)
        require(len({k.casefold() for k in content})==len(content),'MOD_DUPLICATE_PATH '+name)
        roles=spec['framework']=='>=4.51'
        if roles:
            require(sum(bool(MAP.fullmatch(k)) for k in content)==1 and
                    any(k.endswith('.frostdesign.json') for k in content),'MOD_ROLE_MAP '+name)
        menu=[k for k in content if MENU.fullmatch(k)]
        require((stable or roles or bool(menu)==(spec['framework'] in ('>=4.45','>=4.46'))),'MOD_MENU '+name)
        terrain=[k for k in content if TERRAIN.fullmatch(k)]
        require(len(terrain)<=1 and (stable or roles or menu or bool(terrain)==(spec['framework'] in ('>=4.44','>=4.47'))) and
                (not terrain or sum(bool(MAP.fullmatch(k)) for k in content)<=1),'MOD_TERRAIN '+name)
        city=[k for k in content if CITY.fullmatch(k)]
        require((stable or bool(city)==(spec['framework'] in ('>=4.48','>=4.49','>=4.50'))) and (not city or
                (city==['Maps/'+name+'.frostscene'] and (stable or len(content)==1))),'MOD_CITY '+name)
        endless=[k for k in content if ENDLESS.fullmatch(k)]
        require(len(endless)<=1 and (stable or roles or bool(endless)==(spec['framework']=='>=4.47')),'MOD_ENDLESS '+name)
        if endless:
            require(terrain and (spec['framework']=='>=0.6' or all(k in terrain+endless or MAP.fullmatch(k) for k in content)),
                    'MOD_ENDLESS_CONTENT '+name)
        if TYPES in content:
            require(spec['framework']=='>=0.6' and not city and not endless
                    and 'buildingProfile' not in spec,'MOD_BUILDING_TYPES '+name)
        pairs=frostmesh.models(content)
        assets={file for pair in pairs.values() for file in pair}
        if pairs:
            expected='>=4.40' if set(pairs)=={'ff_static'} else '>=4.41'
            if any(k.startswith('Assets/Snow_') for k in assets):
                expected='>=4.43'
            elif any(len(files)==3 for files in pairs.values()):
                expected='>=4.42'
            require((stable or roles or menu or terrain or spec['framework']==expected) and ('ff_static' not in pairs or len(pairs)==1) and
                    (TYPES in content or sum(bool(MAP.fullmatch(k)) for k in content)==1),'MOD_STATIC_PAIR '+name)
        selectors=[key for key in content if SELECTOR.fullmatch(key)]
        if selectors:


            native = {NATIVE, WINDOWS_NATIVE if api.platform_io else NATIVE_SOURCE}
            supplied = native.intersection(content)
            require(not supplied or (supplied == native and 'nativeSignature' in spec),
                    'MOD_SELECTOR_SIGNATURE_REQUIRED '+name)
            require((not api.platform_io or getattr(api.platform_io,'scenario_groups',False))
                    and not packed and not isinstance(folder,NamedBundle)
                    and spec['framework']=='>=0.6' and len(selectors)==1
                    and all(key in selectors or CONFIG.fullmatch(key) or key in supplied
                            or SELECTOR_ASSET.fullmatch(key) for key in content),
                    'MOD_SELECTOR_LAYOUT '+name)
            assets = {key for key in content if SELECTOR_ASSET.fullmatch(key)}
            recipe = selector_recipe(folder, selectors[0], content[selectors[0]])
            declared = {item['file'] for field in ('templates','textures')
                        for item in recipe.get(field, ())}
            require(assets == declared, 'MOD_SELECTOR_ASSETS '+name)
        campaigns_decl=[k for k in content if CAMPAIGN.fullmatch(k)]
        require((not campaigns_decl or spec['framework']=='>=0.6'),'MOD_CAMPAIGN '+name)
        has_campaign_tree=bool(campaigns_decl) or any(k.startswith('Campaigns/') and TREE.fullmatch(k) for k in content)
        for key in content:
            require((key==BEHAVIOR and spec['framework']=='>=0.6') or (CONFIG.fullmatch(key) and spec['framework']=='>=0.6') or key in selectors or (selectors and SELECTOR_ASSET.fullmatch(key)) or (key in campaigns_decl) or (CAMPAIGN_ASSET.fullmatch(key) and spec['framework']=='>=0.6' and has_campaign_tree) or key in city or key in endless or key in menu or key in terrain or key in assets or key in (NATIVE,NATIVE_SOURCE,GAMEPLAY,TYPES) or MAP.fullmatch(key) or TREE.fullmatch(key),
                    'MOD_CONTENT_PATH '+name+' '+key)
    if NATIVE_SOURCE in content:
        require(not packed and not api.platform_io and NATIVE in content and ID.fullmatch(name),
                'MOD_SOURCE_LAYOUT '+name)
        require('nativeSignature' in spec,'MOD_SOURCE_NOT_APPROVED '+name)
        require(spec['framework']=='>=0.6' and isinstance(spec['nativeSignature'],str)
                and re.fullmatch('[a-f0-9]{768}',spec['nativeSignature']),
                'MOD_NATIVE_SIGNATURE_FORMAT '+name)
    if api.platform_io and WINDOWS_NATIVE in content and 'nativeSignature' in spec:
        require(not packed and spec['framework']=='>=0.6' and ID.fullmatch(name)
                and isinstance(spec['nativeSignature'],str) and re.fullmatch('[a-f0-9]{768}',spec['nativeSignature']),
                'MOD_NATIVE_SIGNATURE_FORMAT '+name)
    for digest in content.values():
        require(isinstance(digest,str) and HASH.fullmatch(digest),'MOD_INVALID_HASH '+name)
    return content


def resolve(packages,native):
    """Orden estable para todos los tipos, incluidas las dependencias de módulos mixtos."""
    available = {item['id']:item['version'] for item in native}
    pending = {}
    for folder,spec in packages:
        name=folder.name
        content=contents(folder,spec)
        deps = spec['dependencies']
        require(isinstance(deps,list), 'MOD_DEPENDENCIES '+name)
        needs = {}
        for dep in deps:
            require(isinstance(dep,dict) and set(dep)=={'id','version'} and isinstance(dep['id'],str)
                    and re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',dep['id'])
                    and dep['id'] not in needs and isinstance(dep['version'],str)
                    and dep['version'].startswith('>='), 'MOD_DEPENDENCY '+name)
            needs[dep['id']] = version(dep['version'][2:])
        require(name.casefold() not in {k.casefold() for k in available.keys()|pending.keys()},
                'DUPLICATE_MOD_ID '+name)
        pending[name] = (needs,spec['version'],(folder,spec,content))

    pending=dict(sorted(pending.items()))
    while pending:
        for name,(needs,release,package) in list(pending.items()):
            for key,minimum in needs.items():
                require(key in pending or key in available, 'MOD_DEPENDENCY_MISSING '+name+' '+key)
                if key in available:
                    require(version(available[key])>=minimum,'MOD_DEPENDENCY_VERSION '+name+' '+key)
            if needs.keys() <= available.keys():
                available[name] = release
                del pending[name]
                yield package
                break
        else:
            raise ValueError('MOD_DEPENDENCY_CYCLE '+' '.join(sorted(pending)))


def check_session(packages,native_ids):
    if any(BEHAVIOR in files for _,_,files in packages):
        require(not any(name.lower()=='frostmultiplayer' for name in native_ids),'BEHAVIOR_MULTIPLAYER_AUTHORITY')
    if any(CITY.fullmatch(k) or ENDLESS.fullmatch(k) for _,_,files in packages for k in files):
        require(not any(name.lower()=='frostmultiplayer' for name in native_ids),'ENDLESS_MULTIPLAYER_CONFLICT')


def check_menus(menus):
    require(len({m['prefix'] for m in menus})==len(menus),'MENU_SLOT_CONFLICT')


def build_early_native(folder, content, output, slot):
    """Compilar en el Mac con los encabezados verificados de la propia instalación."""
    from pathlib import Path
    raw,info=api.read_verified(api.safe_path(folder,NATIVE_SOURCE),max_bytes=256*1024)
    require(info['sha256']==content[NATIVE_SOURCE],'MOD_SOURCE_CHANGED '+folder.name)
    dest=output/('NativeBuild-%d.dylib' % slot)
    require(not os.path.lexists(dest),'MOD_BUILD_EXISTS')
    headers=Path(__file__).resolve().parent/'Native'
    clang=shutil.which('clang',path=os.defpath)
    sign=shutil.which('codesign',path=os.defpath)
    if not clang or not sign:
        raise OSError('MAC_TOOLCHAIN_UNAVAILABLE')
    opts=dict(check=True,capture_output=True,timeout=25,cwd=output)
    subprocess.run([clang,'-arch','x86_64','-dynamiclib','-fobjc-arc','-fblocks',
                    '-mmacosx-version-min=10.13','-O2','-I',str(headers),
                    '-framework','Cocoa','-framework','QuartzCore',
                    '-install_name','@rpath/'+folder.name+'.dylib',
                    '-x','objective-c','-','-o',str(dest)],input=raw,**opts)
    subprocess.run([sign,'--sign','-','--timestamp=none',str(dest)],**opts)
    subprocess.run([sign,'--verify','--strict',str(dest)],**opts)
    return api.read_verified(dest,max_bytes=MAX_BINARY)


def native_payload(spec, *, windows=False):
    """Contrato firmado de código nativo. Los datos editables se validan por separado."""
    import json
    fields={key:spec[key] for key in ('id','version','api','game_uuid','gameVersion','framework')}
    if windows:
        fields['content']={WINDOWS_NATIVE:spec['content'][WINDOWS_NATIVE]}
        return b'FrostFramework/NativeWindows/1\n'+json.dumps(fields,sort_keys=True,separators=(',',':')).encode('ascii')
    fields['content']={key:spec['content'][key] for key in (NATIVE_SOURCE,NATIVE)}
    return b'FrostFramework/Native/1\n'+json.dumps(fields,sort_keys=True,separators=(',',':')).encode('ascii')


AUTHORS = Path(__file__).with_name('NativeAuthors.json')


def release_author(name):
    """Catálogo de distribución, cubierto por el inventario del cargador."""
    if not AUTHORS.exists():
        return None
    catalog = api.parse_json(api.read_verified(AUTHORS, max_bytes=256*1024)[0])
    require(isinstance(catalog,dict) and set(catalog)=={'format','authors'}
            and type(catalog['format']) is int and catalog['format']==1
            and isinstance(catalog['authors'],dict), 'MOD_NATIVE_CATALOG_INVALID')
    authors = catalog['authors']
    if name not in authors:
        return None
    value = authors[name]
    require(isinstance(value,str) and len(value)<=8192 and re.fullmatch(
            r'-----BEGIN PUBLIC KEY-----\n[A-Za-z0-9+/=\n]+-----END PUBLIC KEY-----\n?',value),
            'MOD_NATIVE_KEY_INVALID '+name)
    return value.encode('ascii')


def verify_native_author(framework,output,spec):
    """Verificar antes de compilar o usar la reserva. Nunca confiar en claves de Mods."""
    from pathlib import Path
    import tempfile
    name=spec['id']
    key=api.safe_path(framework,'Runtime/NativeTrust/'+name+'.pem')

    if key.exists():
        public=api.read_verified(key,max_bytes=8192)[0]
    else:
        public=release_author(name)
        require(public is not None,'MOD_NATIVE_KEY_REQUIRED '+name)
    require(public.startswith(b'-----BEGIN PUBLIC KEY-----'),'MOD_NATIVE_KEY_INVALID '+name)
    if api.platform_io:
        require(api.platform_io.verify_signature(public,bytes.fromhex(spec['nativeSignature']),
                                                 native_payload(spec,windows=True)),
                'MOD_NATIVE_SIGNATURE_INVALID '+name)
        return
    with tempfile.TemporaryDirectory(dir=output) as temp:
        signer=Path(temp)/'public.pem'
        signature=Path(temp)/'signature'
        signer.write_bytes(public)
        signature.write_bytes(bytes.fromhex(spec['nativeSignature']))
        result=subprocess.run(['/usr/bin/openssl','dgst','-sha256','-verify',str(signer),
                               '-signature',str(signature)],input=native_payload(spec),
                              capture_output=True,timeout=5)
        require(result.returncode==0,'MOD_NATIVE_SIGNATURE_INVALID '+name)


def selector_recipe(folder, key, digest):
    """Leer las instrucciones declarativas del mod antes del plan de carga."""
    import frostcampaign
    raw,info=api.read_verified(api.safe_path(folder,key),max_bytes=api.MANIFEST_BYTES)
    require(info['sha256']==digest,'MOD_SELECTOR_CHANGED '+folder.name)
    recipe=api.parse_json(raw)
    frostcampaign.validate_selector(recipe)
    return recipe


def _hosted_campaign(folder, spec, parent, game_uuid, match):
    """Comprobar el contrato antes de incorporar la campaña al grafo normal."""
    import frostcampaign
    require(spec.get('type')=='bundle','MOD_CAMPAIGN_BUNDLE')
    content=contents(folder,spec)
    deps=spec['dependencies']
    require(isinstance(deps,list) and len(deps)==1 and isinstance(deps[0],dict)
            and set(deps[0])=={'id','version'} and deps[0]['id']==parent['id']
            and isinstance(deps[0]['version'],str) and deps[0]['version'].startswith('>='),
            'MOD_CAMPAIGN_DEPENDENCY')
    require(version(deps[0]['version'][2:])<=version(parent['version']),'MOD_DEPENDENCY_VERSION')
    if NATIVE in content:

        require('nativeSignature' in spec and (NATIVE_SOURCE in content or
                (api.platform_io and WINDOWS_NATIVE in content)),'MOD_CAMPAIGN_SIGNATURE_REQUIRED')
        validate(dict(spec,type='native'),game_uuid)
    recipes=[key for key in content if CAMPAIGN.fullmatch(key)]
    require(len(recipes)==1 and BEHAVIOR not in content and
            not any(key.startswith('Campaigns/') and TREE.fullmatch(key) for key in content),
            'MOD_CAMPAIGN_CONTENT')
    key=recipes[0]
    raw,info=api.read_verified(api.safe_path(folder,key),max_bytes=api.DOCUMENT_BYTES)
    require(info['sha256']==content[key],'CAMPAIGN_CHANGED')
    frostcampaign.validate_hosted_campaign(api.parse_json(raw),folder.name,match)


def _campaign_children(host, parent, query, preferences, occupied, missing, skipped, game_uuid):
    """Un único nivel, sin registrar carpetas ajenas ni reactivar exclusiones."""
    errors=(OSError,ValueError,RuntimeError,RecursionError,TypeError,KeyError)
    try:
        root=api.safe_path(host,query['source'])
        if not root.exists():
            return
        children=sorted(root.iterdir(),key=lambda item:item.name)
    except errors as error:
        skipped.append(dict(id=host.name,reason='MOD_CAMPAIGN_DIRECTORY '+str(error)[:160]))
        return
    for path in children:
        name=path.name
        if name.startswith('.') or name.casefold().endswith('.disabled'):
            continue
        try:
            require(not path.is_symlink(),'INDIRECT_MOD_PATH')
            if not path.is_dir():
                continue
            spec,digest=manifest(api.safe_path(root,name))
            folder=path if ID.fullmatch(name) else NamedBundle(path,spec)
            name=folder.name
            key=name.casefold()
            if key in preferences:

                if preferences[key] is None:
                    continue
                configured,pin=preferences[key]
                missing.pop(configured,None)
                require(configured==name,'MOD_ID_MISMATCH')
                require(pin==digest,'MOD_MANIFEST_CHANGED')
            _hosted_campaign(folder,spec,parent,game_uuid,query['match'])
        except errors as error:
            skipped.append(dict(id=name[:48],reason=str(error)[:200]))
            continue
        require(key not in occupied,'DUPLICATE_MOD_ID '+name)
        occupied.add(key)
        yield folder,spec


def prepare(framework, output, reader, game_uuid, menus=None, gameplay=None, *, staged=(), isolated=False):
    root = framework / 'Mods'
    plan, skipped = [], []
    errors = (OSError, RuntimeError, ValueError, RecursionError, subprocess.SubprocessError)
    try:
        config = enabled(root)

        names = {name.casefold() for name in config}
        found = []
        archives = {}
        named = {}
        packed_bytes = 0
        discovered = set()
        if root.exists():
            for path in sorted(root.iterdir(),key=lambda item:item.name):
                name = path.name
                if name.startswith('.') or name.casefold().endswith('.disabled') or name.casefold() in names or name == 'Enabled.json':
                    continue
                if path.is_symlink():
                    skipped.append(dict(id=name[:48],reason='INDIRECT_MOD_PATH'))
                elif path.is_dir():
                    if not ID.fullmatch(name) and (path/'mod.json').is_file():
                        try:
                            bundle = NamedBundle(api.safe_path(root, name), manifest(path)[0])
                        except errors as error:
                            skipped.append(dict(id=name[:48],reason=str(error)[:200]))
                            continue
                        name = bundle.name
                        require(name.casefold() not in discovered, 'DUPLICATE_MOD_ID')
                        named[name] = bundle
                        if name in config:
                            discovered.add(name.casefold())
                            continue
                        require(name.casefold() not in names, 'DUPLICATE_MOD_ID')
                    if name.casefold() in discovered:
                        raise ValueError('DUPLICATE_MOD_ID')
                    discovered.add(name.casefold())
                    found.append(name)
                elif name.lower().endswith('.zip'):
                    if isolated:
                        continue
                    import zipfile, zlib
                    try:
                        cap=api.platform_io.ARCHIVE_LIMIT if api.platform_io else api.ARCHIVE_BYTES
                        city=read_archive(api.read_verified(api.safe_path(root,name),max_bytes=cap)[0])
                    except (zipfile.BadZipFile,KeyError,zlib.error,EOFError,ValueError,RuntimeError,RecursionError,TypeError) as error:
                        if api.platform_io:
                            raise ValueError('MOD_INVALID_ZIP '+name[:48]) from error
                        skipped.append(dict(id=name[:48],reason='Extract the ZIP into Mods'+' · '+str(error)[:100]))
                        continue
                    if city.name in config:
                        entry=config[city.name]
                        require(isinstance(entry,dict) and type(entry.get('enabled')) is bool,'INVALID_MOD_ENTRY')
                        if not entry['enabled']:
                            continue
                    else:
                        require(city.name.casefold() not in names,'DUPLICATE_MOD_ID')
                        found.append(city.name)
                    require(city.name.casefold() not in discovered,'DUPLICATE_MOD_ID')
                    discovered.add(city.name.casefold())
                    packed_bytes+=archive_size(city)
                    require(packed_bytes<=(api.platform_io.SESSION_LIMIT if api.platform_io else api.ARCHIVE_BYTES),'ZIP_SESSION_SIZE')
                    require(not os.path.lexists(root/city.name),'DUPLICATE_MOD_ID')
                    archives[city.name]=city
    except errors as error:
        if staged or api.platform_io or str(error) in ('CITY_SESSION_CONFLICT','DUPLICATE_MOD_ID','ZIP_SESSION_SIZE'):
            raise
        return dict(run=output.name, load=[], skipped=[dict(id='Enabled.json',reason=str(error)[:200])])
    def activate(folder,spec,binary,digest):
        name=folder.name
        slot = len(plan)
        api.require(spec['id'] == name, 'MOD_ID_MISMATCH')
        contributions=[]
        if menus is not None and ('mainMenu' in spec or 'cityHUD' in spec):
            import menu_templates
            if 'mainMenu' in spec:
                menu_templates.validate(spec['mainMenu'])
                contributions.append(menu_templates.frost_ui.bind(spec['mainMenu'],binary))
            if 'cityHUD' in spec:
                hud=spec['cityHUD']
                menu_templates.frost_ui.validate_hud(hud)
                contributions.append(dict(prefix=hud['prefix'],cityHUD=hud))
            check_menus(menus+contributions)
        if api.platform_io:
            api.platform_io.stage_native(output,slot,folder,spec,binary)
        else:
            dest = output / ('Mod-%d.dylib' % slot)

            reader.write_bytes(dest, binary)
            try:
                subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(dest)],
                               check=True, capture_output=True, timeout=5)
            except errors:
                dest.unlink(missing_ok=True)
                raise
        if menus is not None:
            menus.extend(contributions)
        plan.append(dict(id=name, version=spec['version'], sha256=digest, slot=slot))

    packages = list(staged)
    candidates = [*config,*found]
    preferences = dict.fromkeys(name.casefold() for name in config)
    missing = {}
    if staged:
        names={folder.name for folder,_ in staged}
        if isolated:

            wanted=set()
            pending=list(staged)
            while pending:
                _,spec=pending.pop()
                for dep in spec.get('dependencies',[]):
                    require(isinstance(dep,dict) and isinstance(dep.get('id'),str),'MOD_DEPENDENCY')
                    key=dep['id']
                    if key not in names and key in candidates and key not in wanted:
                        require(re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',key),'INVALID_MOD_ID')
                        wanted.add(key)
                        if key not in config or config[key].get('enabled') is True:
                            pending.append((None,manifest(named.get(key) or api.safe_path(root,key))[0]))
            candidates=[n for n in candidates if n in wanted]
        else:
            require(not {n.casefold() for n in candidates}.intersection(n.casefold() for n in names),
                    'MOD_ALREADY_INSTALLED')
    for name in candidates:
        is_gameplay = False
        try:
            api.require(isinstance(name,str) and re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',name), 'INVALID_MOD_ID')
            pin = None
            if name in config:
                entry = config[name]
                api.require(isinstance(entry,dict) and type(entry.get('enabled')) is bool, 'INVALID_MOD_ENTRY')
                if not entry['enabled']:
                    continue
                pin = entry.get('sha256')
                api.require(isinstance(pin, str) and HASH.fullmatch(pin), 'INVALID_MOD_PIN')
                preferences[name.casefold()] = (name,pin)
            if name in archives:
                is_gameplay=True
                city=archives[name]
                require(pin is None or pin==city.digest,'MOD_MANIFEST_CHANGED')
                require(gameplay is not None,'GAMEPLAY_NOT_SUPPORTED')
                packages.append((city,city.spec))
                continue
            folder = named.get(name) or api.safe_path(root, name)
            if not staged and name in config and not os.path.lexists(folder):

                missing[name]=dict(id=name[:48],reason='MOD_NOT_FOUND')
                continue
            is_gameplay = os.path.lexists(folder/'Gameplay.json')
            spec, digest = manifest(folder,pin)
            if name in named:
                require(NamedBundle(folder.path, spec).name == name, 'MOD_MANIFEST_CHANGED')
            if is_gameplay or spec.get('type') in ('gameplay','bundle'):
                is_gameplay = True
                api.require(gameplay is not None, 'GAMEPLAY_NOT_SUPPORTED')
                packages.append((folder,spec))
                continue
            spec, binary, _ = package(folder, game_uuid, checked=(spec,digest))
            activate(folder,spec,binary,spec['sha256'])
        except errors as error:
            if api.platform_io:
                raise
            if is_gameplay:
                raise ValueError('GAMEPLAY_PACKAGE '+name+' '+str(error)) from error
            skipped.append({'id': name[:48], 'reason': str(error)[:200]})
    if not staged:
        occupied=discovered | {name.casefold() for name in config if name not in missing}
        roots=tuple(packages)
        providers=set()
        for folder,spec in roots:
            for key,digest in contents(folder,spec).items():
                if SELECTOR.fullmatch(key):
                    query=selector_recipe(folder,key,digest)['registerCampaigns']
                    providers.add(folder.name)
                    packages.extend(_campaign_children(folder,spec,query,preferences,occupied,missing,skipped,game_uuid))

        for folder,spec in roots:
            if providers and any(CAMPAIGN.fullmatch(k) for k in spec['content']):
                require(not any(isinstance(d,dict) and d.get('id') in providers
                                for d in spec['dependencies']), 'MOD_CAMPAIGN_OUTSIDE_PROVIDER '+folder.name)
        skipped.extend(missing.values())


    for folder,spec,content in resolve(packages,plan):
        if NATIVE in content:
            validate(dict(spec,type='native'),game_uuid)
            if 'nativeSignature' in spec:
                verify_native_author(framework,output,spec)
            binary,info=api.read_verified(api.safe_path(folder,NATIVE),max_bytes=MAX_BINARY)
            require(info['sha256']==content[NATIVE],'MOD_BINARY_CHANGED '+folder.name)
            early=NATIVE_SOURCE in content
            if early:
                reserve=output/('Reserve-%d.dylib' % len(plan))
                reader.write_bytes(reserve,binary)
                subprocess.run([shutil.which('codesign',path=os.defpath),'--verify','--strict',str(reserve)],
                               check=True,capture_output=True,timeout=5)
                try:
                    binary,info=build_early_native(folder,content,output,len(plan))
                except (OSError,subprocess.SubprocessError) as error:

                    detail=(getattr(error,'stderr',None) or b'')[:250].decode('utf-8','replace')
                    print('Native selector fallback',folder.name,type(error).__name__,detail,flush=True)
                    early=False
            activate(folder,spec,binary,info['sha256'])
            if early:
                plan[-1].update(early=True,reserve=content[NATIVE])
        gameplay.append((folder,spec,content))
    check_session(gameplay or (),[p['id'] for p in plan])
    return {'run': output.name, 'load': plan, 'skipped': skipped}


def archive_size(folder):
    if isinstance(folder,CityArchive):return len(folder.packed)
    return sum(len(member.data) for member in folder.files.values())


def behavior_plan(packages):
    """Fijar contenido antes del arranque. Dependencias transitivas antes de prioridad."""
    import json
    selected={}
    requires={}
    owners={}
    for folder,spec,content in packages:
        owner=folder.name
        deps=set()
        for item in spec['dependencies']:
            deps.update(owners.get(item['id'],()))
        owners[owner]=set(deps)
        if BEHAVIOR not in content:
            continue
        raw,info=api.read_verified(api.safe_path(folder,BEHAVIOR),max_bytes=1048576)
        require(info['sha256']==content[BEHAVIOR],'BEHAVIOR_CHANGED '+owner)
        obj=api.parse_json(raw)
        docs={'main':obj}
        if isinstance(obj,dict) and obj.get('schema')=='FrostBehaviors/2':
            require(not api.platform_io and TYPES in content and set(obj)=={'schema','documents'}
                    and 'buildingProfile' not in spec,'BEHAVIOR_PROFILE')
            require(spec.get('typesProfile')==TYPES_PROFILE,'BEHAVIOR_TYPES_PROFILE')
            docs=obj['documents']
            require(isinstance(docs,dict) and bool(docs),'BEHAVIOR_COUNT')
            data,record=api.read_verified(api.safe_path(folder,TYPES),max_bytes=api.DOCUMENT_BYTES)
            require(record['sha256']==content[TYPES],'TYPES_CHANGED')
            types={t['id']:t['base'] for t in api.parse_json(data)}
            import frostbuilding
            registry=frostbuilding.profile_data()['types']
        else:
            require(len(raw)<=131072,'BEHAVIOR_SIZE')
        for slot,doc in sorted(docs.items()):
            key=owner
            require(isinstance(doc,dict) and '_native' not in doc,'BEHAVIOR_DOCUMENT')
            if slot!='main':
                require(slot in types and slot==doc.get('template') and not doc.get('templates')
                        and 'building' not in doc and re.fullmatch('[a-f0-9]{32}',slot),'BEHAVIOR_OWNER '+slot)
                key=owner[:46]+'.'+api.sha((owner+'/'+slot).encode())[:32]
                if 'sheet' in doc:
                    panel=registry[types[slot]]['panel']
                    route=panel if '_SUBPANEL' in panel else panel+'_SUBPANEL'
                    frostbuilding.sheet_size(doc.get('panel',{}),doc['sheet'])
                    doc['_native']=dict(route=route,tab='FF_'+slot)
            else:
                require('sheet' not in doc,'BEHAVIOR_SHEET_OWNER')
            require(key not in selected,'BEHAVIOR_DUPLICATE')
            requires[key]=deps
            owners[owner].add(key)
            require(isinstance(doc,dict) and doc.get('api')==1 and type(doc.get('version')) is int
                    and 0<doc['version']<=1000000 and isinstance(doc.get('component'),str)
                    and isinstance(doc.get('template'),str) and isinstance(doc.get('templates',[]),list)
                    and all(isinstance(t,str) and 0<len(t)<=96 for t in [doc['template'],*doc.get('templates',[])])
                    and type(doc.get('priority',0)) is int and abs(doc.get('priority',0))<=100000
                    and isinstance(doc.get('script',''),str) and len(doc.get('script','').encode())<=65536
                    and isinstance(doc.get('nodes',[]),list),
                    'INVALID_BEHAVIOR '+key)
            require(('building' in doc)==('buildingProfile' in spec),'BUILDING_DECLARATION '+key)
            if 'building' in doc:
                cfg=doc['building']
                require(isinstance(cfg,dict) and ('sheet' in cfg)==(spec['buildingProfile']=='MacHome/3'),
                        'BUILDING_SHEET_PROFILE '+key)
            selected[key]=doc
    ordered=[]
    while selected:
        ready=[k for k in selected if not requires[k].intersection(selected)]
        require(ready,'BEHAVIOR_CYCLE')
        key=min(ready,key=lambda k:(-selected[k].get('priority',0),k))
        ordered.append(dict(id=key,behavior=selected.pop(key)))
    if not ordered:
        return None
    data=json.dumps(dict(mods=ordered),ensure_ascii=False,allow_nan=False,separators=(',',':')).encode()
    require(len(data)<=1024*1024,'BEHAVIOR_SIZE')
    return data
