"""Actualizaciones declarativas del juego. AUTO valida la capa antes de descubrir mods."""
import re
import integration as api
import gameplay_resources as gp
import tree_tables as lang

require = api.require
ID = re.compile(r'[a-z][a-z0-9_-]{0,47}')
HASH = re.compile('[a-f0-9]{64}')
FAMILIES = {'common', 'templates', 'scenes', 'localizations'}


TEAM_KEY_SHA = '531a5c4834745f3b389909556b36eb5ecaea0758e8b3b0e5bb8ea267defc590f'
FROST162_FOLDER = 'v1.6.2'


class UpdateSpec(dict):
    origin = 'unsigned'


def update_origin(folder,raw):
    """La firma opcional identifica al autor. No concede permisos adicionales."""
    import subprocess
    import tempfile
    from pathlib import Path
    sidecar = api.safe_path(folder,'update.sig')
    require(not sidecar.is_symlink(),'UPDATE_SIGNATURE_PATH')
    if not sidecar.exists():
        return 'unsigned'
    sig = api.parse_json(api.read_verified(sidecar,max_bytes=8192)[0])
    require(isinstance(sig,dict) and set(sig)=={'publicKey','signature'}
            and isinstance(sig['publicKey'],str) and sig['publicKey'].isascii()
            and sig['publicKey'].startswith('-----BEGIN PUBLIC KEY-----')
            and isinstance(sig['signature'],str) and re.fullmatch('[0-9a-f]{2,2048}',sig['signature']),
            'UPDATE_SIGNATURE_FORMAT')
    public = sig['publicKey'].encode('ascii')
    if api.platform_io:
        require(api.platform_io.verify_signature(public,bytes.fromhex(sig['signature']),b'FrostUpdate/2\n'+raw),
                'UPDATE_SIGNATURE_INVALID')
        return 'team' if api.sha(public)==TEAM_KEY_SHA else 'third-party'
    with tempfile.TemporaryDirectory() as work:
        key,signature = Path(work)/'public.pem',Path(work)/'signature'
        key.write_bytes(public)
        signature.write_bytes(bytes.fromhex(sig['signature']))
        try:
            result = subprocess.run(['/usr/bin/openssl','dgst','-sha256','-verify',str(key),
                                     '-signature',str(signature)],input=b'FrostUpdate/2\n'+raw,
                                    capture_output=True,timeout=5)
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError('UPDATE_SIGNATURE_TIMEOUT') from exc
        require(result.returncode==0,'UPDATE_SIGNATURE_INVALID')
    return 'team' if api.sha(public)==TEAM_KEY_SHA else 'third-party'


def update_folder(spec):
    return FROST162_FOLDER if spec['id']=='frost162' else spec['id']


def manifests(framework,game_version='1.6.1'):
    root = api.safe_path(framework, 'updates')
    if not root.exists():
        return []
    found = []
    for path in sorted(root.iterdir()):
        name = path.name
        if name.startswith('.') or name.lower().endswith('.disabled'):
            continue
        require((ID.fullmatch(name) or name==FROST162_FOLDER)
                and not path.is_symlink() and path.is_dir(), 'UPDATE_FOLDER '+name)
        source = api.safe_path(root, name+'/update.json')
        raw, meta = api.read_verified(source, max_bytes=1024*1024)
        spec = api.parse_json(raw)
        require(isinstance(spec,dict) and set(spec)=={'schema','id','version','gameVersion','order','resources'}
                and spec['schema'] in ('FrostUpdate/1','FrostUpdate/2') and spec['gameVersion']==game_version
                and isinstance(spec['id'],str) and ID.fullmatch(spec['id'])
                and isinstance(spec['version'],str) and re.fullmatch(r'[0-9]{1,5}(\.[0-9]{1,5}){2}',spec['version'])
                and type(spec['order']) is int and 0<=spec['order']<=65535
                and isinstance(spec['resources'],list) and bool(spec['resources']),
                'UPDATE_MANIFEST '+name)
        require(name==update_folder(spec),'UPDATE_FOLDER_MISMATCH '+name)
        require(all(other['id']!=spec['id'] for other,_ in found),'UPDATE_DUPLICATE_ID '+spec['id'])
        spec=UpdateSpec(spec)
        spec.origin=update_origin(path,raw)
        found.append((spec,meta['sha256']))
    return sorted(found,key=lambda row:(row[0]['order'],row[0]['id']))


