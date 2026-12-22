"""Escenas y variantes locales. Los emplazamientos no predicen el sorteo de una partida."""
import re
import struct
import subprocess
import scenes
import spatial


def relief(db, folder, item, matrix, refs, codec):
    # Proyección de la altura en el dominio X/Z de la plantilla central.
    ref = refs[item['template']]
    body = spatial.graphics.decode_template(spatial.frost.load(ref), ref, codec)
    lo, hi = spatial.box_transform(body['Static bounding box'], matrix)
    path, = db.execute('select path from template where key=?', (ref['key'],)).fetchone()
    tex, = db.execute("select * from resource where pack='textures-s3' and resolved=?",
                      (path.removesuffix('.binarytemplate')+'.hm.texture',))
    dest = folder/(tex['id']+'.jpg')
    if not dest.exists():
        raw = spatial.frost.ARCHIVE.read(tex)
        w,h = spatial.height(raw,0,0)['size']
        side = 768
        data = bytearray()
        for j in range(side):
            start = 144+2*w*(j*h//side)
            for i in range(side):
                p = start+2*(i*w//side)
                val = struct.unpack_from('<e',raw,p)[0]
                dx = struct.unpack_from('<e',raw,p+2*(w//side))[0]-val
                dz = struct.unpack_from('<e',raw,p+2*w*(h//side))[0]-val
                data.append(max(0,min(255,round(75+val*115+(dx+dz)*1700))))
        subprocess.run(['ffmpeg','-loglevel','error','-y','-f','rawvideo','-s',f'{side}x{side}',
                        '-pix_fmt','gray','-i','-','-frames:v','1','-q:v','3',dest],input=data,check=True)
    return dict(file=dest.name,x=lo[0],z=lo[2],width=hi[0]-lo[0],depth=hi[2]-lo[2])


def export(db, folder, sc, idx, lang, names):
    groups = scenes.inventory(db)
    catalog = scenes.templates(db)
    refs = {r['key']:r for r in spatial.graphics.inventory(db) if r['kind']==22}
    codec = scenes.entities.Codec(scenes.profile.schema())
    pairs = {}
    for r in sc['scenarios']:
        if r['enabled']:
            pairs[idx['cities'][r['cities'][0]]['scene']] = (r['worlds'][0], names[r['name']])
    raw = scenes.frost.load(db.execute("select * from resource where pack='common' and id='10c5b7d5'").fetchone())
    for q in re.finditer(rb'@Generated/EndlessModeConfig/Endless modes/([^/]+)/Maps/[^/]+/Display name',raw):
        city = idx['cities'][raw[q.start()-34:q.start()-18].hex()]['scene']
        key = raw[q.start()-66:q.start()-50].hex()
        if city in pairs and pairs[city][0]!=key:
            raise ValueError('Mundo distinto en Infinito')
        pairs.setdefault(city,(key,'Infinito · '+lang[q[0][1:]][0]))
    result = []
    def scene(path):
        row = groups[path.lower()]['binaryscene']
        model = scenes.read_scene(row,codec,catalog)
        return row,model,spatial.hierarchy(model,catalog)
    for city,(key,name) in pairs.items():
        setup = idx['worlds'][key]
        base,model,positions = scene(setup['scene'])
        def point(x):
            a,b,c = positions[x['guid']][3][:3]
            return dict(id=x['guid'],x=round(a,2),z=round(c,2),y=round(b,2),source=x['name'])
        center, = [point(x) for x in model['items'].values() if x['kind']==5 and x['name'].startswith('City')]
        terrains = [x for x in model['items'].values() if x['kind']==22 and
                    max(abs(positions[x['guid']][3][i]) for i in (0,2))<10000]
        terrain = next((x for x in terrains if 'green' in x['name']), terrains[0])
        grid = relief(db,folder,terrain,positions[terrain['guid']],refs,codec)
        dynamic = {y['scene'] for v in setup['variations'] for y in v['dynamic']}
        layout = base
        if dynamic:
            path, = dynamic
            layout,model,positions = scene(path)
        variations = model['scene']['Scene variations']
        valid = variations if dynamic else [v['name'] for v in setup['variations']]
        masks = {o['Id']:o['Scene variation mask'] for o,*_ in scenes.corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
        points = []
        for x in model['items'].values():
            for component in x['body'].get('Additional components',[]):
                if component['$type']!='FrostpunkWorldMapRandomizationComponentTemplate': continue
                points.append(dict(**point(x),mask=masks[x['layer']],reveals=component['Reveals'],
                    start=component['Initially revealed'],road=component['Show connection to city'],
                    resources=component['Randomized resources multiplier'],bonus=component['Randomized bonus resources multiplier'],
                    people=component['Randomized survivors multiplier']))
        variants = [dict(name=v,bit=1<<variations.index(v)) for v in valid]
        if not all(any(p['mask']&v['bit'] for p in points) for v in variants): raise ValueError(name)
        result.append(dict(name=name,id=base['id'],sha=base['sha'],layout=layout['id'],layoutSha=layout['sha'],
             city=groups[city.lower()]['binaryscene']['id'],center=center,grid=grid,variants=variants,points=points))
    if len(result)!=14: raise ValueError('Relación de mapas incompleta')
    print('Frostland',len(result),'escenas',sum(len(r['points']) for r in result),'puntos')
    return result
