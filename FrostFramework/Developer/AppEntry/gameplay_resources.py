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


def select(plan, profile):
    require(isinstance(plan, dict) and set(plan) == {'schema','profile','mods'}
            and plan['schema'] == 'FrostGameplay/1' and plan['profile'] == api.identity(profile),
            'GAMEPLAY_PROFILE_MISMATCH')
    mods = plan['mods']
    require(isinstance(mods, dict) and len(mods) <= 64, 'GAMEPLAY_INVALID_MODS')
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
            if field in owners:
                raise ValueError('GAMEPLAY_CONFLICT '+owners[field]+' '+owner+' '+field)
            key, offset, fmt, base = profile['fields'][field]
            allowed = profile.get('allowed', {})
            free_core = (field=='98c676299c50c1841a4568ff11d61bde.construction.steam_cores'
                         and fmt=='<i' and base==1 and allowed.get(field)==0 and type(value) is int and value==0)
            require(free_core or (type(value) in (int,float) and 0 < value <= 16777215), 'GAMEPLAY_RANGE')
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
INTRO_BUFFERED_SHA = 'faf77cec8d9adce1a04c6d97523c08d0680dfc8b24be9fbc5a7b0bb2e42d7cc0'
INTRO_SHA = '34ee52092f3865c29a61bc21b7d29128001f8a21d2057dbc96c4e71f6dd5e65c'


def slot_limit(name):
    if name == 'videos_001.dat':
        return INTRO_BYTES


    if name == 'textures-s3_001.dat':
        return 144*1024*1024
    if name == 'localizations_001.dat':
        return 12*1024*1024
    return 64*1024*1024 if name.startswith('textures-s3_') else LIMIT


def pack(payload,limit=LIMIT):
    data = bytearray()
    index = bytearray(HEADER + struct.pack('<Q', len(payload)))
    for ident, body in sorted(payload.items()):
        codec = zlib.compressobj(6 if limit>LIMIT else 9,zlib.DEFLATED,31)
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
    files, originals = {}, {}
    for family, payload in payloads.items():
        require(family in ('templates','common','scenes','localizations','textures-s3','videos') and payload and
                not any(repo.glob(family+'_00[23].*')), 'GAMEPLAY_PRIORITY_CONFLICT')
        paths = [repo/(family+'_001.'+ext) for ext in ('dat','idx')]
        if family in ('scenes','localizations','videos'):
            require(not any(repo.glob(family+'_[0-9][0-9][0-9].*')), 'MAP_SLOT_OCCUPIED')
        if family=='videos':
            require(set(payload)=={INTRO_ID} and len(payload[INTRO_ID])==INTRO_BYTES and
                    api.sha(payload[INTRO_ID]) in (INTRO_SHA,INTRO_BUFFERED_SHA), 'GAMEPLAY_UNEXPECTED_VIDEO')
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
    try:
        inspect_session(framework,False)
        for name in sorted(originals,key=lambda n:Path(n).suffix,reverse=True):
            check_original(repo/name, originals[name])
            (repo/name).rename(stage/('old-'+name))
        for name in sorted(files,key=lambda n:Path(n).suffix):
            os.link(stage/name,repo/name)
        verify_links(framework, True)
    except (OSError,ValueError,RuntimeError):
        recover(framework)
        raise


def combine(plans):


    profiles, merged, owners, taken = {}, {}, [], {}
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
        selected, names = select(plan,profile)
        if not selected:
            continue
        for owner in names:
            require(owner not in owners,'GAMEPLAY_DUPLICATE_OWNER '+owner)
            owners.append(owner)
            require(len(owners)<=64,'GAMEPLAY_INVALID_MODS')
            for field in plan['mods'][owner]['changes']:
                if field in taken:
                    raise ValueError('GAMEPLAY_CONFLICT '+taken[field]+' '+owner+' '+field)
                taken[field]=owner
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
    require(len(requested)==1 and not api.platform_io,'BUILDING_PROFILE_LIMIT')
    item=requested[0]
    doc=item['behavior']
    cfg=doc['building']
    title=doc.get('panel',{}).get('title') if type(doc.get('panel')) is dict else None
    require(type(cfg) is dict and (set(cfg)=={'description'} or set(cfg)=={'description','sheet'}),'BUILDING_METADATA')
    for text,limit in ((title,64),(cfg['description'],160)):
        require(type(text) is str and text.strip() and len(text)<=limit and text.isprintable()
                and '@' not in text,'BUILDING_TEXT')
    targets=[doc['template'],*doc.get('templates',[])]
    require(1<=len(targets)<=8 and len(set(targets))==len(targets),'BUILDING_TARGETS')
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


