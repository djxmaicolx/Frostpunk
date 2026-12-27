"""Escena declarada en mod.json. No se admiten rutas VFS arbitrarias."""
from pathlib import Path
import struct
import zlib
import integration as api
import frostendless as fe
import frostmesh
import frostmaps
from frost_ids import murmur2

require=api.require
SCENE=('binaryscene','gi','reslist','opt')
TEXTURES=('hm.texture','hm_low.texture','albedo.texarray','pbr.texarray','density.texture',
          'softness.texture','materiallayer.texture','materiallayer_low.texture',
          'materialblend.texture','materialblend_low.texture','complementarypbr.texture',
          'complementarypbr_low.texture','cover.texture')



MOTION={'iv04_elevacion':7,'iv04_parte_00_1':1,**{'iv04_parte_%02d_0'%n:1 for n in range(32)}}
PALETTE=('FF_Invernia04_ALB_00.texture','FF_Invernia04_NOR_00.texture')
INVERNIA='7a4d8b28a90fa1953127162693566602fa1b0c8d65ebfdccbfc8328430dc0d83'
MOTION_PROFILES={
    'invernia04': dict(
        prefix='invernia04/',
        root='iv04_elevacion',
        motion=MOTION,
        palette=(('FF_Invernia04_ALB_00.texture',256),('FF_Invernia04_NOR_00.texture',16)),
        total_size=10476861,
        digest=INVERNIA,
    ),
}


def local_motion(packed,profile=None):
    """Resolver las referencias de un perfil de animación verificado en memoria, sin extraer archivos."""
    import io,zipfile,hashlib
    prof=MOTION_PROFILES['invernia04'] if profile is None else profile
    require(isinstance(packed,bytes) and len(packed)<=8*1024**2,'CITY_LOCAL_CACHE')
    expected=set(prof['motion']).union(name for name,_ in prof['palette'])
    with zipfile.ZipFile(io.BytesIO(packed)) as archive:
        rows=archive.infolist()
        require(len(rows)==len(expected) and set(archive.namelist())==expected and
                sum(r.file_size for r in rows)==prof['total_size'] and
                all(r.filename==r.orig_filename and 0<r.file_size<=8*1024**2 and not r.flag_bits&1
                    and r.compress_type in (zipfile.ZIP_STORED,zipfile.ZIP_DEFLATED) for r in rows),
                'CITY_LOCAL_MEMBERS')
        data={name:archive.read(name) for name in sorted(expected)}
    signature=b''.join(name.encode('ascii')+b'\0'+hashlib.sha256(raw).digest() for name,raw in data.items())
    require(api.sha(signature)==prof['digest'],'CITY_LOCAL_PROFILE')
    return data


def motion_assets(data,put,additions,profile=None):
    prof=MOTION_PROFILES['invernia04'] if profile is None else profile
    kinds={}
    for label,kind in prof['motion'].items():
        raw=data[label]
        guid=api.sha((prof['prefix']+label).encode())[:32]
        signature=0xad0394b5 if kind==1 else 0x8d9f8175
        require(473<len(raw)<=8*1024**2 and raw[:24]==bytes.fromhex(guid)+struct.pack('<II',kind,signature)
                and data['reslist'].count(('templates/graphics/'+label).encode())==1,'CITY_MOTION_TEMPLATE')
        parent=data['binaryscene'] if kind==7 else data[prof['root']]
        require(parent.count(raw[:16])==1,'CITY_MOTION_REFERENCE')
        put('templates','graphics/'+label+'.binarytemplate',raw)
        additions.append((guid,label))
        kinds[guid]=kind
    for label,width in prof['palette']:
        raw=data[label]
        require(len(raw)>144 and raw[:12]==struct.pack('<II4s',width,width,b'DXT5'),'CITY_MOTION_TEXTURE')
        put('textures-s3','Resources/Picable/'+label,raw)
    return kinds


