"""Datos locales para la vista Metal. Etapa base de los 14 mapas de ciudad 1.6.1."""
from contextlib import closing
from pathlib import Path
import json
import sqlite3
import struct
import xml.etree.ElementTree as ET
from campaigns import scenes, spatial, check


def export(atlas, out):
    maps = json.loads((out.parent/'Maps.json').read_text())
    grids = json.loads((out.parent/'Construction.json').read_text())['grids']
    campaigns = {m['id']:m for m in atlas['maps']}
    check(len(maps)==14 and len(campaigns)==6, 'Mapas de Metal')
    out.mkdir(exist_ok=True)
    with closing(spatial.frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        codec=scenes.entities.Codec(scenes.profile.schema())
        catalog=scenes.templates(db)
        scenes_by_id={v['binaryscene']['id']:v['binaryscene'] for v in scenes.inventory(db).values()}
        refs={r['key']:r for r in spatial.graphics.inventory(db)}
        rows={r['id']:r for r in db.execute("select * from resource where pack='textures-s3'")}
        shared=out/'Shared'
        shared.mkdir(exist_ok=True)
        from winter_scene import WinterScene
        winter=WinterScene(db,codec,refs,rows,shared,atlas)
        from campaigns import Palette
        from campaign_environment import Environment
        env=Environment(db,refs,winter.paths,codec,Palette(db))
        for m in maps:
            row=scenes_by_id[m['id']]
            check(row['sha']==m['sha'], 'Escena de '+m['id'])
            scene=scenes.read_scene(row,codec,catalog)
            autumn=m['id']=='0d8ed6c5'
            city=campaigns.get(m['id'])
            nets=grids[m['id']]['nets']
            folder=out if autumn else out/m['id']
            folder.mkdir(exist_ok=True)
            print('Metal',m['id'],m['titles'],flush=True)
            lighting=winter.lighting(scene,city)
            terrain(db,scene,codec,catalog,city,rows,folder,refs,nets,lighting,m)
            if autumn:
                from builders_scene import export_scene
                export_scene(db,scene,codec,catalog,city,spatial.frost.Textures(rows.values()),folder/'Scene',atlas)
            else:
                world=spatial.hierarchy(scene,catalog)
                winter.export(scene,world,m,nets,lighting,folder/'Scene')
                snow(env,scene,world,m,folder)
        (shared/'masks.json').write_text(json.dumps(env.masks,separators=(',',':')))


def snow(env,scene,world,city,folder):
    # Transformaciones de las máscaras de deshielo en coordenadas mundiales.
    stamps=[]
    for p in city['points']:
        item=scene['items'][p['id']]
        ref=env.refs[item['template']]
        if not ref['label'].startswith('RES_Pickable_'):continue
        for effect in env.effects(ref,world[p['id']],lambda v:v[:3]):
            if effect[0]=='melt':
                _,(x,_,z),key,tile,*axes=effect
                stamps.append(dict(id=p['id'],key=key,tile=tile,matrix=[*axes,x,z]))
    profile=dict(stamps=stamps,weather=env.weather(city['id']))
    (folder/'snow.json').write_text(json.dumps(profile,allow_nan=False,separators=(',',':')))


def terrain(db,scene,codec,catalog,city,rows,out,refs,nets,lighting,m):

    (guid,entity), = [(g,i) for g,i in scene['items'].items() if i['name']=='SNOW_TERRAIN']
    matrix=spatial.hierarchy(scene,catalog)[guid]
    ref=refs[entity['template']]
    body=spatial.graphics.decode_template(spatial.frost.load(ref),ref,codec)
    path,=db.execute('select path from template where key=?',(ref['key'],)).fetchone()
    stem=path.removesuffix('.binarytemplate')+'.'
    check(body['Static bounding box'][0][0]==-32 and body['Static bounding box'][1][2]==32 and
          abs(matrix[0][0]-matrix[2][2])<.0001 and matrix[0][0]>0 and matrix[1][1]>0 and
          all(abs(matrix[i][j])<.0001 for i in range(3) for j in range(3) if i!=j),'Dominio de terreno')
    def key(name):
        return f'{spatial.graphics.frostarchive.murmur2(name.encode()):08x}'
    def read(name):
        r=rows[key(name)]
        b=spatial.frost.ARCHIVE.read(r,limit=128*1024*1024)
        return b

    def bc(name,side):
        b=read(name)
        w,h,fmt,n=struct.unpack_from('<4I',b)
        check(w==h==side and b[8:12]==b'DXT5' and 1<=n<=16 and
              struct.unpack_from('<HHI',b,16+8*(n-1))==(side,side,side**2) and
              sum(struct.unpack_from('<I',b,20+8*i)[0] for i in range(n))+144==len(b),name)
        return b[-side**2:]

    height=read(stem+'hm.texture')
    check(spatial.height(height,0,0)['size']==[4096,4096] and (not city or spatial.frost.ARCHIVE.texture_hashes[key(stem+'hm.texture')]==city['land']['source']),'Alturas')
    (out/'height.bin').write_bytes(height[144:])
    layers=read(stem+'materiallayer.texture')
    check(struct.unpack_from('<4I',layers)==(2048,2048,21,1) and len(layers)==144+2048**2*4 and max(layers[144:])<16,'Índices de material')
    (out/'layers.bin').write_bytes(layers[144:])
    (out/'blend.bin').write_bytes(bc(stem+'materialblend.texture',2048))
    upperLayers=body['Enable vegetation layer splatting based shading']
    if upperLayers:
        upper=read(stem+'materiallayerup.texture')
        check(upper[:144]==layers[:144] and len(upper)==len(layers) and max(upper[144:])<16,'Índices superiores')
        (out/'upper.bin').write_bytes(upper[144:])
        (out/'weights.bin').write_bytes(bc(stem+'materialblendup.texture',2048))
    detail=read(stem+'complementarypbr.texture')
    w,h,fmt,n=struct.unpack_from('<4I',detail)
    check(w==h and w in (2048,4096) and (fmt==21 or detail[8:12]==b'DXT5') and 1<=n<=13,'Detalle')
    length=w*h*(4 if fmt==21 else 1)
    check(struct.unpack_from('<HHI',detail,16+8*(n-1))==(w,h,length) and
          len(detail)==144+sum(struct.unpack_from('<I',detail,20+8*i)[0] for i in range(n)),'Niveles de detalle')
    (out/'detail.bin').write_bytes(detail[-length:])
    if key(stem+'softness.texture') in rows:
        softness=read(stem+'softness.texture')
        check(struct.unpack_from('<4I',softness)==(64,64,21,1) and len(softness)==144+64**2*4,'Suavidad')
        (out/'softness.bin').write_bytes(softness[144:])
    tiling=[]
    for channel in ('albedo','pbr'):
        xml=ET.fromstring(read(stem+channel+'.texarray'))
        slots=[{v.get('Name'):v.get('Value') for v in entry.iter('Prop')} for entry in xml.iter('Entry')]
        check(len(slots)==(16 if upperLayers else 9),channel)
        # Mantener 16 ranuras para las sustituciones del usuario. Las libres parten de la base.
        slots += [slots[0]]*(16-len(slots))
        for axis in 'XY':
            tiling.extend(float(s['Texture tiling '+axis]) for s in slots)
        with (out/(channel+'.bin')).open('wb') as file:
            for s in slots:
                file.write(bc(s['Texture file name'].lower().replace('.dds','.texture'),512))
    light=lighting['presets'][lighting['initial']]
    x,z=nets['normal']['center']
    camera=[180,7.9,.8,491,914,x,z,507.5]
    if city:
        camera=city['views'][0]['cam'].copy()
        camera[5]+=city['origin'][0]
        camera[6]+=city['origin'][2]
    profile=dict(advanced=[body[k] for k in ('Ground layer blend end height','Vegetation layer blend end height',
                 'Snow layer start blend height','Height-based detail map blend start height','Height-based detail map blend end height',
                 'Detail map tiling x','Detail map tiling z','Detail normal map intensity')],model=sum(matrix,[]),tiling=tiling,camera=camera,
                 id=m['id'],sha=m['sha'],detailSize=w,detailBGRA=fmt==21,upper=upperLayers,initial=lighting['initial'],
                 sun=light['sun']['rgb'],lux=light['sun']['lux'],sky=light['sky'],skyLux=light['skyLux'],
                 displacement=body['Height displacement'],texel=body['Texel size for normal calculation'],
                 normal=body['Strength of normals calculated from heightmap'])
    (out/'terrain.json').write_text(json.dumps(profile,allow_nan=False))
