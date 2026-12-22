"""Escenas de historia sin campaña. Cada lienzo tiene ruta, raíz y texturas propias."""
import hashlib
from pathlib import Path
import struct
import zlib

import canvas
import frostmaps
import frostmesh
import gameplay_resources as gp
from frost_ids import murmur2
from integration import read_json, read_verified, resources, require, sha
from project import variants

TITLES = {
    '0d8ed6c5': 'El último otoño', '13c36b98': 'Nuevo hogar',
    '06a7bdeb': 'Las arcas', '814a3248': 'Refugiados',
    'f3b88360': 'La caída de Invernia', '5c086a66': 'Al límite',
}
SCENES = tuple(TITLES)


def descriptor(profile, key, scene, ground):
    net = profile['grids'][key]['nets']['normal']
    return dict(scene, scene=key, title=TITLES[key], stem=ground['stem'], terrain=ground['guid'],
                variant=variants(key, profile)[0] or '', center=net['center'],
                fixed=net['id'] not in profile['cities'][key]['anchors'])


def _members(fw, profile):
    from frost_ui import TEXTURE_INDEX
    base = resources(fw)
    result = {}
    for family in ('templates','textures-s3','scenes'):
        index = read_verified(base/(family+'.idx'))[0]
        expected = TEXTURE_INDEX if family == 'textures-s3' else profile['indices'][family]
        require(sha(index)==expected, 'EDITOR_STORY_INDEX')
        result[family] = {i: row for i,*row in gp.ENTRY.iter_unpack(index[11:])}
    return result


def _read(fw, indices, family, source, *, packed=False):
    key, digest = source
    size, expanded, offset, flag = indices[family][int(key,16)]
    require(flag == 1 and 0 < size <= 68*1024**2 and expanded <= 68*1024**2, 'EDITOR_STORY_SIZE')
    with (resources(fw)/(family+'.dat')).open('rb') as f:
        f.seek(offset)
        stored = f.read(size)
    require(sha(stored) == digest, 'EDITOR_STORY_HASH')
    if packed:
        return stored, expanded
    body = zlib.decompressobj(31).decompress(stored, expanded+1)
    require(len(body)==expanded,'EDITOR_STORY_DATA')
    return body


def _scene(profile, key, files, catalog, spec, old, guid, route):
    city = profile['cities'][key]
    clean, info = canvas.blank(files['.binaryscene'],profile,source=key)
    # Valores Visible in game de las capas de ayuda, verificados por F4.
    data = bytearray(clean)
    for i in spec['hide']:
        require(i < city['count'] and data[i] == 1, 'EDITOR_STORY_BOUND')
        data[i] = 0
    entity = frostmaps.Scene(bytes(data),city)
    terrain, = [e for e in entity.items.values() if e.name==b'SNOW_TERRAIN']
    require(terrain.template==old and terrain.kind==22 and data.count(bytes.fromhex(old))==1,
            'EDITOR_STORY_TERRAIN')
    terrain.template = guid
    # Precargar los cinco estados de luz de la ciudad y los donantes gráficos.
    import live_objects
    entity.templates.update(live_objects.preload(profile,catalog))
    dependencies = dict(profile['dependencies'])
    # Las arcas e Invernia arrancan con el conjunto NoFog. Precargar
    # también el nivel de ciudad de 117 m. DLC3 solo define el cercano.
    for hour in ('04','07','12','18','00'):
        if key=='5c086a66':
            stems=['dlc3/fse_'+hour+'_nofog_dlc3']
        else:
            clear=key in ('06a7bdeb','f3b88360')
            folder='nofog/' if clear else 'default/'
            fse='fse_'+hour+('_nofog' if clear else '')
            stems=[folder+'camera_level0/'+fse+'_cam0',folder+fse]
        for level,stem in enumerate(stems):
            token='clock'+hour+'_'+str(level)
            dependencies[token]=['templates/graphics/full screen effects/'+stem,9,0,[]]
            entity.templates.add(token)
    updates = {}
    frostmaps.preload(entity, dict(profile, dependencies=dependencies),lambda _: files['.reslist'],updates,{})
    deps = updates.get('scenes',{}).get(int(city['reslist'][0],16),files['.reslist'])
    old_path = spec['stem'].encode()
    require(deps.count(b'templates/'+old_path+b'\0')==1,'EDITOR_STORY_RESOURCES')
    files['.reslist'] = deps.replace(old_path+b'.',spec['private'].encode()+b'.').replace(
        b'templates/'+old_path+b'\0',b'templates/'+spec['private'].encode()+b'\0')
    source = entity.header[21:].split(b'\0',1)[0]
    root = sha(route.encode())[:32]
    require(len(source)==len(route) and clean.count(source)==1 and
            murmur2(source.lower()+b'.binaryscene')==int(key,16),'EDITOR_STORY_ROUTE')
    body = entity.encode().replace(source,route.encode()).replace(bytes.fromhex(city['root']),bytes.fromhex(root))
    result = frostmaps.Scene(body,dict(city,root=root))
    require(all(e.parent==root or e.parent in result.items for e in result.items.values())
            and body.count(bytes.fromhex(guid))==1, 'EDITOR_STORY_REBIND')
    files['.binaryscene'] = body
    return dict(route=route,root=root,sha256=sha(body),filter=info)