def compile_content(framework, packages, legacy=True, replace_scene=None, *, city_motion=None):
    """Misma composición en el editor y en AUTO. Solo prepare publica la sesión."""
    import mods, frostmaps, frosttrees, frostmesh
    external={}
    definitions={}
    plans=[]
    maps={}
    menu=None
    terrain=None
    city=None
    endless=None
    trees={}
    if legacy:
        if os.path.lexists(framework/PLAN):
            path=api.safe_path(framework,PLAN)
            plans.append(api.parse_json(api.read_verified(path,max_bytes=131072)[0]))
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
            raw,record=api.read_verified(api.safe_path(folder,mods.TYPES),max_bytes=65536)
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
            if key in (mods.NATIVE,mods.BEHAVIOR,mods.TYPES) or frostmesh.ASSET.fullmatch(key):
                continue
            if mods.CITY.fullmatch(key):
                require(city is None,'CITY_SESSION_CONFLICT')
                require(('cityProfile' in spec)==(city_motion is not None) and
                        (city_motion is None or (not legacy and not api.platform_io and
                        spec['cityProfile']==mods.CITY_PROFILE)),'CITY_LOCAL_REQUIRED')
                city=(path,digest,name)
                city_title=spec['name']
            elif mods.ENDLESS.fullmatch(key):
                require(endless is None,'ENDLESS_SESSION_CONFLICT')
                endless=(path,digest,name)
            elif mods.MENU.fullmatch(key):
                require(menu is None,'MENU_SESSION_CONFLICT')
                menu=(path,digest)
            elif mods.TERRAIN.fullmatch(key):
                require(terrain is None,'TERRAIN_SESSION_CONFLICT')
                target=next((v for k,v in content.items() if mods.MAP.fullmatch(k)),None)
                terrain=(path,digest,target)
            elif mods.MAP.fullmatch(key):
                maps[path]=digest
                if pairs:
                    require(digest not in external,'MESH_DUPLICATE_MAP')
                    external[digest]=(folder,content,pairs)
            elif mods.TREE.fullmatch(key):
                trees[path]=digest
            else:
                require(key in (mods.GAMEPLAY,'Gameplay.json'),'MOD_CONTENT_PATH '+name)
                raw,info=api.read_verified(path,max_bytes=131072)
                require(digest==info['sha256'],'GAMEPLAY_CHANGED '+name)
                doc=api.parse_json(raw)
                require(isinstance(doc,dict) and isinstance(doc.get('mods'),dict) and
                        list(doc['mods'])==[name.lower()] and isinstance(doc['mods'][name.lower()],dict) and
                        doc['mods'][name.lower()].get('enabled') is True,'GAMEPLAY_OWNER '+name)
                plans.append(doc)
    profile,selected,owners=combine(plans)
    gameplay=members(framework,profile,selected) if selected else {}
    payload,report=frostmaps.payloads(framework,members,files=maps,external=external,
                                     changes=gameplay.get('templates'))
    for family,data in gameplay.items():
        target=payload.setdefault(family,{})
        require(target.keys().isdisjoint(data),'MAP_GAMEPLAY_MEMBER_CONFLICT')
        target.update(data)
    edits=frosttrees.apply(framework,members,payload,trees) if trees else None
    result=dict(mods=owners,fields=sum(map(len,selected.values())),
                plan_sha256=api.identity(plans[0] if len(plans)==1 else plans))
    if behavior_data:
        result['behaviors']=api.sha(behavior_data)
        building=building_spec(behavior_data,packages)
        if building:
            require(not (city or endless or terrain),'BUILDING_SCENE_CONFLICT')
            result['building']=building
            for item in api.parse_json(behavior_data)['mods']:
                doc=item['behavior']
                if 'sheet' in doc.get('building',{}):
                    import frostbuilding
                    frostbuilding.add_sheet(framework,members,payload,doc['panel'],doc['building']['sheet'])
                    result['buildingSheet']=item['id']
    if packages:
        result['packages']=[folder.name for folder,_,_ in packages]
    if menu:
        import frostmenu
        result['menu']=frostmenu.apply(framework,members,payload,*menu)
    if edits:
        result['trees']=edits
    if terrain:
        import frostterrain
        path,digest,target=terrain
        scene=None
        if target:
            matches=[k for k,v in report.items() if v['sha256']==target]
            require(len(matches)==1,'TERRAIN_DESIGN')
            scene=matches[0]
        result['terrain']=frostterrain.apply(framework,payload,path,digest,scene)
    if endless:
        import frostendless
        require(terrain and (not report or (target and set(report)=={'fb7bd11e'})),
                'ENDLESS_MAP_CONFLICT')
        result['endless']=frostendless.apply(framework,payload,result['terrain'],*endless)
    require(city_motion is None or city is not None,'CITY_LOCAL_REQUIRED')
    if city:
        import frostcity


        require(not (menu or terrain or endless or trees or plans)
                and all(v.get('roles') and not v.get('landship') for v in report.values())
                and set(payload)<={'templates','textures-s3','scenes'},'CITY_SESSION_CONFLICT')
        if api.platform_io:
            result['endless']=api.platform_io.city(framework,payload,*city)
        else:
            result['endless']=frostcity.apply(framework,payload,*city,motion=city_motion)
        require(result['endless']['name']==city_title,'CITY_LABEL')
    if definitions:
        import frostbuilding
        require(not (city or endless or result.get('building')),'TYPES_PROFILE')
        result['types']=frostbuilding.compile_types(framework,members,definitions,payload)
        if behavior_data:
            for item in api.parse_json(behavior_data)['mods']:
                doc=item['behavior']
                if '_native' in doc:
                    link=doc['_native']
                    frostbuilding.add_sheet(framework,members,payload,doc['panel'],doc['sheet'],link['route'],link['tab'])
                    result.setdefault('typeSheets',{})[doc['template']]=link
    if report:
        result['maps']=report
    return payload,result


def prepare(framework, menu_status, packages=(), *, compiled=None):
    try:
        payload,result=compiled if compiled is not None else compile_content(framework,packages)
        require(not ('building' in result or 'types' in result) or result.get('buildingApplied') is True,'BUILDING_NOT_COMPOSED')
        if not payload:
            return None
        require(menu_status != 'BLOCKED', 'GAMEPLAY_MENU_BLOCKED')
        files, originals = slots(framework, payload)
        result.update(files=sorted(files),merged=sorted(originals))
        publish(framework, files, originals)
        return result
    except (KeyError,TypeError,RecursionError,struct.error,zlib.error) as error:
        raise ValueError('GAMEPLAY_INVALID_DATA') from error
