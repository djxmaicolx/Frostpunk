"""Planes numéricos de jugabilidad. Solo bajo el bloqueo de sesión y con el juego cerrado."""
import json
import os
from pathlib import Path
import re
import struct
import tempfile
import zlib

import integration as api

HEADER = b'\x00\x02\x01'
ENTRY = struct.Struct('<IQQQB')
SESSION = 'Runtime/GameplaySession'
PLAN = 'Mods/Gameplay.json'
LIMIT = 8 * 1024 * 1024
require = api.require


def select(plan, profile, *, composer=None):
    require(isinstance(plan, dict) and set(plan) == {'schema','profile','mods'}
            and plan['schema'] == 'FrostGameplay/1' and plan['profile'] == api.identity(profile),
            'GAMEPLAY_PROFILE_MISMATCH')
    mods = plan['mods']
    require(isinstance(mods, dict), 'GAMEPLAY_INVALID_MODS')
    import session_composer
    bus = composer if composer is not None else session_composer.SessionComposer()
    selected, owners = {}, {}
    for owner, spec in mods.items():
        require(re.fullmatch('[a-z][a-z0-9_]{0,63}', owner) and isinstance(spec, dict)
                and set(spec) == {'enabled','changes'} and type(spec['enabled']) is bool
                and isinstance(spec['changes'], dict), 'GAMEPLAY_INVALID_MOD')
        if not spec['enabled']:
            continue
        require(spec['changes'], 'GAMEPLAY_EMPTY_MOD')
        for field, value in spec['changes'].items():
            require(field in profile['fields'], 'GAMEPLAY_UNKNOWN_FIELD')
            bus.claim('content:field', field, owner)
            key, offset, fmt, base = profile['fields'][field]
            allowed = profile.get('allowed', {})
            free_core = (field=='98c676299c50c1841a4568ff11d61bde.construction.steam_cores'
                         and fmt=='<i' and base==1 and allowed.get(field)==0 and type(value) is int and value==0)
            require(free_core or (type(value) in (int,float) and 0 < value <= (0x7fffffff if fmt=='<i' else float.fromhex('0x1.fffffep127'))), 'GAMEPLAY_RANGE')
            require(field not in allowed or value == allowed[field], 'GAMEPLAY_UNSUPPORTED_VALUE')
            if fmt == '<i':
                require(int(value) == value, 'GAMEPLAY_INTEGER')
                value = int(value)
            else:
                require(fmt == '<f' and value >= 2**-126, 'GAMEPLAY_FLOAT')
            selected.setdefault(key, []).append((offset,fmt,base,value))
            owners[field] = owner
    if 'research_curve' in profile:
        rates = {f'workshops.rate.{i}' for i in range(1,5)}
        require(rates.isdisjoint(owners) or rates <= owners.keys(), 'GAMEPLAY_PARTIAL_RESEARCH_CURVE')
    return selected, sorted(set(owners.values()))


def members(framework, profile, selected, *, terrain_sources=False):
    """Usar los índices y bloques de la edición verificada. Sin depender de F4 en ejecución."""
    repo = api.repository(framework)
    resources = api.resources(framework)
    if api.platform_io:
        profile = api.platform_io.profile(profile)
    result = {}
    families=('common','templates','scenes','localizations')
    for family in families+(('textures-s3',) if terrain_sources else ()):
        limit=68*1024*1024 if family=='textures-s3' else LIMIT
        keys = {int(k,16): k for k in selected if profile['members'][k][0] == family}
        if not keys:
            continue
        idx, dat = (resources/(family+ext) for ext in ('.idx','.dat'))
        require(dat.resolve(strict=True) == dat and (repo/dat.name).resolve(strict=True) == dat,
                'GAMEPLAY_INVALID_DAT')
        index = api.read_verified(idx)[0]
        require(api.sha(index) == profile['indices'][family] and index.startswith(HEADER),
                'GAMEPLAY_INVALID_INDEX')
        local = repo/idx.name
        require((api.platform_io and local == idx) or (local.is_symlink() and local.resolve(strict=True) == idx) or
                (family == 'common' and not local.is_symlink() and api.read_verified(local)[0] == index),
                'GAMEPLAY_INVALID_REPOSITORY')
        payload = {}
        with dat.open('rb') as stream:
            for ident, size, expanded, offset, flag in ENTRY.iter_unpack(index[11:]):
                if ident not in keys:
                    continue
                require(ident not in payload and flag == 1 and 0 < size <= limit
                        and (0 < expanded <= limit or (terrain_sources and keys[ident]=='f5dc0a9d' and expanded==0)), 'GAMEPLAY_INVALID_MEMBER')
                key = keys[ident]
                stream.seek(offset)
                raw = stream.read(size)
                require(len(raw) == size and api.sha(raw) == profile['members'][key][2],
                        'GAMEPLAY_CHANGED_STREAM')

                codec = zlib.decompressobj(31)
                raw = codec.decompress(raw, expanded+1)
                require(not codec.unused_data and not codec.unconsumed_tail, 'GAMEPLAY_INVALID_GZIP')
                require(len(raw) == expanded and api.sha(raw) == profile['members'][key][1],
                        'GAMEPLAY_CHANGED_BASE')
                body = bytearray(raw)
                for pos, fmt, before, after in selected[key]:
                    require(struct.unpack_from(fmt,body,pos)[0] == before, 'GAMEPLAY_INVALID_BASE_VALUE')
                    if before != after:
                        struct.pack_into(fmt,body,pos,after)

                curve = profile.get('research_curve')
                if curve and key == curve[0]:
                    start = curve[1]
                    if any(pos == start+4 for pos, *_ in selected[key]):
                        require(struct.unpack_from('<Iff',body,start-4)==(4,1.0,3.0),
                                'GAMEPLAY_INVALID_RESEARCH_CURVE')
                        body[start-4:start] = struct.pack('<Iff',5,2**-20,3*2**-20)
                payload[ident] = bytes(body)
        require(payload.keys() == keys.keys(), 'GAMEPLAY_MISSING_MEMBER')
        result[family] = payload
    return result



