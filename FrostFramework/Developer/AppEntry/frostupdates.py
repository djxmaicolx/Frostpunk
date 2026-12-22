"""Actualizaciones declarativas del juego. AUTO valida la capa antes de descubrir mods."""
import re
import integration as api
import gameplay_resources as gp
import tree_tables as lang

require = api.require
ID = re.compile(r'[a-z][a-z0-9_-]{0,47}')
HASH = re.compile('[a-f0-9]{64}')
FAMILIES = {'common', 'templates', 'scenes', 'localizations'}




RELEASE_FOLDERS = {('frost162', '1.0.0'): 'v1.6.2'}


def update_folder(spec):
    return RELEASE_FOLDERS.get((spec['id'],spec['version']),spec['id'])


def manifests(framework,game_version='1.6.1'):
    root = api.safe_path(framework, 'updates')
    if not root.exists():
        return []
    found = []
    for path in sorted(root.iterdir()):
        name = path.name
        if name.startswith('.') or name.lower().endswith('.disabled'):
            continue
        require((ID.fullmatch(name) or name in RELEASE_FOLDERS.values())
                and not path.is_symlink() and path.is_dir(), 'UPDATE_FOLDER '+name)
        source = api.safe_path(root, name+'/update.json')
        raw, meta = api.read_verified(source, max_bytes=1024*1024)
        spec = api.parse_json(raw)
        require(isinstance(spec,dict) and set(spec)=={'schema','id','version','gameVersion','order','resources'}
                and spec['schema'] in ('FrostUpdate/1','FrostUpdate/2') and spec['gameVersion']==game_version
                and isinstance(spec['id'],str) and ID.fullmatch(spec['id'])
                and isinstance(spec['version'],str) and re.fullmatch(r'[0-9]{1,5}(\.[0-9]{1,5}){2}',spec['version'])
                and type(spec['order']) is int and 0<=spec['order']<=65535
                and isinstance(spec['resources'],list) and 0<len(spec['resources'])<=64,
                'UPDATE_MANIFEST '+name)
        require(name==update_folder(spec),'UPDATE_FOLDER_MISMATCH '+name)
        require(all(other['id']!=spec['id'] for other,_ in found),'UPDATE_DUPLICATE_ID '+spec['id'])
        found.append((spec,meta['sha256']))
        require(len(found)<=32, 'UPDATE_LIMIT')
    return sorted(found,key=lambda row:(row[0]['order'],row[0]['id']))


def splice(source, edits):
    require(isinstance(edits,list) and 0<len(edits)<=4096, 'UPDATE_EDITS')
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
    require(family in ('templates','textures-s3') and item['edits'] is None, 'UPDATE_ASSET')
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
    require(data, 'UPDATE_EMPTY_ASSET')
    return data


def winterhome(framework,item):

    source='bbd75b832efaeb1ebaaf625e92ed4909d26807ae8de654c4b6044f4f3e47f82e'
    repo=api.safe_path(framework,'Repository')
    root=framework.parent/'Frostpunk.app/Contents/Resources'
    idx,dat=root/'videos.idx',root/'videos.dat'
    require(all(p.resolve(strict=True)==p==(repo/p.name).resolve(strict=True) for p in (idx,dat)),
            'UPDATE_VIDEO_PATH')
    data,meta=api.read_verified(idx)
    require(meta['sha256']==item['index']=='68d55eb2408d6e38dd371a97d272b24dd983c5d86771fde770dae035271f1dc9'
            and item['base']==item['stream']==source and item['result'] in (gp.INTRO_SHA,gp.INTRO_BUFFERED_SHA),'UPDATE_VIDEO_PROFILE')
    (_,size,n,pos,flag), = [row for row in gp.ENTRY.iter_unpack(data[11:]) if row[0]==gp.INTRO_ID]
    require(size==n==gp.INTRO_BYTES and flag==0,'UPDATE_VIDEO_FORMAT')
    edits=item['edits']
    require(isinstance(edits,list) and len(edits)==1 and isinstance(edits[0],list) and len(edits[0])==3
            and edits[0][:2]==[41848832,94208] and isinstance(edits[0][2],str)
            and len(edits[0][2])==188416,'UPDATE_VIDEO_RANGE')
    raw=bytearray(size)
    with dat.open('rb') as f:
        f.seek(pos)
        require(f.readinto(raw)==size and api.sha(raw)==source,'UPDATE_VIDEO_BASE')
    part=bytes.fromhex(edits[0][2])
    require(len(part)==94208,'UPDATE_VIDEO_LENGTH')
    raw[41848832:41943040]=part
    if item['result']==gp.INTRO_BUFFERED_SHA:
        require(api.sha(raw)==gp.INTRO_SHA,'UPDATE_VIDEO_REPAIR')


        moves = ((877404,892081,11185), (4792393,4808933,11185),
                 (7235601,7254076,11185), (9697439,9714553,2964432),
                 (12173041,12190097,6714582), (14769500,14786667,10131876),
                 (17382234,17399645,13643207))
        events = [(start,end,0,0) for start,end,_ in moves]
        events.extend((dest,dest,start,end) for start,end,dest in moves)
        view = memoryview(raw)
        parts = []
        last = 0
        for pos,stop,start,end in sorted(events):
            parts.extend((view[last:pos],view[start:end]))
            last = stop
        prefix = b''.join(parts)
        require(len(prefix)==last,'UPDATE_VIDEO_PAGES')
        raw[:last] = prefix
    return raw