def splice(source, edits):
    require(isinstance(edits,list) and bool(edits), 'UPDATE_EDITS')
    out = bytearray()
    last = 0
    for edit in edits:
        require(isinstance(edit,list) and len(edit)==3, 'UPDATE_SPLICE')
        pos, count, value = edit
        require(type(pos) is int and type(count) is int and last<=pos<=len(source)
                and 0<=count<=len(source)-pos and isinstance(value,str), 'UPDATE_OFFSET')
        out.extend(source[last:pos])
        out.extend(bytes.fromhex(value))
        last = pos+count
    out.extend(source[last:])
    require(0<len(out)<=gp.LIMIT, 'UPDATE_SIZE')
    return bytes(out)


def translate(source, values, additions=()):
    rows = lang.parse_lang(source)
    keys = [key for _,key,_ in rows]
    require(len(set(keys))==len(keys) and values.keys()-set(additions)<=set(keys), 'UPDATE_TEXT_KEYS')
    rows = [(at,k,values.get(k,v)) for at,k,v in rows]
    if additions:
        rows.extend((0,k,values[k]) for k in set(additions)-set(keys))
        rows.sort(key=lambda row:row[1])
    result = lang.encode_lang(rows)
    require(len(result)<=gp.LIMIT, 'UPDATE_LANGUAGE_SIZE')
    return result


def local_asset(framework,folder,item,ident):

    family,key = item['family'],item['key']
    require(family in ('templates','scenes','textures-s3') and item['edits'] is None, 'UPDATE_ASSET')
    base = item['base']
    if base is None:
        require(item['stream'] is None, 'UPDATE_NEW_STREAM')
        repo = api.repository(framework)
        original = api.resources(framework)
        idx = original/(family+'.idx')
        require(all((repo/(family+ext)).resolve(strict=True)==original/(family+ext)
                    for ext in ('.idx','.dat')), 'UPDATE_REPOSITORY')
        data,info = api.read_verified(idx)
        require((not api.platform_io or item['index']==api.platform_io.INDEX[family]) and
                info['sha256']==item['index'] and data.startswith(gp.HEADER)
                and len(data)==11+gp.ENTRY.size*int.from_bytes(data[3:11],'little')
                and all(row[0]!=ident for row in gp.ENTRY.iter_unpack(data[11:])), 'UPDATE_OCCUPIED '+key)
    else:
        require(all(isinstance(item[f],str) and HASH.fullmatch(item[f]) for f in ('base','stream')),
                'UPDATE_ASSET_PROFILE')
        profile = dict(indices={family:item['index']},members={key:[family,base,item['stream']]})
        gp.members(framework,profile,{key:[]},terrain_sources=family=='textures-s3')
    path = api.safe_path(framework,'updates/'+folder+'/'+family+'-'+key+'.bin')
    data,_ = api.read_verified(path,max_bytes=gp.slot_limit(family+'_001.dat'))
    require(data or family=='scenes', 'UPDATE_EMPTY_ASSET')
    return data


def video_resource(framework,item):
    """Aplicar las ediciones declaradas al flujo original sin reordenar audio ni imagen."""
    require(item['result']==gp.INTRO_SHA and item['key']==f'{gp.INTRO_ID:08x}', 'UPDATE_VIDEO_PROFILE')
    repo=api.safe_path(framework,'Repository')
    root=framework.parent/'Frostpunk.app/Contents/Resources'
    idx,dat=root/'videos.idx',root/'videos.dat'
    require(all(p.resolve(strict=True)==p==(repo/p.name).resolve(strict=True) for p in (idx,dat)),
            'UPDATE_VIDEO_PATH')
    data,meta=api.read_verified(idx)
    require(meta['sha256']==item['index']=='68d55eb2408d6e38dd371a97d272b24dd983c5d86771fde770dae035271f1dc9'
            and item['base']==item['stream']=='bbd75b832efaeb1ebaaf625e92ed4909d26807ae8de654c4b6044f4f3e47f82e',
            'UPDATE_VIDEO_PROFILE')
    (_,size,n,pos,flag), = [row for row in gp.ENTRY.iter_unpack(data[11:]) if row[0]==gp.INTRO_ID]
    require(size==n==gp.INTRO_BYTES and flag==0,'UPDATE_VIDEO_FORMAT')
    raw=bytearray(size)
    with dat.open('rb') as f:
        f.seek(pos)
        require(f.readinto(raw)==size and api.sha(raw)==item['base'],'UPDATE_VIDEO_BASE')
    require(isinstance(item['edits'],list) and item['edits'],'UPDATE_VIDEO_EDITS')
    end=0
    for edit in item['edits']:
        require(isinstance(edit,list) and len(edit)==3,'UPDATE_VIDEO_EDIT')
        start,count,value=edit
        require(type(start) is int and type(count) is int and count>0 and end<=start<=size-count
                and isinstance(value,str) and len(value)==2*count and re.fullmatch('[0-9a-f]+',value),
                'UPDATE_VIDEO_RANGE')
        end=start+count
        raw[start:end]=bytes.fromhex(value)
    require(api.sha(raw)==item['result'],'UPDATE_VIDEO_RESULT')
    return raw