INTRO_ID = 0x40f078c3
INTRO_BYTES = 132451272
INTRO_SHA = '34ee52092f3865c29a61bc21b7d29128001f8a21d2057dbc96c4e71f6dd5e65c'


def slot_limit(name):
    if name == 'videos_001.dat':
        return INTRO_BYTES

    return api.ARCHIVE_BYTES


def pack(payload,limit=LIMIT,*,compression=None):
    data = bytearray()
    index = bytearray(HEADER + struct.pack('<Q', len(payload)))
    for ident, body in sorted(payload.items()):
        level = (6 if limit>LIMIT else 9) if compression is None else compression
        codec = zlib.compressobj(level,zlib.DEFLATED,31)
        compressed = codec.compress(body)+codec.flush()
        index.extend(ENTRY.pack(ident,len(compressed),len(body),len(data),1))
        data.extend(compressed)
    require(len(data) <= limit, 'GAMEPLAY_SIZE_LIMIT')
    return bytes(data), bytes(index)


def compose(payload, previous, limit=LIMIT):
    """Mantener intactos los bloques del HUD o del arranque y ordenar el índice por hash."""
    extra, index = pack(payload,limit)
    if not previous:
        return extra, index
    data, original = previous
    require(original.startswith(HEADER) and len(original) >= 11 and
            len(original) == 11 + ENTRY.size * int.from_bytes(original[3:11], 'little'),
            'GAMEPLAY_INVALID_OVERLAY')
    rows = list(ENTRY.iter_unpack(original[11:]))
    ids = {row[0] for row in rows}
    require(rows and len(ids) == len(rows) and all(0 < size <= len(data)-offset
            for _, size, _, offset, _ in rows), 'GAMEPLAY_INVALID_OVERLAY')
    require(ids.isdisjoint(payload), 'GAMEPLAY_MEMBER_CONFLICT')
    require(len(data)+len(extra) <= limit, 'GAMEPLAY_SIZE_LIMIT')
    rows.extend((key, size, expanded, offset+len(data), flag)
                for key, size, expanded, offset, flag in ENTRY.iter_unpack(index[11:]))
    return (data+extra, HEADER + struct.pack('<Q', len(rows)) +
            b''.join(ENTRY.pack(*row) for row in sorted(rows)))


def identity(path, digest):
    info = path.lstat()
    return [info.st_dev, info.st_ino, info.st_mode, digest]