def register(raw,config,route,token,labels):

    model=fe.scenarios.parse(config)
    require(fe.scenarios.serialize(model)==config,'CITY_CONFIG')
    def key(s):return api.sha((route+'/'+s).encode())[:32]
    city=key('city')
    var=key('Var1')
    require(all(bytes.fromhex(g) not in config for g in (city,var)),'CITY_CONFLICT')
    model['cities'].append(dict(name='FF_'+token,id=city,scene=route,display=None,description=None,
        variations=[dict(name='Var1',id=var,weight=1.,max_artifacts=None,display=None,description=None)]))
    config=fe.scenarios.serialize(model)
    require(fe.scenarios.serialize(fe.scenarios.parse(config))==config,'CITY_SERIALIZE')
    _,count,entries=next(v for v in fe.map_lists(raw) if v[0]=='Endurance')
    start=entries[5][0]
    world=raw[start:start+32]
    require(any(w['id']==world[:16].hex() and any(v['id']==world[16:].hex() for v in w['variations'])
                for w in model['worlds']),'CITY_WORLD')
    prefix=(fe.menu_catalog.ENDLESS+'Endurance/Maps/EndlessModeMapDefinition'+token+'/').encode()
    texts={prefix+field:label for field,label in zip((b'Display name',b'Description',b'Info'),labels)}
    require(prefix not in raw and len(texts)==3,'CITY_LABELS')
    entry=world+bytes.fromhex(city)+bytes(16)+b'\1'+b''.join(b'\1@'+k+b'\0' for k in texts)
    entry+=b'\1UI\\Menu\\ff_'+token.encode()+b'.dds\0'+struct.pack('<4I',0,0,1,1)+bytes(32)
    end=entries[-1][1]
    return raw[:count]+struct.pack('<I',len(entries)+1)+raw[count+4:end]+entry+raw[end:],config,texts,city


def read(path,digest,name,*,motion=None,motion_profile=None):

    if isinstance(path,bytes):
        packed,record=path,{'sha256':api.sha(path)}
    else:
        packed,record=api.read_verified(path,max_bytes=api.ARCHIVE_BYTES)
    require(record['sha256']==digest,'CITY_CHANGED')
    codec=zlib.decompressobj()
    try:
        raw=codec.decompress(packed,api.ARCHIVE_BYTES)
    except zlib.error as error:
        raise ValueError('CITY_COMPRESSION') from error
    require(codec.eof and not codec.unused_data and not codec.unconsumed_tail,'CITY_SIZE')
    pos=raw.find(b'\n',0,4096)
    require(pos>0,'CITY_HEADER')
    meta=api.parse_json(raw[:pos])
    require(isinstance(meta,dict) and {'schema','id','labels','files'}<=meta.keys() and
            isinstance(meta['labels'],list) and isinstance(meta['files'],list),'CITY_HEADER')
    animated=meta['schema']=='FrostCity/2'
    local=meta['schema']=='FrostCity/3'
    require(local==(motion is not None) and (not local or
            (not api.platform_io and set(meta)<={'schema','id','labels','files','motionProfile'})),'CITY_LOCAL_REQUIRED')
    profile_name=meta.get('motionProfile',motion_profile or ('invernia04' if (animated or local) else None))
    if animated or local:
        require(isinstance(profile_name,str) and profile_name in MOTION_PROFILES,'CITY_MOTION_PROFILE')
        mprof=MOTION_PROFILES[profile_name]
    else:
        require(profile_name is None,'CITY_MOTION_PROFILE')
        mprof=None
    allowed=set(SCENE+TEXTURES+('binarytemplate',))
    if animated:
        allowed.update(mprof['motion'])
        allowed.update(label for label,_ in mprof['palette'])
    require(meta['schema'] in ('FrostCity/1','FrostCity/2','FrostCity/3') and meta['id']==name and len(meta['labels'])==3 and
            all(isinstance(v,str) and v.isprintable() and '|' not in v and 0<len(v)<=limit
                for v,limit in zip(meta['labels'],(64,256,160))),'CITY_HEADER')
    pos+=1
    data={}
    for entry in meta['files']:
        require(isinstance(entry,list) and len(entry)==2 and isinstance(entry[0],str),'CITY_MEMBER')
        k,n=entry
        require(k in allowed and k not in data and type(n) is int and
                0<=n<=len(raw)-pos and (n==0)==(k=='opt'),'CITY_MEMBER')
        data[k]=raw[pos:pos+n]
        pos+=n
    require(pos==len(raw) and set(data)==allowed,'CITY_INCOMPLETE')
    if local:
        require(all(data['reslist'].count(('Resources/Picable/'+key[:-8]+'.dds').encode())==1
                    for key,_ in mprof['palette']),'CITY_LOCAL_PALETTE')
        data.update(local_motion(motion,mprof))
    return data,meta['labels']