class UpdateLayer(tuple):
    """Tupla retrocompatible (protected, texts, report) con metadatos de splices para SessionComposer."""
    def __new__(cls, protected, texts, report, records=None):
        obj = super().__new__(cls, (protected, texts, report))
        obj.records = records or {}
        return obj


def load(framework,game_version='1.6.1'):

    protected, texts, report, records = {}, {}, [], {}
    size = language_size = 0
    for spec,digest in manifests(framework,game_version):
        owner = spec['id']
        extended = spec['schema']=='FrostUpdate/2'
        for item in spec['resources']:
            require(isinstance(item,dict) and set(item)=={'family','key','index','stream','base','result','edits'},
                    'UPDATE_RESOURCE '+owner)
            family,key = item['family'],item['key']
            require(isinstance(family,str) and (family in FAMILIES or extended and family in ('textures-s3','videos')) and isinstance(key,str)
                    and re.fullmatch('[a-f0-9]{8}',key) and
                    all(isinstance(item[f],str) and HASH.fullmatch(item[f]) for f in ('index','result')),
                    'UPDATE_PROFILE '+owner)
            if api.platform_io:
                require(family in api.platform_io.INDEX and item['index']==api.platform_io.INDEX[family],
                        'UPDATE_WINDOWS_INDEX '+family)
            ident = int(key,16)
            require((family,ident) not in {('common',0x962dd588),('common',0xdd232be3)}, 'UPDATE_RESERVED '+key)
            target = protected.setdefault(family,{})
            edits = item['edits']
            if family=='videos':
                require(not api.platform_io and ident==gp.INTRO_ID and ident not in target,'UPDATE_VIDEO_CONFLICT')
                target[ident] = video_resource(framework,item)
                records[(family,ident)] = dict(owner=owner,family=family,key=key,base=item['base'],result=item['result'],edits=None)
                continue
            elif extended and edits is None:
                require(ident not in target, 'UPDATE_MEMBER_CONFLICT '+key)
                output = target[ident] = local_asset(framework,update_folder(spec),item,ident)
                records[(family,ident)] = dict(owner=owner,family=family,key=key,base=item['base'],result=item['result'],edits=None)
            else:
                require(family in FAMILIES and all(isinstance(item[f],str) and HASH.fullmatch(item[f])
                        for f in ('base','stream')), 'UPDATE_SOURCE '+key)
                profile = dict(indices={family:item['index']},members={key:[family,item['base'],item['stream']]})
                source = gp.members(framework,profile,{key:[]})[family][ident]
                if family=='localizations':
                    require(isinstance(edits,dict) and edits and all(k and len(k.encode())<=65535 and isinstance(v,str) and
                            len(v.encode('utf-16le'))<=131070 for k,v in edits.items()), 'UPDATE_TEXT '+owner)
                    values = {k.encode('utf-8'):v for k,v in edits.items()}
                    previous = texts.setdefault(ident,{})
                    require(previous.keys().isdisjoint(values), 'UPDATE_TEXT_CONFLICT '+key)
                    baseline = {k:v for _,k,v in lang.parse_lang(source) if k in values}
                    additions = values.keys()-baseline.keys() if extended else set()
                    output = translate(source,values,additions)
                    previous.update({k:(baseline.get(k),v) for k,v in values.items()})
                    target[ident] = output if len(previous)==len(values) else translate(source,{k:v for k,(_,v) in previous.items()},[k for k,(old,_) in previous.items() if old is None])
                    records[(family,ident)] = dict(owner=owner,family=family,key=key,base=item['base'],result=item['result'],edits=dict(edits),base_bytes=source)
                else:
                    require(ident not in target, 'UPDATE_MEMBER_CONFLICT '+key)
                    output = target[ident] = splice(source,edits)
                    parsed_edits = [(pos,count,bytes.fromhex(val)) for pos,count,val in edits]
                    records[(family,ident)] = dict(owner=owner,family=family,key=key,base=item['base'],result=item['result'],edits=parsed_edits,base_bytes=source)
            require(api.sha(output)==item['result'], 'UPDATE_RESULT '+owner+' '+key)


            if family=='textures-s3' and item['result']=={
                '7f3e9b03':'9c85b54a49ee592454f8e7b6e5746e9986170630f1829f2078751ebc2afe8feb',
                'e19b64d5':'62c62f3343fc4671bc7793fca69628d119546d793cfed841f63e0e4d14a61628'
            }.get(key):
                continue
            size += len(output)

            if family=='localizations':
                language_size += len(output)
            require(size<=192*1024**2+min(language_size,48*1024**2), 'UPDATE_TOTAL_SIZE')
        row=dict(id=owner,version=spec['version'],sha256=digest,resources=len(spec['resources']),
                 origin=getattr(spec,'origin','unsigned'))

        if owner=='frost162' and not api.platform_io and extended:
            from session_composer import frost162_profile
            row['profile']=frost162_profile(spec['resources'])
        report.append(row)
    return UpdateLayer(protected,texts,report,records)