def append(fw, scratch, payload, report):
    """Los cinco bancos caben en un segmento auxiliar de texturas de la sesión.
    Solo se monta al entrar en la primera ciudad de nieve. No reinstala nada.
    """
    import model_instances
    profile = read_json(fw/'Developer/AppEntry/MapProfile.json')
    model_instances.bind(profile,report['models'])
    for row in report['buildings']:
        if 'parts' in row:
            profile['roles']['visuals'][row['asset']] = row['parts']
    specs = read_json(Path(__file__).with_name('StoryProfile.json'))
    require(set(specs)==set(SCENES[1:]),'EDITOR_STORY_PROFILE')
    indices = _members(fw,profile)
    directory = scratch/'Story'
    directory.mkdir(mode=0o700)
    textures = directory/'textures-s3.dat'
    records, entries, kinds = {}, [], {}
    scenes = [descriptor(profile,SCENES[0],report['new'],report['primary'])]
    digest = hashlib.sha256()
    with textures.open('xb') as out:
        for key in SCENES[1:]:
            spec = specs[key]
            assets = spec['assets']
            template = _read(fw,indices,'templates',assets['.binarytemplate'])
            require(len(template)==338,'EDITOR_STORY_TEMPLATE')
            files = {ext:_read(fw,indices,'scenes',assets[ext]) for ext in
                     ('.binaryscene','.gi','.opt','.reslist')}
            source = files['.binaryscene'][21:].split(b'\0',1)[0]
            suffix = sha(key.encode()+template)
            route = ('CityMaps/ME_'+key+'_'+suffix)[:len(source)]
            label = 'ff_terrain_'+suffix[:20]
            stem = spec['private'] = 'graphics/'+label
            guid = sha(stem.encode())[:32]
            body = _scene(profile,key,files,report['catalog'],spec,template[:16].hex(),guid,route)
            for ext, raw in list(files.items())+[('.binarytemplate',bytes.fromhex(guid)+template[16:])]:
                family = 'scenes' if ext in files else 'templates'
                ident = murmur2(((route.lower() if ext in files else stem)+ext).encode())
                require(ident not in indices[family] and ident not in payload[family], 'EDITOR_STORY_COLLISION')
                payload[family][ident] = raw
            entries.append((guid,label))
            kinds[guid] = 22
            for ext, original in assets.items():
                if ext in files or ext=='.binarytemplate':
                    continue
                require(murmur2((spec['stem']+ext).encode())==int(original[0],16),'EDITOR_STORY_PATH')
                ident = murmur2((stem+ext).encode())
                require(ident not in indices['textures-s3'] and ident not in records
                        and ident not in payload['textures-s3'],'EDITOR_STORY_COLLISION')
                packed,size = _read(fw,indices,'textures-s3',original,packed=True)
                records[ident] = gp.ENTRY.pack(ident,len(packed),size,out.tell(),1)
                out.write(packed)
                digest.update(packed)
            scenes.append(descriptor(profile,key,body,dict(stem=stem,guid=guid)))
    textures.chmod(0o600)
    idx = gp.HEADER+struct.pack('<Q',len(records))+b''.join(records[k] for k in sorted(records))
    with textures.with_suffix('.idx').open('xb') as out:
        out.write(idx)
    require(len(records)==59 and textures.stat().st_size==264276862,'EDITOR_STORY_PACK')
    tables = payload['templates']
    tables[frostmesh.CATALOG] = frostmesh.catalog(tables[frostmesh.CATALOG],entries,kinds)
    report.update(story=scenes, bank=dict(path=str(textures),dat=digest.hexdigest(),idx=sha(idx)))
