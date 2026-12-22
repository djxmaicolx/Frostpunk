"""Escena inicial de Builders. Conserva los índices, UV, matrices y niveles BC originales."""
import json
import math
import re
import struct
from campaigns import check, spatial, mesh_buffers, index_groups


class Materials:
    def __init__(self, rows, out):
        self.rows = rows
        self.out = out
        self.textures = {}

    def texture(self, path):
        row = self.rows[path.lower().replace('\\', '/').replace('.dds', '.texture')]
        key = row['id']
        if key not in self.textures:
            data = spatial.frost.ARCHIVE.read(row)
            w, h, _, count = struct.unpack_from('<4I', data)
            fmt = data[8:12].decode()
            check(fmt=='DXT5' and 1 <= count <= 16, path)
            pos = 144
            for level in reversed(range(count)):
                x, y, length = struct.unpack_from('<HHI', data, 16+8*(count-1-level))
                check(x == max(1, w >> level) and y == max(1, h >> level) and
                      length == ((x+3)//4)*((y+3)//4)*16, path)
                pos += length
            check(pos == len(data), path)
            (self.out/(key+'.bc')).write_bytes(data[144:])
            self.textures[key] = dict(width=w, height=h, format=fmt, levels=count, path=path)
        return key

    def color(self, block):
        paths = [m.decode() for m in re.findall(rb'[ -~]{3,170}\.dds', block, re.I)]
        if not paths: return None
        normal = next((p for p in paths if re.search(r'nor|_n\.', p, re.I)), None)
        return dict(color=self.texture(paths[0]), normal=self.texture(normal) if normal else None)


def export_mesh(mesh, meshes, codec, mats, out, *, autumn=True):
    name, key = mesh['label'], mesh['id']
    if key not in meshes:
        raw, _, k, stride, vs, end, size, count = mesh_buffers(mesh,codec)
        groups = index_groups(raw,end+20,size,count,mats)
        if not all(mat for mat,_ in groups):
            check(not autumn or name in ('Construction_site_07','Construction_site_10','MSH_seagulls_02_001') and
                  len(groups)==1 and b'MeshSolid' in raw, name)
            groups = [(m or dict(color=None, normal=None), indices) for m,indices in groups]
        parts = []
        with (out/(key+'.mesh')).open('wb') as f:
            for i in range(len(vs)):
                start = k+28+i*stride
                # Posición float3, normal short4 y UV0 half2, sin soldar costuras.
                f.write(raw[start:start+20]+raw[start+32:start+36])
            for mat, indices in groups:
                check(max(v[0] for v in struct.iter_unpack('<H', indices)) < len(vs),name)
                parts.append(dict(offset=f.tell(), count=len(indices)//2, **mat))
                f.write(indices)
        meshes[key] = dict(name=name, vertices=len(vs), parts=parts)
        if not autumn:
            # Una caja de proyección no es una superficie sólida.
            meshes[key]['projection'] = b'SCREEN_SPACE_DECAL' in raw
            meshes[key]['translucent'] = b'MeshTranslucent' in raw and name.lower().startswith(('env_surfacesnow', 'pzz_env'))


def export_scene(db, scene, codec, catalog, city, rows, out, atlas):
    out.mkdir(exist_ok=True)
    world = spatial.hierarchy(scene, catalog)
    refs = {r['key']:r for r in spatial.graphics.inventory(db)}
    paths = {p:refs[k] for k,p in db.execute('select key,path from template') if p and k in refs}
    layers = {e['Id']:e for e in spatial.entities.atlas.walk(scene['scene']['Layer system'])
              if e['$type']=='EntityLayer' and e['Enabled in game'] and e['Visible in game']
              and e['Scene variation mask'] & 1}
    check(scene['scene']['Scene variations']==['Var1'] and len(scene['items'])==1398, 'Perfil Var1')
    children = {}

    def expand(row, matrix, parents=()):
        if row['kind'] in (1,7,8):
            yield row, matrix
        elif row['kind'] in (5,1281):
            key = row['key']
            check(key not in parents, 'Ciclo de plantilla')
            if key not in children:
                body = codec.decode_template(spatial.frost.load(row),row)['body']
                children[key] = []
                for el in spatial.entities.atlas.walk(body):
                    if el['$type']!='CompoundTemplateElement' or el['HiddenInGame']:
                        continue
                    child = paths[el['Template name'].lower().replace('\\','/')+'.binarytemplate']
                    if child['kind'] in (1,5,7,8,1281):
                        check(not el['Parent bone name'], child['label'])
                        children[key].append((child, spatial.rows(el['Location matrix'])))
            for child, local in children[key]:
                yield from expand(child, [spatial.transform(v,matrix) for v in local], parents+(key,))

    mats = Materials(rows, out)
    meshes = {}
    instances = []
    def write_mesh(mesh):
        export_mesh(mesh, meshes, codec, mats, out)

    # Excluir volúmenes del editor, máscaras de colocación y gradientes de pantalla.
    helpers = {12,38,59,66,69,92,93,94}
    sources = []
    for guid,item in scene['items'].items():
        layer = item['layer']
        if layer not in layers or layer in helpers or item['kind'] not in (1,5,7,1281):
            continue
        if not item['body']['Visibility counter']:
            continue
        if layer==83 or (layer==2 and item['name']!='Generator_Builders_000'):
            continue  # Gas por estado, secuencias de penitencia, accidente y marcadores de IA.
        if item['kind']==7:
            check(layer==15 and item['body']['StartAtGameInit'], item['name'])
        for mesh, matrix in expand(refs[item['template']],world[guid]):
            if mesh['kind'] in (7,8):
                sources.append((guid,layer,mesh,matrix))
                continue
            name, key = mesh['label'], mesh['id']
            if name in ('scene_work_resources','scene_work_generator','scene_kid_hands'):
                continue  # Marcadores de animación sin superficie.
            decal = layer==36 or name=='TreeDecal'
            write_mesh(mesh)
            group = ('detail' if decal else 'forest' if layer in (16,68) else
                     'cliffs' if layer in (8,22,30,35,46,64,82) else 'site')
            instances.append(dict(mesh=key, root=guid, layer=layer, group=group, matrix=sum(matrix,[])))
    # La red serializa un arco de vuelta completa. Aplicar la distribución de F7
    # a la altura de su nodo, sin proyectar las piezas sobre el interior del pozo.
    net = city['streets']
    (a,b,radius), = net['links']
    check(a==b==0 and radius==20 and net['center']==[0,0], 'Anillo de Builders')
    (root,parent), = [(g,i) for g,i in scene['items'].items() if i['name']=='Generator_Builders_000']
    variants = atlas['street']['straight']
    by_key = {r['id']:r for r in refs.values()}
    n = math.ceil(math.tau*radius/atlas['environment']['step'])
    x,z = net['nodes'][0]
    start = math.atan2(z,x)
    for i in range(1,n+1):
        angle = start + math.tau*i/n
        c,s = math.cos(angle),math.sin(angle)
        scale = (3.8 if i==n else math.tau*radius/n)/4 + .055
        key = variants[(i-1)%len(variants)]
        write_mesh(by_key[key])
        matrix = [-s*scale,0,c*scale,0, 0,1,0,0, -c,0,-s,0, radius*c,.16,radius*s,1]
        instances.append(dict(mesh=key,root=root,layer=parent['layer'],group='site',matrix=matrix))
    # La caja de agua y el rectángulo de la máscara de espuma son dominios distintos.
    (sea,entity), = [(g,i) for g,i in scene['items'].items() if i['kind']==25 and i['layer'] in layers]
    ref = refs[entity['template']]
    body = spatial.graphics.decode_template(spatial.frost.load(ref),ref,codec)
    box = body['Static bounding box']
    check(box[0][::2]==[-64,-64] and box[1][::2]==[64,64], 'Dominio del agua')
    water = dict(city['water'], plane=[spatial.transform([x,0,z,1],world[sea])[:3]
                 for x,z in [(-64,-64),(64,-64),(-64,64),(64,64)]])
    for key,field in [('foam','Foam texture'),('normal','Bump map texture'),('mask','Foam mask')]:
        path = body[field].lower().replace(chr(92),'/').replace('.dds','.texture')
        check(mats.texture(path)==water[key],key)
    # NewWaterTemplate. Las seis caras del cubo comparten cabecera y cadena de tamaños.
    check(ref['id']=='bd6987ef' and body['Water tile size size']==8 and
          body['Number of vertices per tile edge']==64, 'Perfil de agua')
    cube = rows[body['Envrionment map texture'].lower().replace(chr(92),'/').replace('.dds','.texture')]
    raw = spatial.frost.ARCHIVE.read(cube)
    check(struct.unpack_from('<Ii4sI',raw)==(512,-1,b'DXT5',10)
          and len(raw)==144+6*sum(max(4,512>>i)**2 for i in range(10)), 'Cubo de costa')
    (out/'coast.bc').write_bytes(raw[144:])
    def color(field):
        value,gain=body[field]
        return [((value>>i)&255)/255 for i in (0,8,16)]+[gain]
    water.update(matrix=sum(world[sea],[]),main=mats.texture(body['Main texture texture']),
                 foamPBR=mats.texture(body['Foam PBR texture']),cube=cube['id'],
                 patch=body['The side length (world space) of square patch'],
                 speed=body['Wind speed'],gravity=body['The acceleration of gravity, cm/s^2'],
                 dependency=body['Wind dependency'],choppy=body['The amplitude for longitudinal wave'],
                 displace=body['Displacement in x, y, z axis'],repeatXY=body['Water tiling in x, y axis'],
                 baseUV=body['MainTextureTiling (scale, offset)'],
                 noiseFlow=body['Foam noise flow dir (noise move dir - xy)'],noiseScale=body['Foam noise scale'],
                 surface=[color('Water body albedo color'),
                          [body[k] for k in ('Roughness','Metalness','Normal map strength','Envrionemnt map blend strength')],
                          body['Indirect reflection vectors (which are rays requiring multiple reflections to reach the sky).'],
                          [body[k] for k in ('Softness distance factor','Envrionemnt map and sky reflection strength','Refraction stregth','Absorption stregth')],
                          [body['Softness blending factor'],2,0,0],
                          color('Absorption shallow color'),color('Absorption deep color'),
                          color('Main texture color (alpha is intensity)'),[body['BumpMapIntensity'],0,0,0],
                          color('Foam color'),
                          [body[k] for k in ('Foam normal based noise scale','Foam position ot normal based noise blend','Foam noise visibility offset','Foam noise falloff (on end of foam)')],
                          [body[k] for k in ('Foam start height','Foam start height scaling','Foam collision falloff','Foam noise hardness')]])
    from builders_effects import effects
    attached, sprites = effects(sources,refs,codec,mats,write_mesh,instances)
    direct = {i['name']:g for g,i in scene['items'].items() if i['kind']==8 and i['layer'] in layers}
    lights = [dict(p=l['p'],rgb=l['rgb'],radius=l['radius'],power=l['power'],root=direct[l['name']])
              for l in city['lights']] + attached
    print('Efectos',len(instances),len(meshes),len(mats.textures),len(lights),len(sprites),flush=True)
    check(len(instances)==1146 and len(meshes)==66 and len(mats.textures)==95 and
          len(lights)==51 and len(sprites)==83 and
          sum(i['layer']==68 for i in instances)==341, 'Cobertura de Builders')
    result = dict(sha=city['sha'], instances=instances, meshes=meshes, textures=mats.textures,
                  water=water, lights=lights, sprites=sprites, lighting=city['lighting']['presets'][city['lighting']['initial']])
    (out/'scene.json').write_text(json.dumps(result,allow_nan=False,separators=(',',':')))
    print('Builders · Metal',len(instances),'instancias',len(meshes),'mallas',len(mats.textures),'texturas',flush=True)