def slots(framework, payloads):

    repo = api.safe_path(framework, 'Repository')
    import session_composer
    for path in repo.iterdir():
        match = re.fullmatch(r'(.+)_([0-9]{3})(?:\..*)?', path.name)
        if match and match[1] in session_composer.FAMILIES:
            require(int(match[2]) < 2, 'GAMEPLAY_PRIORITY_CONFLICT')
    files, originals = {}, {}
    for family, payload in payloads.items():
        require(family in session_composer.FAMILIES and payload, 'GAMEPLAY_PRIORITY_CONFLICT')
        paths = [repo/(family+'_001.'+ext) for ext in ('dat','idx')]
        if family in ('scenes','localizations','videos'):
            require(not any(repo.glob(family+'_[0-9][0-9][0-9].*')), 'MAP_SLOT_OCCUPIED')
        if family=='videos':
            require(set(payload)=={INTRO_ID} and len(payload[INTRO_ID])==INTRO_BYTES and
                    api.sha(payload[INTRO_ID]) == INTRO_SHA, 'GAMEPLAY_UNEXPECTED_VIDEO')
            files[paths[0].name]=payload[INTRO_ID]
            files[paths[1].name]=HEADER+struct.pack('<Q',1)+ENTRY.pack(INTRO_ID,INTRO_BYTES,INTRO_BYTES,0,0)
            continue
        pair = []
        if family == 'common' or (family in ('templates','textures-s3') and any(os.path.lexists(p) for p in paths)):
            if family == 'common':

                hashes = ['7776d9de70eb82c8f0569608f74de65307553153ae041a6ef707a3821c6be69c',
                          'dff2a277df6d904170765014c50a09436fc85ddfb350face977d2e84d7daa10b']
            else:
                journal = api.read_json(api.safe_path(framework,'Runtime/MenuResources.json'),0o600)
                require(journal['schema'] in (1,2) and len(journal['pairs']) == 1, 'GAMEPLAY_PENDING_MENU')
                hashes = journal['pairs'][0][:2] if family=='templates' else journal['pairs'][0][2:]
            require(len(hashes)==2, 'GAMEPLAY_INVALID_OVERLAY')
            for path, digest in zip(paths, hashes):
                blob, record = api.read_verified(path,max_bytes=slot_limit(path.name))
                require(record['sha256']==digest, 'GAMEPLAY_SLOT_CHANGED')
                originals[path.name] = identity(path, digest)
                pair.append(blob)
        files.update((p.name, blob) for p, blob in zip(paths, compose(payload, pair, slot_limit(paths[0].name))))
    return files, originals


def check_original(path, expected, links=1):
    require(path.is_file() and not path.is_symlink() and path.stat().st_nlink==links
            and path.stat().st_size <= slot_limit(path.name.removeprefix('old-')) and identity(path,api.sha(path.read_bytes()))==expected,
            'GAMEPLAY_ORIGINAL_CHANGED')


def inspect_session(framework, complete):
    stage = api.safe_path(framework, SESSION)
    repo = api.safe_path(framework, 'Repository')
    doc = api.read_json(stage/'files.json',0o600)
    require(isinstance(doc,dict), 'GAMEPLAY_INVALID_JOURNAL')

    legacy = 'schema' not in doc
    if legacy:
        files, originals = doc, {}
    else:
        require(doc.get('schema')==2 and isinstance(doc.get('files'),dict)
                and isinstance(doc.get('originals'),dict), 'GAMEPLAY_INVALID_JOURNAL')
        files, originals = doc['files'], doc['originals']
    names = set(files)
    allowed = r'(common_002|templates_00[12])\.(dat|idx)' if legacy else r'(common|templates|scenes|localizations|textures-s3|videos)_001\.(dat|idx)'
    def paired(keys):
        return all(Path(n).with_suffix(ext).name in keys for n in keys for ext in ('.idx','.dat'))
    require(len(names) in (2,4,6,8,10,12) and not any(n.startswith(('scenes_','localizations_','videos_')) for n in originals) and all(re.fullmatch(allowed,n) for n in names)
            and paired(names) and originals.keys() <= names and paired(originals),
            'GAMEPLAY_INVALID_PATH')
    actual = {p.name for p in stage.iterdir()}
    require(names|{'files.json'} <= actual <= names|{'files.json'}|{'old-'+n for n in originals},
            'GAMEPLAY_UNKNOWN_FILES')
    linked = []
    for name,digest in files.items():
        src, dst = api.safe_path(stage,name), api.safe_path(repo,name)
        present = os.path.lexists(dst)
        active = present and dst.samefile(src)
        require((not complete or active) and src.is_file() and src.stat().st_size <= slot_limit(name)
                and src.stat().st_nlink == 1+int(active) and api.sha(src.read_bytes())==digest,
                'GAMEPLAY_OWNERSHIP_CONFLICT')
        restored = present and not active
        if name in originals:
            old = api.safe_path(stage,'old-'+name)
            if os.path.lexists(old):
                check_original(old, originals[name], 1+int(restored))
                require(not restored or dst.samefile(old), 'GAMEPLAY_OCCUPIED')
            else:
                require(restored, 'GAMEPLAY_ORIGINAL_MISSING')
                check_original(dst, originals[name])
        else:
            require(not restored, 'GAMEPLAY_OCCUPIED')
        if active:
            linked.append(dst)
    return linked, originals


def verify_links(framework, complete):
    return inspect_session(framework,complete)[0]


def recover(framework):
    """Primero devolver los pares desplazados y después retirar el menú de sesiones antiguas."""
    import menu_resources
    restored = _recover_gameplay(framework)
    return menu_resources.recover(framework) or restored


