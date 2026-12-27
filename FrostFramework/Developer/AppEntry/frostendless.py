"""Novena plaza experimental de Infinito. Solo la instalación local aporta los recursos."""
from pathlib import Path
import copy
import struct
import integration as api
import menu_catalog
import tree_scenarios as scenarios
import tree_tables as tables
import frostmesh
import frostmaps
from frost_ids import murmur2

require=api.require
BASE=0xfb7bd11e
ENDLESS=0x10c5b7d5
SCENARIOS=0xe4b887d4
SPANISH=0x93d6426a
SOURCE=b'CityMaps/ENDLESS_MODE/EndlessCircleLarge_245m'


def map_lists(raw):
    """Leer las listas de mapas de common/10c5b7d5 soportando 8 o más fichas apiladas."""
    for code,(numbers,_,_) in menu_catalog.MODES.items():
        prefix=(menu_catalog.ENDLESS+code+'/Maps/EndlessModeMapDefinition').encode()
        first_num=numbers.split()[0].encode()
        body0=b''.join(b'\x01@'+prefix+first_num+b'/'+field+b'\0'
                       for field in (b'Display name',b'Description',b'Info'))
        first_start=raw.index(body0)-65
        count_at=first_start-4
        require(count_at>=0,'ENDLESS_COUNT_OFFSET')
        n,=struct.unpack_from('<I',raw,count_at)
        require(8<=n<=128,'ENDLESS_MAP_COUNT')
        entries=[]
        pos=first_start
        for _ in range(n):
            start=pos
            require(pos+65<=len(raw) and raw[pos+64]==1,'ENDLESS_MAP_ENTRY')
            pos+=65
            for field in (b'Display name',b'Description',b'Info'):
                require(raw[pos:pos+2]==b'\x01@','ENDLESS_MAP_ENTRY')
                stop=raw.index(b'\0',pos+2)
                key=raw[pos+2:stop]
                require(key.startswith(prefix) and key.endswith(b'/'+field),'ENDLESS_MAP_ENTRY')
                pos=stop+1
            end=raw.index(b'\0',pos)+49
            require(end<=len(raw),'ENDLESS_MAP_ENTRY')
            entries.append((start,end))
            pos=end
        yield code,count_at,entries


def register(raw,config,route,token,labels):
    """La identidad de ciudad es el tercer GUID. Los dos primeros pertenecen a Tierrahelada."""
    model=scenarios.parse(config)
    require(scenarios.serialize(model)==config,'ENDLESS_SCENARIOS')
    cities={c['id']:c for c in model['cities']}
    worlds={w['id']:{v['id'] for v in w['variations']} for w in model['worlds']}
    added={}
    texts={}
    out=raw
    for mode,count,entries in sorted(map_lists(raw),key=lambda row:row[1],reverse=True):
        start,end=entries[6]
        last=entries[-1][1]
        world,variation,key=(raw[i:i+16].hex() for i in range(start,start+48,16))
        require(variation in worlds[world] and cities[key]['scene']==SOURCE.decode(),'ENDLESS_SOURCE')
        if key not in added:
            city=copy.deepcopy(cities[key])
            city['name']='FF_'+token+('_Builders' if mode=='Builders' else '')
            city['scene']=route
            for obj in [city,*city['variations']]:
                obj['id']=api.sha((token+obj['id']).encode())[:32]
                require(bytes.fromhex(obj['id']) not in config,'ENDLESS_CITY_COLLISION')
            model['cities'].append(city)
            added[key]=city
        city=added[key]
        prefix=(menu_catalog.ENDLESS+mode+'/Maps/EndlessModeMapDefinition').encode()
        old=prefix+menu_catalog.MODES[mode][0].split()[6].encode()
        new=prefix+token.encode()
        entry=raw[start:start+32]+bytes.fromhex(city['id'])+raw[start+48:end].replace(old,new)
        require(entry.count(new)==3 and new not in raw,'ENDLESS_KEYS')
        for field,label in zip((b'Display name',b'Description',b'Info'),labels):
            texts[new+b'/'+field]=label
        out=out[:count]+struct.pack('<I',len(entries)+1)+out[count+4:last]+entry+out[last:]
    require(len(added)==2 and len(texts)==9,'ENDLESS_MODES')
    result=scenarios.serialize(model)
    require(scenarios.serialize(scenarios.parse(result))==result,'ENDLESS_ROUNDTRIP')
    return out,result,texts,[c['id'] for c in added.values()]


