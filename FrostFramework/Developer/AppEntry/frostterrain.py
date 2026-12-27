"""Aplicar deltas de altura e índices sobre la etapa inicial verificada de Steam."""
from pathlib import Path
import struct
import zlib

import integration as api

require=api.require
LIMIT=48*1024*1024
MAGIC=b'FTER01'
RUN=struct.Struct('<II')


def original(stream,entries,key,digest,height):
    side,fmt,stride=(4096,111,2) if height else (2048,21,4)
    size=side*side*stride
    n,expanded,offset,flag=entries[key]
    require(flag==1 and 0<n<=LIMIT and expanded==144+size,'TERRAIN_INDEX_ENTRY')
    stream.seek(offset)
    compressed=stream.read(n)
    codec=zlib.decompressobj(31)
    raw=codec.decompress(compressed,expanded+1)
    require(len(compressed)==n and len(raw)==expanded and not codec.unused_data and
            not codec.unconsumed_tail and api.sha(raw)==digest and
            struct.unpack_from('<4I2HI',raw)==(side,side,fmt,1,side,side,size),'TERRAIN_ORIGINAL')
    return bytearray(raw)


def apply_runs(raw,patch,at,kind,slots):
    height=kind=='H'
    stride=2 if height else 4
    size=(len(raw)-144)//stride
    require(at+132<=len(patch) and api.sha(memoryview(raw)[144:]).encode()==patch[at:at+64],
            'TERRAIN_CACHE_MISMATCH')
    expected=patch[at+64:at+128]
    count,=struct.unpack_from('<I',patch,at+128)
    require(0<count<=1000000,'TERRAIN_RUN_LIMIT')
    at+=132
    end=total=0
    for _ in range(count):
        require(at+8<=len(patch),'TERRAIN_TRUNCATED')
        start,length=RUN.unpack_from(patch,at)
        at+=8
        endpos=at+(2*length if height else 1)
        require(end<=start<size and 0<length<=size-start and endpos<=len(patch),'TERRAIN_RANGE')
        if height:
            values=patch[at:endpos]

            require(all((n & 0x7fff)<=0x3c00 for n, in struct.iter_unpack('<H',values)),'TERRAIN_HEIGHT')
        else:
            require(patch[at]<slots,'TERRAIN_MATERIAL')
            values=bytes([patch[at]])*(4*length)
        end=start+length
        raw[144+stride*start:144+stride*end]=values
        total+=length
        at=endpos
    require(api.sha(memoryview(raw)[144:]).encode()==expected and
            len(raw)==144+size*stride,'TERRAIN_RESULT')
    return at,total


def apply(framework,payload,path,digest,scene=None,*,composer=None,owner=None):
    from frost_ui import TEXTURE_INDEX
    from gameplay_resources import ENTRY
    data,record=api.read_verified(path,max_bytes=LIMIT)
    require(record['sha256']==digest and data.startswith(MAGIC) and len(data)>78,'TERRAIN_FILE')
    ident=data[6:14].decode('ascii')
    profile=api.read_json(Path(__file__).with_name('TerrainProfile.json'))
    require(ident in profile and scene in (None,ident) and
            profile[ident]['scene'].encode()==data[14:78],'TERRAIN_SCENE')
    owner_name=owner or ident
    if composer is not None:
        composer.claim('terrain_scene',ident,owner_name)
    targets=profile[ident]['entries']
    repo=api.repository(framework)
    base=api.resources(framework)
    for name in ('textures-s3.idx','textures-s3.dat'):
        require((api.platform_io or (repo/name).is_symlink()) and (repo/name).resolve(strict=True)==base/name,'TERRAIN_BASE')
    index=api.read_verified(base/'textures-s3.idx')[0]
    require(api.sha(index)==TEXTURE_INDEX,'TERRAIN_INDEX')
    entries={key:row for key,*row in ENTRY.iter_unpack(index[11:])}
    result={}
    stats={}
    at=78
    with (base/'textures-s3.dat').open('rb') as stream:
        while at<len(data):
            kind=chr(data[at])
            require(kind in targets and kind not in stats,'TERRAIN_LAYER')
            key,sha=targets[kind]
            key=int(key,16)
            if composer is not None:
                composer.claim('world:terrain',f'textures-s3/{key:08x}',owner_name)
                require(key not in composer.payload.get('textures-s3',{}) and key not in result,'TERRAIN_CONFLICT')
            else:
                require(key not in payload.get('textures-s3',{}) and key not in result,'TERRAIN_CONFLICT')
            raw=original(stream,entries,key,sha,kind=='H')
            at,stats[kind]=apply_runs(raw,data,at+1,kind,16 if 'U' in targets else 9)
            require(api.sha(raw)!=sha,'TERRAIN_UNCHANGED')
            result[key]=bytes(raw)
    if composer is not None:
        for key,body in result.items():
            composer.put_member('textures-s3',key,body,allow_replace=False,owner=owner_name,mode='FULL_REPLACE')
    else:
        payload.setdefault('textures-s3',{}).update(result)
    shared=sorted(k for k,v in profile.items() if k!=ident and v['entries']==targets)
    return dict(scene=ident,shared=shared,pixels=stats,sha256=digest)