def _recover_gameplay(framework):
    stage = api.safe_path(framework, SESSION)
    if not os.path.lexists(stage):
        return False
    repo = api.safe_path(framework, 'Repository')
    linked, originals = inspect_session(framework, False)
    for path in sorted(linked,key=lambda p:p.suffix,reverse=True):
        require(not path.is_symlink() and path.samefile(stage/path.name), 'GAMEPLAY_CHANGED')
        path.unlink()

    for name in sorted(originals,key=lambda n:Path(n).suffix):
        old, dst = stage/('old-'+name), repo/name
        if os.path.lexists(old):
            if not os.path.lexists(dst):
                os.link(old,dst)
            require(not dst.is_symlink() and dst.samefile(old), 'GAMEPLAY_OCCUPIED')
            check_original(old, originals[name], 2)
            old.unlink()
        check_original(dst, originals[name])
    with tempfile.TemporaryDirectory(dir=stage.parent) as tmp:
        stage.rename(Path(tmp)/'retired')
    return True


def publish(framework, files, originals):
    stage = api.safe_path(framework, SESSION)
    repo = api.safe_path(framework, 'Repository')
    require(not os.path.lexists(stage), 'GAMEPLAY_RECOVERY_REQUIRED')
    try:
        with tempfile.TemporaryDirectory(dir=stage.parent) as tmp:
            folder = Path(tmp)/'stage'
            folder.mkdir(mode=0o700)
            journal = dict(schema=2,files={n:api.sha(b) for n,b in files.items()},originals=originals)
            for name, blob in {**files,'files.json':json.dumps(journal).encode()}.items():
                with (folder/name).open('xb') as stream:
                    os.fchmod(stream.fileno(),0o600)
                    stream.write(blob)
                    stream.flush()
                    os.fsync(stream.fileno())
            folder.rename(stage)
        inspect_session(framework,False)
        for name in sorted(originals,key=lambda n:Path(n).suffix,reverse=True):
            check_original(repo/name, originals[name])
            (repo/name).rename(stage/('old-'+name))
        for name in sorted(files,key=lambda n:Path(n).suffix):
            os.link(stage/name,repo/name)
        verify_links(framework, True)
    except (Exception, KeyboardInterrupt):
        recover(framework)
        raise


def combine(plans, *, composer=None):


    import session_composer
    bus = composer if composer is not None else session_composer.SessionComposer()
    profiles, merged, owners = {}, {}, []
    effective = {'members':{},'indices':{}}
    for plan in plans:
        require(isinstance(plan,dict) and isinstance(plan.get('profile'),str),'GAMEPLAY_PROFILE_MISMATCH')
        digest = plan['profile']
        if digest not in profiles:
            for name in ('Profile','Extended','Range','Accelerated','Research'):
                profile = api.read_json(Path(api.__file__).with_name('Gameplay'+name+'.json'))
                profiles[api.identity(profile)] = profile
                if digest in profiles:
                    break
        require(digest in profiles,'GAMEPLAY_PROFILE_MISMATCH')
        profile = profiles[digest]
        selected, names = select(plan,profile,composer=bus)
        if not selected:
            continue
        for owner in names:
            require(owner not in owners,'GAMEPLAY_DUPLICATE_OWNER '+owner)
            owners.append(owner)
        require(not effective['indices'] or effective['indices']==profile['indices'],'GAMEPLAY_INDEX_CONFLICT')
        effective['indices']=profile['indices']
        if 'research_curve' in profile and any('workshops.rate.1' in plan['mods'][n]['changes'] for n in names):
            effective['research_curve']=profile['research_curve']
        for key,edits in selected.items():
            member = profile['members'][key]
            require(effective['members'].setdefault(key,member)==member,'GAMEPLAY_MEMBER_CONFLICT')
            merged.setdefault(key,[]).extend(edits)
    for edits in merged.values():
        edits.sort()
        require(all(a[0]+4<=b[0] for a,b in zip(edits,edits[1:])),'GAMEPLAY_OVERLAP')
    return effective,merged,sorted(owners)