def merge_catalog(current,updated):
    """Conservar las altas de Graphics de FrostEditor sobre el catálogo ampliado."""
    import struct
    require(api.sha(updated) in {
            'aa43a24d55fa82be31d878a9d6f257a29fa4c7cb5dd6d85a237550a93e7753f4',
            'f8de4cef51005a4cb830b539c6024176e449d9d90d01b4f855befb6a70eb7a12',
            '1ca4df969ec6e31307edd1a9b531de7b8fde29ff041de32fb88bbc53feeca1d5'},
            'UPDATE_CATALOG_UNKNOWN')
    def split(data):
        magic,n=struct.unpack_from('<II',data)
        require(magic==0xc0deeeef and 6292<=n<=65535,'UPDATE_CATALOG_FORMAT')
        records={}
        pos=8
        for _ in range(n):
            end=data.index(0,pos)+1
            guid=data[end:end+16]
            records[guid]=data[pos:end+20]
            pos=end+20
        require(len(records)==n and pos<len(data),'UPDATE_CATALOG_DUPLICATE')
        return records,data[pos:]
    def encode(records,tree):
        return struct.pack('<II',0xc0deeeef,len(records))+b''.join(
            records[g] for g in sorted(records,key=lambda g:g[::-1]))+tree

    mod,tree=split(current)
    records,target=split(updated)

    at=21857
    n,=struct.unpack_from('<I',tree,at)
    stop=at+4+16*n
    require(n==len(mod)-6292 and stop<=len(tree) and tree[at-9:at]==b'Graphics\0',
            'UPDATE_CATALOG_FOLDER')
    for pos in range(at+4,stop,16):
        guid=tree[pos:pos+16]
        require(guid in mod and guid not in records,'UPDATE_CATALOG_GUID')
        records[guid]=mod.pop(guid)
    original=encode(mod,tree[:at]+bytes(4)+tree[stop:])
    require(api.sha(original)=='0d72039d4571daccf8110cef5bd87f6faa7ecd5e84de12e64501bdf955a99d0d',
            'UPDATE_CATALOG_BASE')
    require(len(records)<=65535,'UPDATE_CATALOG_LIMIT')
    return encode(records,target[:21873]+tree[at:stop]+target[21877:])


def register_in_composer(composer, layer, *, seed_payload=False, claim_texts=True):
    """Mantener la firma anterior. Las claves protegidas se reservan siempre."""
    del claim_texts
    composer.register_base_updates(layer, seed_payload=seed_payload)
    return composer