def apply(framework,payload,path,digest,name,*,motion=None,composer=None,owner=None):
    from gameplay_resources import members,ENTRY
    data,labels=read(path,digest,name,motion=motion)
    profile=api.read_json(Path(api.__file__).with_name('EndlessProfile.json'))
    tree=api.read_json(Path(api.__file__).with_name('TreeProfile.json'))
    if composer is not None:
        original={
            'common':{
                fe.ENDLESS:composer.get_base_member(
                    'common',fe.ENDLESS,
                    lambda fam,key,p=profile: members(framework,p,{'10c5b7d5':[]})[fam][key]),
                fe.SCENARIOS:composer.get_base_member(
                    'common',fe.SCENARIOS,
                    lambda fam,key,p=profile: members(framework,p,{'e4b887d4':[]})[fam][key]),
            },
            'templates':{
                frostmesh.CATALOG:composer.get_base_member(
                    'templates',frostmesh.CATALOG,
                    lambda fam,key,p=profile: members(framework,p,{'fdf27723':[]})[fam][key]),
            },
        }
        lang=composer.get_base_member(
            'localizations',fe.SPANISH,
            lambda fam,key,p=tree: members(framework,p,{'93d6426a':[]})[fam][key])
    else:
        original=members(framework,profile,{'10c5b7d5':[],'e4b887d4':[],'fdf27723':[]})
        require(set(payload)<={'templates','textures-s3','scenes'},'CITY_SESSION_CONFLICT')
        lang=members(framework,tree,{'93d6426a':[]})['localizations'][fe.SPANISH]
    occupied={}
    for family in ('templates','scenes','textures-s3'):
        index=api.read_verified(framework.parent/'Frostpunk.app/Contents/Resources'/(family+'.idx'))[0]
        require(api.sha(index)==profile['indices'][family],'CITY_INDEX')
        occupied[family]={r[0] for r in ENTRY.iter_unpack(index[11:])}
    def steel_assets(catalog):
        mp=api.read_json(Path(api.__file__).with_name('MapProfile.json'))
        assets=members(framework,mp,dict.fromkeys(('e6e18f50','5dd5174d','746fcfb5'),[]))['templates']
        assets[frostmesh.CATALOG]=catalog
        return frostmaps.steel_templates(lambda key:assets[int(key,16)])
    info=compose(payload,data,labels,name,original,occupied,lang,steel_assets,
                 composer=composer,owner=owner or name)
    if motion is not None:info['schema']='FrostCity/3'
    return info


