"""Descubrimiento, dependencias y carga de mods por carpeta. Detección al inicio con preferencias explícitas opcionales."""
import os
import re
import subprocess
import integration as api

LIMIT = 16
MAX_BINARY = 4 * 1024 * 1024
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
    config = api.parse_json(api.read_verified(path, max_bytes=16384)[0])
    api.require(isinstance(config, dict) and len(config) <= LIMIT, 'INVALID_MOD_LIST')
    return config


def manifest(folder, pin=None):
    raw, record = api.read_verified(folder / 'mod.json', max_bytes=16384)
    api.require(pin is None or pin == record['sha256'], 'MOD_MANIFEST_CHANGED')
    spec = api.parse_json(raw)
    api.require(isinstance(spec,dict), 'INVALID_MOD_MANIFEST')
    return spec,record['sha256']


def package(folder, game_uuid, pin=None, checked=None):
    spec, digest = checked if checked is not None else manifest(folder,pin)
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
GAMEPLAY = 'Gameplay/Gameplay.json'
MAP = re.compile(r'Maps/[A-Za-z0-9_-]{1,96}\.frost(?:design|map)\.json')
TREE = re.compile(r'(?:Laws|Events|Technologies|Campaigns)/[A-Za-z0-9_-]{1,96}\.frosttree\.json')


def contents(folder,spec):
    """Normalizar la declaración antigua sin buscar archivos implícitos en un paquete nuevo."""
    name=folder.name
    base={'id','name','version','type','gameVersion','framework','dependencies','content'}
    legacy=spec.get('type')=='gameplay'
    content=spec.get('content')
    require(isinstance(content,dict) and content and len(content)<=48,'MOD_CONTENT '+name)
    extra={'author'} if not legacy else set()
    if not legacy and NATIVE in content:
        extra.update(('api','game_uuid','mainMenu','cityHUD'))
    require(re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',name) and base<=spec.keys()<=base|extra and spec['id']==name and isinstance(spec['name'],str)
            and 0<len(spec['name'])<=96 and isinstance(spec.get('author',''),str)
            and len(spec.get('author',''))<=128 and spec['gameVersion']=='1.6.1'
            and isinstance(spec['framework'],str) and re.fullmatch(r'>=4\.[0-9]{1,4}',spec['framework'])
            and int(spec['framework'][4:])<=34,'MOD_MANIFEST '+name)
    version(spec['version'])
    require(not os.path.lexists(folder/'mod.dylib'),'MOD_UNDECLARED_NATIVE '+name)
    if legacy:
        require(set(content)=={'gameplay','sha256'} and content['gameplay']=='Gameplay.json',
                'GAMEPLAY_CONTENT '+name)
        content={'Gameplay.json':content['sha256']}
    else:
        require(spec['type']=='bundle' and int(spec['framework'][4:])>=34 and
                not os.path.lexists(folder/'Gameplay.json'),'MOD_FORMAT '+name)
        require(len({k.casefold() for k in content})==len(content),'MOD_DUPLICATE_PATH '+name)
        for key in content:
            require(key in (NATIVE,GAMEPLAY) or MAP.fullmatch(key) or TREE.fullmatch(key),
                    'MOD_CONTENT_PATH '+name+' '+key)
    for digest in content.values():
        require(isinstance(digest,str) and HASH.fullmatch(digest),'MOD_INVALID_HASH '+name)
    return content


def resolve(packages,native):
    """Orden estable para todos los tipos, incluidas las dependencias de módulos mixtos."""
    available = {item['id']:item['version'] for item in native}
    pending = {}
    require(len(packages)<=64,'MOD_FOLDER_LIMIT')
    for folder,spec in packages:
        name=folder.name
        content=contents(folder,spec)
        deps = spec['dependencies']
        require(isinstance(deps,list) and len(deps)<=32, 'MOD_DEPENDENCIES '+name)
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


def prepare(framework, output, reader, game_uuid, menus=None, gameplay=None, *, staged=(), isolated=False):
    root = framework / 'Mods'
    plan, skipped = [], []
    errors = (OSError, RuntimeError, ValueError, RecursionError, subprocess.SubprocessError)
    try:
        config = enabled(root)

        names = {name.casefold() for name in config}
        api.require(len(names)==len(config), 'DUPLICATE_MOD_ID')
        found = []
        discovered = set()
        if root.exists():
            for path in sorted(root.iterdir(),key=lambda item:item.name):
                name = path.name
                if name.startswith('.') or name.casefold().endswith('.disabled') or name.casefold() in names or name == 'Enabled.json':
                    continue
                if path.is_symlink():
                    skipped.append(dict(id=name[:48],reason='INDIRECT_MOD_PATH'))
                elif path.is_dir():
                    if name.casefold() in discovered:
                        raise ValueError('DUPLICATE_MOD_ID')
                    discovered.add(name.casefold())
                    found.append(name)
                elif name.lower().endswith('.zip'):
                    skipped.append(dict(id=name[:48],reason='Extract the ZIP into Mods'))
    except errors as error:
        if staged:
            raise
        return dict(run=output.name, load=[], skipped=[dict(id='Enabled.json',reason=str(error)[:200])])
    def activate(name,spec,binary,digest):
        slot = len(plan)
        api.require(slot < LIMIT, 'MOD_LIMIT_REACHED')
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
            combined=menus+contributions
            api.require(len({m['prefix'] for m in combined})==len(combined) and
                        sum('cityHUD' in m for m in combined)<=6 and
                        sum('schema' in m for m in combined)<=6,
                        'MENU_SLOT_CONFLICT')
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
                            pending.append((None,manifest(api.safe_path(root,key))[0]))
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
            folder = api.safe_path(root, name)
            is_gameplay = os.path.lexists(folder/'Gameplay.json')
            spec, digest = manifest(folder,pin)
            if is_gameplay or spec.get('type') in ('gameplay','bundle'):
                is_gameplay = True
                api.require(gameplay is not None, 'GAMEPLAY_NOT_SUPPORTED')
                api.require(len(packages)<64, 'MOD_FOLDER_LIMIT')
                packages.append((folder,spec))
                continue
            spec, binary, _ = package(folder, game_uuid, checked=(spec,digest))
            activate(name,spec,binary,spec['sha256'])
        except errors as error:
            if is_gameplay:
                raise ValueError('GAMEPLAY_PACKAGE '+name+' '+str(error)) from error
            skipped.append({'id': name[:48], 'reason': str(error)[:200]})


    for folder,spec,content in resolve(packages,plan):
        if NATIVE in content:
            validate(dict(spec,type='native'),game_uuid)
            binary,info=api.read_verified(api.safe_path(folder,NATIVE),max_bytes=MAX_BINARY)
            require(info['sha256']==content[NATIVE],'MOD_BINARY_CHANGED '+folder.name)
            activate(folder.name,spec,binary,content[NATIVE])
        gameplay.append((folder,spec,content))
    return {'run': output.name, 'load': plan, 'skipped': skipped}