def compose(layer, compiled, *, composer=None):
    """Componer Frost162 y los dominios de la sesión mediante SessionComposer (Vía A / Vía B)."""
    import session_composer
    protected,texts,report = layer
    payload,info = compiled
    building=info.get('building')
    windows_buildings=bool(api.platform_io and (building or info.get('types')))
    if windows_buildings:
        require(not info.get('buildingApplied') and not (building and info.get('types')),'TYPES_UPDATE_CONFLICT')
        require(not (building and report),'BUILDING_UPDATE_CONFLICT')
    elif building or info.get("types"):
        require(not info.get('buildingApplied') and not api.platform_io and
                session_composer.is_frost162_report(report),'BUILDING_REQUIRES_FROST162')
    if not report and not windows_buildings:
        return compiled
    bus = composer if composer is not None else getattr(info, 'composer', None)
    if bus is not None:
        require(bus.payload is payload, 'UPDATE_COMPOSER_PAYLOAD')
    if bus is None:
        bus = session_composer.SessionComposer(payload=payload)
    records = getattr(layer, 'records', {}) or {}
    register_in_composer(bus, layer)
    config_store = getattr(bus, 'config_entries', {})
    config_members_info = info.get('configs', {}).get('members', {})
    conflicts = []
    for family,entries in protected.items():
        for key,output in entries.items():
            tag = f'{family}/{key:08x}'
            current = bus.payload.get(family, {}).get(key)
            rec = records.get((family, key))
            meta_top = bus.layer_meta.get((family, key), {})


            if current is not None and family == 'localizations' and key in texts:
                rows = lang.parse_lang(current)
                known = {k:v for _,k,v in rows}
                require(len(known) == len(rows), 'COMPOSER_LANG_DUPLICATE_BASE')
                pending = {}
                for raw_key, (old, value) in texts[key].items():
                    if known.get(raw_key) == value:
                        continue
                    if known.get(raw_key) != old or meta_top.get('based_on_update'):
                        raise session_composer.ModConflictError(
                            'l10n', f'{key:08x}:{raw_key.decode("utf-8")}', 'frost162',
                            meta_top.get('owner', 'session'))
                    pending[raw_key] = value
                if pending:
                    bus.merge_lang(key, pending, 'frost162', None)
                continue

            if (current is not None and meta_top.get('based_on_update') is True
                    and meta_top['sha256'] == api.sha(current)):
                continue


            if (family, key) in config_store:
                entry_state = config_store[(family, key)]
                import frostconfig

                structural = entry_state.get('structural_input')
                if structural is not None:
                    owner = meta_top.get('owners', ['session'])[0]
                    if not rec or 'base_bytes' not in rec:
                        raise session_composer.ModConflictError('member', tag, 'frost162', owner)
                    merged = frostconfig.merge_structural_with_update(
                        family, key, rec['base_bytes'], structural, output, owner)
                    bus.put_member(family, key, merged, allow_replace=True, owner=owner,
                                   mode='STRUCTURAL_CODEC', based_on_update=True)
                elif current is not None:
                    bus.payload[family].pop(key, None)
                    bus.byte_ranges.pop((family, key), None)
                    bus.layer_meta.pop((family, key), None)
                updated_meta = frostconfig.compose_with_update(bus, family, key, rec, output)
                if updated_meta is not None and tag in config_members_info:
                    config_members_info[tag].update(updated_meta)
                continue


            if tag in config_members_info:
                raise session_composer.ModConflictError('member', tag, 'frost162', 'frostconfig')

            if current is not None and current!=output and family=='templates' and key==0xfdf27723:
                if session_composer.is_extended_catalog(current):
                    import frostmesh
                    additions, kinds = session_composer.extract_catalog_additions(current)
                    output = frostmesh.catalog(output, additions, kinds, windows=True)
                else:
                    output = merge_catalog(current,output)
                bus.put_member(family, key, output, allow_replace=True, owner='frost162', mode='CATALOG_MERGE', based_on_update=True)
                continue
            elif current is not None and current!=output:
                if 'STRUCTURAL_CODEC' in meta_top.get('modes', ()) and rec and 'base_bytes' in rec:
                    owner = meta_top.get('owner', 'session')
                    import frostconfig
                    merged = frostconfig.merge_structural_with_update(
                        family, key, rec['base_bytes'], current, output, owner)
                    bus.put_member(family, key, merged, allow_replace=True, owner=owner,
                                   mode='STRUCTURAL_CODEC', based_on_update=True)
                    continue
                conflicts.append(f'{family}/{key:08x}')
            bus.put_member(family, key, output, allow_replace=True, owner='frost162', mode='FULL_REPLACE', based_on_update=True)
    payload = bus.payload
    if windows_buildings:
        require(not conflicts,'TYPES_UPDATE_CONFLICT')
        api.platform_io.seed_buildings(payload,info.get('types',()),composer=bus)
    if building:
        import frostbuilding
        require(not conflicts,'BUILDING_UPDATE_CONFLICT')
        payload=frostbuilding.apply(payload,building)
        info['buildingApplied']=True
    if info.get('types'):
        import frostbuilding
        require(not conflicts,'TYPES_UPDATE_CONFLICT')
        payload=frostbuilding.register_types(payload,info['types'],composer=bus)
        info['buildingApplied']=True
    if report:
        info['updates'] = report
        info['updatePriority'] = conflicts
    return payload,info