def building_spec(plan,packages):
    """Relacionar la solicitud con los objetos de su propio diseño ya validado."""
    import mods, frostmaps
    if not plan:
        return None
    requested=[row for row in api.parse_json(plan)['mods'] if 'building' in row['behavior']]
    if not requested:
        return None
    require(len(requested)==1,'BUILDING_PROFILE_LIMIT')
    item=requested[0]
    doc=item['behavior']
    cfg=doc['building']
    title=doc.get('panel',{}).get('title') if type(doc.get('panel')) is dict else None
    require(type(cfg) is dict and (set(cfg)=={'description'} or set(cfg)=={'description','sheet'}),'BUILDING_METADATA')
    if 'sheet' in cfg:
        import frostbuilding
        require(frostbuilding.supports_building_sheet(),'BUILDING_SHEET_PROFILE')
    for text,limit in ((title,64),(cfg['description'],160)):
        require(type(text) is str and text.strip() and len(text)<=limit and text.isprintable()
                and '@' not in text,'BUILDING_TEXT')
    targets=[doc['template'],*doc.get('templates',[])]
    require(bool(targets) and len(set(targets))==len(targets),'BUILDING_TARGETS')
    folder,_,content=next(row for row in packages if row[0].name==item['id'])
    designs=[k for k in content if mods.MAP.fullmatch(k)]
    require(len(designs)==1,'BUILDING_NEEDS_MAP')
    path=designs[0]
    raw,info=api.read_verified(api.safe_path(folder,path),max_bytes=8*1024*1024)
    require(content[path]==info['sha256'],'BUILDING_MAP_CHANGED')
    design=api.parse_json(raw)
    require(design['scene']=='13c36b98','BUILDING_SCENE')
    base='ef89bf3e0a1a40bfa149355bdc4e83b5'
    root='573288e006aed9ba644e97598e40f0b8'
    own=set()
    for obj in design['design']['objects']:
        if obj['enabled'] and obj.get('role',{}).get('template')==base:
            key=frostmaps.validate_object(obj)
            own.add(api.sha(('FrostRole/1/'+root+'/'+key+'/'+base).encode())[:32])
    require(set(targets)<=own,'BUILDING_TARGET_OWNERSHIP')
    return dict(templates=targets,title=title,description=cfg['description'],
                key='FF'+api.sha(item['id'].lower().encode())[:24])


def _merge_lang_diff(bus, lang_id, after_bytes, owner, base_bytes):
    """Extraer claves nuevas o modificadas frente a base_bytes y fusionarlas en SessionComposer."""
    import session_composer
    base_rows = session_composer._parse_lang(base_bytes)
    after_rows = session_composer._parse_lang(after_bytes)
    base_map = {k: v for _, k, v in base_rows}
    delta = {k: v for _, k, v in after_rows if base_map.get(k) != v}
    if delta:
        bus.merge_lang(lang_id, delta, owner, lambda *_: base_bytes)


def _merge_catalog_step(bus, step_catalog, owner, base_loader):
    """Extraer altas de Graphics del paso actual y fusionarlas acumulativamente en 0xfdf27723."""
    import session_composer
    additions, kinds = session_composer.extract_catalog_additions(step_catalog)
    if additions:
        bus.merge_template_catalog(additions, kinds, owner, base_loader, windows=bool(api.platform_io))