def load(framework,game_version='1.6.1'):

    protected, texts, report = {}, {}, []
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
                output = target[ident] = winterhome(framework,item)
            elif extended and edits is None:
                require(ident not in target, 'UPDATE_MEMBER_CONFLICT '+key)
                output = target[ident] = local_asset(framework,update_folder(spec),item,ident)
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
                else:
                    require(ident not in target, 'UPDATE_MEMBER_CONFLICT '+key)
                    output = target[ident] = splice(source,edits)
            require(api.sha(output)==item['result'], 'UPDATE_RESULT '+owner+' '+key)

            if family=='videos':
                continue


            if family=='textures-s3' and item['result']=={
                '7f3e9b03':'9c85b54a49ee592454f8e7b6e5746e9986170630f1829f2078751ebc2afe8feb',
                'e19b64d5':'62c62f3343fc4671bc7793fca69628d119546d793cfed841f63e0e4d14a61628'
            }.get(key):
                continue
            size += len(output)

            if family=='localizations':
                language_size += len(output)
            require(size<=128*1024**2+min(language_size,48*1024**2), 'UPDATE_TOTAL_SIZE')
        report.append(dict(id=owner,version=spec['version'],sha256=digest,resources=len(spec['resources'])))
    return protected,texts,report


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


def compose(layer, compiled):
    """Mantener la prioridad de las correcciones al componer la única pareja VFS."""
    protected,texts,report = layer
    payload,info = compiled
    building=info.get('building')
    if api.platform_io and info.get('types'):
        require(not building and not info.get('buildingApplied') and not report,'TYPES_UPDATE_CONFLICT')
        payload=api.platform_io.register_types(payload,info['types'])
        info['buildingApplied']=True
        return payload,info
    if building or info.get("types"):
        require(not info.get('buildingApplied') and not api.platform_io and len(report)==1 and
                report[0]['id']=='frost162' and report[0]['version']=='1.0.0','BUILDING_REQUIRES_FROST162')
    if not report:
        return compiled
    conflicts = []
    for family,entries in protected.items():
        dest = payload.setdefault(family,{})
        for key,output in entries.items():
            current = dest.get(key)
            if current is not None and family=='localizations':
                values = {k:v for k,(_,v) in texts[key].items()}
                known = {k:v for _,k,v in lang.parse_lang(current)}
                additions = [k for k,(old,_) in texts[key].items() if old is None]

                output = translate(current,values,additions)
                if any(known.get(k) not in texts[key][k] for k in values):
                    conflicts.append(f'{family}/{key:08x} protected={len(values)}')
            elif current is not None and current!=output and family=='templates' and key==0xfdf27723:
                output = merge_catalog(current,output)
            elif current is not None and current!=output:
                conflicts.append(f'{family}/{key:08x}')
            dest[key] = output
    if building:
        import frostbuilding
        require(not conflicts,'BUILDING_UPDATE_CONFLICT')
        payload=frostbuilding.apply(payload,building)
        info['buildingApplied']=True
    if info.get('types'):
        import frostbuilding
        require(not conflicts,'TYPES_UPDATE_CONFLICT')
        payload=frostbuilding.register_types(payload,info['types'])
        info['buildingApplied']=True
    info['updates'] = report
    info['updatePriority'] = conflicts
    return payload,info