def downsample(body,low,stride,factor):
    """Muestra central del bloque de alta resolución para el perfil gráfico reducido."""
    width=1024*factor*stride
    require(len(body)==144+1024*factor*width and len(low)==144+1024*1024*stride,'ENDLESS_LOW')
    out=bytearray(low[:144])
    for y in range(1024):
        at=144+(y*factor+factor//2)*width
        row=body[at:at+width]
        small=bytearray(1024*stride)
        for channel in range(stride):
            small[channel::stride]=row[stride*(factor//2)+channel::stride*factor]
        out.extend(small)
    return bytes(out)


def preload(body,paths):

    out=bytearray()
    at=0
    hits=0
    for group in range(3):
        count,=struct.unpack_from('<I',body,at)
        out.extend(body[at:at+4])
        at+=4
        entries=[]
        for _ in range(count):
            end=body.index(0,at+1)
            key=body[at+1:end]
            for old,new in paths.items():
                if key==old or key.startswith(old+b'.') or key==b'templates/'+old:
                    key=key.replace(old,new)
                    hits+=1
                    break
            entries.append(body[at:at+1]+key+body[end:end+9])
            at=end+9
        out.extend(b''.join(sorted(entries) if group!=1 else entries))
    require(hits==12+len(paths),'ENDLESS_PRELOAD')
    return bytes(out)+body[at:]


def apply(framework,payload,terrain,path,digest,name,*,composer=None,owner=None):
    from gameplay_resources import members,ENTRY
    doc,record=api.read_verified(path,max_bytes=4096)
    spec=api.parse_json(doc)
    require(digest==record['sha256'] and type(spec) is dict and
            set(spec)=={'schema','name','description','info'} and spec['schema']=='FrostEndless/1',
            'ENDLESS_RECIPE')
    labels=[spec[k] for k in ('name','description','info')]
    require(all(type(s) is str and s.isprintable() and 0<len(s.strip())<=limit and '|' not in s
                for s,limit in zip(labels,(64,256,160))),'ENDLESS_LABEL')
    require(terrain['scene']=='fb7bd11e' and 'H' in terrain['pixels'],'ENDLESS_TERRAIN')
    token=api.sha(('FrostEndless/1/'+name.lower()).encode())[:20]
    route='CityMaps/ENDLESS_MODE/FF_'+token
    template='ff_terrain_'+token
    stem='graphics/'+template
    root=bytes.fromhex(api.sha(route.encode())[:32])
    guid=bytes.fromhex(api.sha(stem.encode())[:32])
    profile=api.read_json(Path(__file__).with_name('EndlessProfile.json'))
    original=members(framework,profile,dict.fromkeys(profile['members'],[]),terrain_sources=True)
    occupied={}
    for family in ('scenes','templates','textures-s3'):
        index=api.read_verified(api.resources(framework)/(family+'.idx'))[0]
        require(api.sha(index)==profile['indices'][family],'ENDLESS_INDEX')
        occupied[family]={r[0] for r in ENTRY.iter_unpack(index[11:])}

    owner_name=owner or name
    if composer is not None:
        composer.claim('city',name.lower(),owner_name)
        for mode in menu_catalog.MODES:
            composer.claim('world:endless_slot',f'{mode}:{token}',owner_name)
        def publish(family,key,body):
            ident=composer.register_new_member(family,key,body,owner_name,stock_ids=occupied[family])
            return f'{ident:08x}'
        cur_endless=composer.get_member('common',ENDLESS,lambda *_: original['common'][ENDLESS])
        cur_scenarios=composer.get_member('common',SCENARIOS,lambda *_: original['common'][SCENARIOS])
        new_endless,new_scenarios,texts,cities=register(cur_endless,cur_scenarios,route,token,labels)
        composer.put_member('common',ENDLESS,new_endless,allow_replace=True,owner=owner_name,mode='STRUCTURAL_CODEC')
        composer.put_member('common',SCENARIOS,new_scenarios,allow_replace=True,owner=owner_name,mode='STRUCTURAL_CODEC')
        tree=api.read_json(Path(__file__).with_name('TreeProfile.json'))
        composer.merge_lang(
            SPANISH,texts,owner_name,
            lambda fam,key,p=tree: members(framework,p,{'93d6426a':[]})[fam][key],
            additions=texts.keys())
        templates=composer.payload.setdefault('templates',{})
    else:
        def publish(family,key,body):
            group=payload.setdefault(family,{})
            ident=murmur2(key.lower().encode('ascii'))
            require(ident not in occupied[family] and ident not in group,'ENDLESS_COLLISION')
            group[ident]=body
            return f'{ident:08x}'
        common=payload.setdefault('common',{})
        require(ENDLESS not in common and SCENARIOS not in common,'ENDLESS_CONFIG_CONFLICT')
        common[ENDLESS],common[SCENARIOS],texts,cities=register(
            original['common'][ENDLESS],original['common'][SCENARIOS],route,token,labels)
        lang=payload.setdefault('localizations',{})
        if SPANISH not in lang:
            tree=api.read_json(Path(__file__).with_name('TreeProfile.json'))
            lang[SPANISH]=members(framework,tree,{'93d6426a':[]})['localizations'][SPANISH]
        rows=tables.parse_lang(lang[SPANISH])
        require(tables.encode_lang(rows)==lang[SPANISH] and texts.keys().isdisjoint(k for _,k,_ in rows),
                'ENDLESS_LANGUAGE')
        rows.extend((0,k,v) for k,v in sorted(texts.items()))
        lang[SPANISH]=tables.encode_lang(rows)
        templates=payload.setdefault('templates',{})

    base_catalog=original['templates'][frostmesh.CATALOG]
    source=original['templates'][0x3657f44f]
    kind,=struct.unpack_from('<I',source,16)
    require(kind==22,'ENDLESS_TEMPLATE')
    additions=[(guid.hex(),template)]
    replacements={source[:16]:guid}
    paths={profile['stem'].encode():stem.encode()}

    for i,(piece,label) in enumerate(frostmaps.LANDSHIP):
        old=(frostmaps.LANDSHIP_PATH+label).encode()
        key=murmur2(old+b'.binarytemplate')
        if key in templates:
            data=templates.pop(key)
            require(data[:16].hex()==piece,'ENDLESS_LANDSHIP')
            part='ff_ship_'+token+'_'+str(i)
            new=('graphics/'+part).encode()
            ref=bytes.fromhex(api.sha(new)[:32])
            publish('templates',new.decode()+'.binarytemplate',ref+data[16:])
            replacements[data[:16]]=ref
            paths[old]=new
            additions.append((ref.hex(),part))
    if composer is not None:
        composer.merge_template_catalog(
            additions,{guid.hex():kind},owner_name,lambda *_: base_catalog,windows=bool(api.platform_io))
    else:
        catalog=templates.get(frostmesh.CATALOG,base_catalog)
        templates[frostmesh.CATALOG]=frostmesh.catalog(catalog,additions,{guid.hex():kind})
    tpl=publish('templates',stem+'.binarytemplate',guid+source[16:])
    tex=(composer.payload if composer is not None else payload)['textures-s3']
    copies={suffix:tex.pop(int(key,16),original['textures-s3'][int(key,16)])
            for suffix,key in profile['textures'].items()}
    for layer,stride,factor in [('hm',2,4),('materiallayer',4,2)]:
        low='.'+layer+'_low.texture'
        copies[low]=downsample(copies['.'+layer+'.texture'],copies[low],stride,factor)
    images={suffix:publish('textures-s3',stem+suffix,body) for suffix,body in copies.items()}

    scenes=(composer.payload if composer is not None else payload).setdefault('scenes',{})
    files={}
    for ext,key in profile['scene'].items():
        ident=int(key,16)
        body=scenes.pop(ident,original['scenes'][ident])
        if ext=='binaryscene':
            city=api.read_json(Path(__file__).with_name('MapProfile.json'))['cities'][terrain['scene']]
            old=bytes.fromhex(city['root'])
            require(ident==BASE and body.count(SOURCE)==body.count(source[:16])==1 and
                    body.count(old)>1 and root not in body,'ENDLESS_SCENE')
            body=body.replace(SOURCE,route.encode()).replace(old,root)
            for before,after in replacements.items():
                require(before in body and after not in body,'ENDLESS_BINDING')
                body=body.replace(before,after)
        elif ext=='reslist':
            body=preload(body,paths)
        files[ext]=publish('scenes',route+'.'+ext,body)
    terrain.update(scene=files['binaryscene'],shared=[])
    return dict(name=labels[0],route=route,root=root.hex(),cities=cities,scene=files,
                template=tpl,guid=guid.hex(),textures=images)