def _merge_scenarios_cities(bus, step_scenarios, owner, base_scenarios):
    """Combinar nuevas ciudades en common/e4b887d4 preservando ediciones previas del bus."""
    if 0xe4b887d4 not in bus.payload.get('common', {}):
        bus.put_member('common', 0xe4b887d4, step_scenarios, allow_replace=False, owner=owner, mode='STRUCTURAL_CODEC')
        return
    import tree_scenarios as sc
    base_model = sc.parse(base_scenarios)
    step_model = sc.parse(step_scenarios)
    curr_bytes = bus.get_member('common', 0xe4b887d4)
    curr_model = sc.parse(curr_bytes)
    base_ids = {c['id'] for c in base_model['cities']}
    curr_ids = {c['id'] for c in curr_model['cities']}
    added = [c for c in step_model['cities'] if c['id'] not in base_ids]
    for city_entry in added:
        bus.claim('world:city_id', city_entry['id'], owner)
        require(city_entry['id'] not in curr_ids, 'CITY_CONFLICT')
        curr_model['cities'].append(city_entry)
        curr_ids.add(city_entry['id'])
    merged = sc.serialize(curr_model)
    require(sc.serialize(sc.parse(merged)) == merged, 'CITY_SERIALIZE')
    bus.put_member('common', 0xe4b887d4, merged, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')


class CompilationReport(dict):
    """La sesión viaja con el informe sin incluir el bus en el JSON publicado."""

    def __init__(self, composer, **fields):
        super().__init__(fields)
        self.composer = composer


def compile_content(framework, packages, legacy=True, replace_scene=None, *, city_motion=None,
                    composer=None, base_updates=None, native_menus=()):
    """Misma composición en el editor y en AUTO. Solo prepare publica la sesión."""
    import mods, frostmaps, frosttrees, frostmesh, session_composer
    bus = composer if composer is not None else session_composer.SessionComposer()
    if base_updates is not None:
        import frostupdates
        frostupdates.register_in_composer(bus, base_updates)
    payload = bus.payload
    external={}
    definitions={}
    plans=[]
    maps={}
    map_owners={}
    menus=[]
    terrains=[]
    cities=[]
    endless_list=[]
    campaigns=[]
    hosts={}
    trees={}
    tree_owners={}
    configs=[]
    needs_frost162=False
    if legacy:
        if os.path.lexists(framework/PLAN):
            path=api.safe_path(framework,PLAN)
            plans.append(api.parse_json(api.read_verified(path,max_bytes=api.DOCUMENT_BYTES)[0]))
        for path in frostmaps.paths(framework):
            if replace_scene and api.read_json(path).get('scene')==replace_scene:
                continue
            maps[path]=None
        trees.update(dict.fromkeys(frosttrees.paths(framework)))
    behavior_data=mods.behavior_plan(packages)
    for folder,spec,content in packages:
        name=folder.name
        pairs=frostmesh.models(content)
        if mods.TYPES in content:
            raw,record=api.read_verified(api.safe_path(folder,mods.TYPES),max_bytes=api.DOCUMENT_BYTES)
            require(record['sha256']==content[mods.TYPES],'TYPES_CHANGED')
            rows=api.parse_json(raw)
            require(isinstance(rows,list) and all(isinstance(row,dict) and isinstance(row.get('costs'),dict)
                    for row in rows),'TYPES_RECORD')
            if any(row['costs'].get('hours')==0 for row in rows):
                require(spec.get('typesProfile')==mods.TYPES_PROFILE,'TYPES_GENERATOR_PROFILE')
            definitions[name]=(rows,folder,content,pairs)
            pairs={}
        for key,digest in content.items():
            path=folder.packed if isinstance(folder,mods.CityArchive) else api.safe_path(folder,key)
            if (key in (mods.NATIVE,mods.NATIVE_SOURCE,mods.BEHAVIOR,mods.TYPES)
                    or frostmesh.ASSET.fullmatch(key) or mods.CAMPAIGN_ASSET.fullmatch(key)
                    or mods.SELECTOR_ASSET.fullmatch(key)):
                continue
            if mods.CITY.fullmatch(key):
                uses_motion='cityProfile' in spec
                if uses_motion:
                    require(city_motion is not None and not legacy and not api.platform_io and
                            spec['cityProfile']==mods.CITY_PROFILE,'CITY_LOCAL_REQUIRED')
                cities.append((name,path,digest,spec['name'],uses_motion))
            elif mods.ENDLESS.fullmatch(key):
                endless_list.append((name,path,digest))
            elif mods.SELECTOR.fullmatch(key):
                hosts[name]=mods.selector_recipe(folder,key,digest)
            elif mods.MENU.fullmatch(key):
                menus.append((name,path,digest))
            elif mods.TERRAIN.fullmatch(key):
                target=next((v for k,v in content.items() if mods.MAP.fullmatch(k)),None)
                terrains.append((name,path,digest,target))
            elif mods.MAP.fullmatch(key):
                maps[path]=digest
                map_owners[digest]=name
                if pairs:
                    require(digest not in external,'MESH_DUPLICATE_MAP')
                    external[digest]=(folder,content,pairs)
            elif mods.CAMPAIGN.fullmatch(key):
                needs_frost162=True
                campaigns.append((name,key,path,digest))
            elif mods.TREE.fullmatch(key):
                if key.startswith('Campaigns/'):
                    raw_c,info_c=api.read_verified(path,max_bytes=api.DOCUMENT_BYTES)
                    require(digest==info_c['sha256'],'CAMPAIGN_CHANGED '+name)
                    doc_c=api.parse_json(raw_c)
                    campaigns.append((name,key,path,digest))
                    if isinstance(doc_c,dict) and doc_c.get('schema')=='FrostCampaign/1':
                        needs_frost162=True
                        continue
                trees[path]=digest
                tree_owners[path]=name
            elif mods.CONFIG.fullmatch(key):
                configs.append((name,key,path,digest))
            else:
                require(key in (mods.GAMEPLAY,'Gameplay.json'),'MOD_CONTENT_PATH '+name)
                raw,info=api.read_verified(path,max_bytes=api.DOCUMENT_BYTES)
                require(digest==info['sha256'],'GAMEPLAY_CHANGED '+name)
                doc=api.parse_json(raw)
                require(isinstance(doc,dict) and isinstance(doc.get('mods'),dict) and
                        list(doc['mods'])==[name.lower()] and isinstance(doc['mods'][name.lower()],dict) and
                        doc['mods'][name.lower()].get('enabled') is True,'GAMEPLAY_OWNER '+name)
                plans.append(doc)
    if needs_frost162 and base_updates is None:

        import frostcampaign
        frostcampaign.ensure_frost162(framework,bus)
    profile,selected,owners=combine(plans,composer=bus)
    gameplay=members(framework,profile,selected) if selected else {}
    _,report=frostmaps.payloads(framework,members,files=maps,external=external,
                                changes=gameplay.get('templates'),composer=bus,owners=map_owners)
    gameplay_owner=owners[0] if len(owners)==1 else 'frostgameplay'
    if selected:
        base_gameplay=members(framework,profile,{k:[] for k in selected})
        if not hasattr(bus,'gameplay_splices'):
            bus.gameplay_splices={}
        curve=profile.get('research_curve')
        splices_by_member={}
        for plan in plans:
            p_profile=None
            for name in ('Profile','Extended','Range','Accelerated','Research'):
                cand=api.read_json(Path(api.__file__).with_name('Gameplay'+name+'.json'))
                if api.identity(cand)==plan['profile']:
                    p_profile=cand
                    break
            if p_profile is None:
                continue
            for owner_id,spec_row in plan['mods'].items():
                if not spec_row['enabled']:
                    continue
                for field,val in spec_row['changes'].items():
                    key_hex,pos,fmt,before=p_profile['fields'][field]
                    fam=p_profile['members'][key_hex][0]
                    ident=int(key_hex,16)
                    if fmt=='<i':
                        val=int(val)
                    size=struct.calcsize(fmt)
                    splices_by_member.setdefault((fam,ident),[]).append(
                        (pos,size,struct.pack(fmt,val),owner_id)
                    )
        for family,data in gameplay.items():
            for ident,body in data.items():
                base_raw=base_gameplay[family][ident]
                bus.base_cache[(family,ident)]=base_raw
                is_curve=bool(curve and f'{ident:08x}'==curve[0] and len(body)!=len(base_raw))
                if not is_curve:
                    splices=sorted(splices_by_member.get((family,ident),[]),key=lambda r:r[0])
                    bus.gameplay_splices[(family,ident)]=splices
                    for pos,size,_,o_id in splices:
                        bus.claim_range(family,ident,pos,pos+size,o_id)
                bus.put_member(family,ident,body,allow_replace=False,owner=gameplay_owner,
                               mode='STRUCTURAL_CODEC' if is_curve else 'BASE_SPLICE',
                               delta_bytes=len(body)-len(base_raw))
    edits=None
    if trees:
        with bus.composing_updates():
            edits=frosttrees.apply(framework,members,payload,trees,composer=bus,owners=tree_owners)
    result=CompilationReport(bus,mods=owners,fields=sum(map(len,selected.values())),
                plan_sha256=api.identity(plans[0] if len(plans)==1 else plans))
    if behavior_data:
        result['behaviors']=api.sha(behavior_data)
        building=building_spec(behavior_data,packages)
        if building:
            require(not terrains,'BUILDING_SCENE_CONFLICT')
            result['building']=building
            for item in api.parse_json(behavior_data)['mods']:
                doc=item['behavior']
                if 'sheet' in doc.get('building',{}):
                    import frostbuilding
                    frostbuilding.add_sheet(framework,members,payload,doc['panel'],doc['building']['sheet'],
                                            composer=bus,owner=item['id'])
                    result['buildingSheet']=item['id']
    if packages:
        result['packages']=[folder.name for folder,_,_ in packages]
    if menus:
        import frostmenu
        menu_results=[]
        for owner,path,digest in menus:
            with bus.composing_updates():
                m_res=frostmenu.apply(framework,members,payload,path,digest,composer=bus,owner=owner)
            menu_results.append(m_res)
        if len(menu_results)==1:
            result['menu']=menu_results[0]
        else:
            result['menus']=menu_results
            result['menu']=dict(
                templates=sorted({t for r in menu_results for t in r.get('templates',[])}),
                spanish=sum(r.get('spanish',0) for r in menu_results),
                decorative=sum(r.get('decorative',0) for r in menu_results))
    if edits:
        result['trees']=edits
    terrain_results=[]
    terrain_by_owner={}
    terrain_targets={}
    if terrains:
        import frostterrain
        for owner,path,digest,target in terrains:
            scene=None
            if target:
                matches=[k for k,v in report.items() if v['sha256']==target]
                require(len(matches)==1,'TERRAIN_DESIGN')
                scene=matches[0]
            t_res=frostterrain.apply(framework,payload,path,digest,scene,composer=bus,owner=owner)
            terrain_results.append(t_res)
            terrain_by_owner[owner]=t_res
            terrain_targets[owner]=target
        result['terrain']=terrain_results[0]
        if len(terrain_results)>1:
            result['terrains']=terrain_results
    endless_results=[]
    if endless_list:
        import frostendless
        for owner,path,digest in endless_list:
            t_info=terrain_by_owner.get(owner)
            if t_info is None and len(terrain_results)==1:
                t_info=terrain_results[0]
            target=terrain_targets.get(owner)
            require(t_info is not None and ('fb7bd11e' not in report or (target and report['fb7bd11e']['sha256']==target)),
                    'ENDLESS_MAP_CONFLICT')
            e_res=frostendless.apply(framework,payload,t_info,path,digest,owner,composer=bus,owner=owner)
            endless_results.append(e_res)
    require(city_motion is None or any(u for *_,u in cities),'CITY_LOCAL_REQUIRED')
    if cities:
        import frostcity, frostendless as fe
        endless_profile=None
        tree_profile=None
        for owner,path,digest,city_title,uses_motion in cities:
            if api.platform_io:
                if endless_profile is None:
                    endless_profile=api.read_json(Path(api.__file__).with_name('EndlessProfile.json'))
                    tree_profile=api.read_json(Path(api.__file__).with_name('TreeProfile.json'))
                bus.claim('city',owner.lower(),owner)
                step_payload={}
                c_res=api.platform_io.city(framework,step_payload,path,digest,owner)
                require(c_res['name']==city_title,'CITY_LABEL')
                step_common=step_payload.get('common',{})
                if fe.ENDLESS in step_common:
                    bus.put_member('common',fe.ENDLESS,step_common[fe.ENDLESS],
                                   allow_replace=True,owner=owner,mode='STRUCTURAL_CODEC')
                if fe.SCENARIOS in step_common:
                    base_sc=bus.get_base_member(
                        'common',fe.SCENARIOS,
                        lambda fam,key,p=endless_profile: members(framework,p,{'e4b887d4':[]})[fam][key])
                    _merge_scenarios_cities(bus,step_common[fe.SCENARIOS],owner,base_sc)
                for lid,body in step_payload.get('localizations',{}).items():
                    base_lang=bus.get_base_member(
                        'localizations',lid,
                        lambda fam,key,p=tree_profile: members(framework,p,{f'{key:08x}':[]})[fam][key])
                    _merge_lang_diff(bus,lid,body,owner,base_lang)
                for ident,body in step_payload.get('templates',{}).items():
                    if ident==frostmesh.CATALOG:
                        _merge_catalog_step(
                            bus,body,owner,
                            lambda fam,key,p=endless_profile: members(framework,p,{'fdf27723':[]})[fam][key])
                    else:
                        bus.put_member('templates',ident,body,allow_replace=False,owner=owner,mode='FULL_REPLACE')
                for family in ('scenes','textures-s3'):
                    for ident,body in step_payload.get(family,{}).items():
                        bus.put_member(family,ident,body,allow_replace=False,owner=owner,mode='FULL_REPLACE')
            else:
                c_res=frostcity.apply(framework,payload,path,digest,owner,
                                      motion=city_motion if uses_motion else None,
                                      composer=bus,owner=owner)
                require(c_res['name']==city_title,'CITY_LABEL')
            endless_results.append(c_res)
    if endless_results:
        result['endless']=endless_results[0]
        if len(endless_results)>1:
            result['endless_list']=endless_results
    if definitions:
        import frostbuilding
        require(not result.get('building'),'TYPES_PROFILE')
        result['types']=frostbuilding.compile_types(framework,members,definitions,payload,composer=bus)
        if behavior_data:
            for item in api.parse_json(behavior_data)['mods']:
                doc=item['behavior']
                if '_native' in doc:
                    link=doc['_native']
                    frostbuilding.add_sheet(framework,members,payload,doc['panel'],doc['sheet'],link['route'],link['tab'],
                                            composer=bus,owner=item['id'])
                    result.setdefault('typeSheets',{})[doc['template']]=link
    if campaigns or hosts:
        import frostcampaign
        if hosts:
            frostcampaign.register_hosts(bus, hosts, framework=framework, packages=packages)
            result['campaignHosts'] = list(hosts)
        if campaigns:
            result['campaigns']=frostcampaign.apply(framework,members,payload,campaigns,composer=bus,packages=packages)
    if configs:
        import frostconfig
        result['configs']=frostconfig.apply(framework,members,payload,configs,composer=bus)
    if hosts or bus.ui_requests.get('scenario_groups'):
        import frostcampaign
        group_manifest=frostcampaign.finalize_scenario_groups(framework,bus)
        if group_manifest is not None:
            result['scenarioGroups']=group_manifest
    if report:
        result['maps']=report
    if native_menus:
        import menu_resources
        menu_resources.compose(framework,native_menus,bus)
    for family in [k for k,v in payload.items() if not v]:
        del payload[family]
    return payload,result


def prepare(framework, menu_status, packages=(), *, compiled=None):

    require(not os.path.lexists(api.safe_path(framework, SESSION)), 'GAMEPLAY_RECOVERY_REQUIRED')
    try:
        payload,result=compiled if compiled is not None else compile_content(framework,packages)
        require(not ('building' in result or 'types' in result) or result.get('buildingApplied') is True,'BUILDING_NOT_COMPOSED')
        if not payload:
            return None
        require(menu_status != 'BLOCKED', 'GAMEPLAY_MENU_BLOCKED')
        files, originals = slots(framework, payload)
        result.update(files=sorted(files),merged=sorted(originals))
        publish(framework, files, originals)
        return dict(result)
    except (Exception, KeyboardInterrupt) as error:

        recover(framework)
        if isinstance(error,(KeyError,TypeError,RecursionError,struct.error,zlib.error)):
            raise ValueError('GAMEPLAY_INVALID_DATA') from error
        raise