def compose(payload,data,labels,name,original,occupied,lang,steel_assets,*,windows=False,composer=None,owner=None):
    """Los adaptadores proporcionan los originales verificados de su propia instalación."""
    token=api.sha(('FrostCity/1/'+name).encode())[:20]
    route='CityMaps/ENDLESS_MODE/FF_'+token
    template='ff_terrain_'+token
    stem='graphics/'+template
    guid=api.sha((route+'/terrain').encode())[:32]
    root=api.sha((route+'/root').encode())[:32]
    require(data['binarytemplate'][:20]==bytes.fromhex(guid)+struct.pack('<I',22) and
            route.encode() in data['binaryscene'] and bytes.fromhex(root) in data['binaryscene']
            and data['binaryscene'].count(bytes.fromhex(guid))==1,'CITY_ID')
    owner_name=owner or name
    if composer is not None:
        composer.claim('city',name.lower(),owner_name)
        def put(family,key,body):
            ident=composer.register_new_member(family,key,body,owner_name,stock_ids=occupied[family])
            return f'{ident:08x}'
        cur_endless=composer.get_member('common',fe.ENDLESS,lambda *_: original['common'][fe.ENDLESS])
        cur_scenarios=composer.get_member('common',fe.SCENARIOS,lambda *_: original['common'][fe.SCENARIOS])
        a,b,texts,city=register(cur_endless,cur_scenarios,route,token,labels)
        composer.put_member('common',fe.ENDLESS,a,allow_replace=True,owner=owner_name,mode='STRUCTURAL_CODEC')
        composer.put_member('common',fe.SCENARIOS,b,allow_replace=True,owner=owner_name,mode='STRUCTURAL_CODEC')
        composer.merge_lang(fe.SPANISH,texts,owner_name,lambda *_: lang,additions=texts.keys())
    else:
        def put(family,key,body):
            ident=murmur2(key.lower().encode('ascii'))
            target=payload.setdefault(family,{})
            require(ident not in occupied[family] and ident not in target,'CITY_COLLISION')
            target[ident]=body
            return f'{ident:08x}'
        a,b,texts,city=register(original['common'][fe.ENDLESS],original['common'][fe.SCENARIOS],route,token,labels)
        payload['common']={fe.ENDLESS:a,fe.SCENARIOS:b}
        rows=fe.tables.parse_lang(lang)
        require(fe.tables.encode_lang(rows)==lang and texts.keys().isdisjoint(k for _,k,_ in rows),'CITY_LANG')
        payload['localizations']={fe.SPANISH:fe.tables.encode_lang(rows+[(0,k,v) for k,v in sorted(texts.items())])}

    base_catalog=original['templates'][frostmesh.CATALOG]
    additions=[(guid,template)]
    kinds={guid:22}
    mprof=next((p for p in MOTION_PROFILES.values() if p['root'] in data),None)
    animated=mprof is not None
    if animated:
        require(not any(bytes.fromhex(g) in data['binaryscene'] for g,_ in frostmaps.LANDSHIP),'CITY_SHIP_DUPLICATE')
        kinds.update(motion_assets(data,put,additions,mprof))
    elif any(bytes.fromhex(g) in data['binaryscene'] for g,_ in frostmaps.LANDSHIP):
        steel=steel_assets(base_catalog)
        for i,(piece,label) in enumerate(frostmaps.LANDSHIP):
            old=frostmaps.LANDSHIP_PATH+label
            body=steel[murmur2((old+'.binarytemplate').encode())]
            new='ff_ship_'+token+'_'+str(i)
            ref=api.sha(('graphics/'+new).encode())[:32]
            require(data['binaryscene'].count(bytes.fromhex(piece))==1 and
                    data['reslist'].count(old.encode())==1,'CITY_SHIP')
            data['binaryscene']=data['binaryscene'].replace(bytes.fromhex(piece),bytes.fromhex(ref))
            data['reslist']=data['reslist'].replace(old.encode(),('graphics/'+new).encode())
            put('templates','graphics/'+new+'.binarytemplate',bytes.fromhex(ref)+body[16:])
            additions.append((ref,new))
    tpl=put('templates',stem+'.binarytemplate',data['binarytemplate'])
    if composer is not None:
        composer.merge_template_catalog(additions,kinds,owner_name,lambda *_: base_catalog,windows=windows)
    else:
        payload['templates'][frostmesh.CATALOG]=frostmesh.catalog(payload['templates'].get(frostmesh.CATALOG,base_catalog),additions,kinds,windows=windows)
    files={ext:put('scenes',route+'.'+ext,data[ext]) for ext in SCENE}
    images={k:put('textures-s3','ui/menu/ff_'+token+'.texture' if k=='cover.texture' else stem+'.'+k,data[k])
            for k in TEXTURES}
    return dict(name=labels[0],route=route,root=root,cities=[city],scene=files,template=tpl,guid=guid,
                textures=images,mode='Endurance',schema='FrostCity/2' if animated else 'FrostCity/1')
