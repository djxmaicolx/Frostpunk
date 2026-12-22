"""Datos visuales de F7. La escena no determina qué efectos activa la simulación."""
import math
import re
import struct
from new_home import scenes, spatial, packed, check


def rgb(color):
    # En el perfil de Mac la luz cálida de Tents_Lights-2 es ff469fff (R en el byte bajo).
    return [(color[0] >> shift) & 255 for shift in (0, 8, 16)]


def config(db, kind):
    atlas = scenes.entities.atlas
    row = db.execute("select *,resolved as src,NULL as version from resource where pack='common' and resolved=?",
                     ('configs/frostpunk'+kind+'config.bin',)).fetchone()
    return atlas.verify(atlas.read_schema(), row, kind, '1.6.1')[1]


def network(items, local):
    net, = (a for x in items.values() for a in scenes.entities.atlas.walk(x['body'])
            if a['$type'] == 'FrostpunkRadialStreetNetComponent')
    nodes, indices, links = [], {}, []
    center = local(net['Center'])
    for i, ring in enumerate(net['Rings']):
        for j, node in enumerate(ring['Nodes']):
            position = node['NetPosition']
            x, _, z = local(node['GlobalPosition'])
            angle = math.radians(position['Angle'])
            r = node['Radius']
            check(position['Ring'] == i and math.hypot(x-center[0]-r*math.cos(angle),
                  z-center[2]-r*math.sin(angle)) < .001, 'Posición polar de calle')
            indices[i, j] = len(nodes)
            nodes.append([x, z])
    for link in net['SerializationHelper']:
        a, b = [indices[link[k+'NodeRing'], link[k+'NodeIndex']] for k in ('First','Second')]
        segment = link['Segment']
        check(segment['Type'] == segment['LastConstructedType'] == 0, 'Tipo de calle')
        r = segment.get('Radius', 0)
        if r:
            check(local(segment['Center']) == center and all(abs(math.hypot(nodes[n][0]-center[0],
                  nodes[n][1]-center[2])-r)<.001 for n in (a,b)), 'Radio del arco')
        links.append([a,b,r])
    return dict(center=center[::2], nodes=nodes, links=links, radius=net['BaseRadius'])


class Lighting:
    def __init__(self,refs,codec):
        self.refs,self.codec,self.bodies=refs,codec,{}

    def body(self,row):
        key = row['key']
        if key not in self.bodies:
            self.bodies[key] = spatial.graphics.decode_template(spatial.frost.load(row),row,self.codec)
        return self.bodies[key]

    def lighting(self,items,scene,variant=None):
        presets = {}
        suffix = {'0d8ed6c5':'-10','5c086a66':'_NoFog_DLC3'}.get(scene,'')
        if variant is not None: suffix=variant
        for x in items.values():
            if x['kind'] != 9:
                continue
            row = self.refs[x['template']]
            match = re.fullmatch('FSE_(00|04|07|12|18)'+suffix,row['label'])
            if not match:
                continue
            fse = self.body(row)
            template = self.refs[fse['Global light template']]
            light = self.body(template)
            sky = light['Sky']
            def source(name):
                p = light[name]
                return dict(orbit=[p['Orbit '+k] for k in ('progress','rotation','inclination')],
                            rgb=rgb(p['Color']),lux=p['Illuminance'])
            presets[match[1]] = dict(source=[row['id'],template['id']],sun=source('Sun'),moon=source('Moon'),
                sky=rgb(sky['Sky color']),skyLux=sky['Sky illuminance'],ground=rgb(sky['Ground color']),
                groundLux=sky['Ground illuminance'],ev=fse['Exposure value (EV100)'],
                shadow=light['Shadow strength'],fog=rgb(fse['Global fog color']),
                heightFog=[fse['Height-based fog '+k] for k in ('bottom limit','top limit','max opacity')],
                density=fse['Distance-based fog density'],fogGain=fse['Global fog color'][1],
                contrast=fse['Image contrast'],saturation=fse['Image saturation'],occlusion=fse['SSAO intensity'],
                glow=rgb(fse['Glow color']),glowGain=fse['Glow color'][1],
                fogStart=fse['Distance-based fog min distance'],fogMax=fse['Distance-based fog max opacity'])
        initial = '00' if scene=='f3b88360' else '07'
        if variant is None: check(initial in presets,'Iluminación inicial')
        return dict(initial=initial,presets=presets)

class Environment(Lighting):
    def __init__(self,db,refs,paths,codec,palette):
        super().__init__(refs,codec)
        self.paths,self.palette = paths,palette
        self.children,self.quads = {},{}
        self.street = config(db,'street')
        snow = config(db,'snowrendering')
        self.profiles = {}
        self.particles = {r['label']:r for r in refs.values() if r['kind']==6}
        self.masks = {}
        self.shared = dict(sparks=self.particle(self.particles['FireSparks_03']),masks=self.masks, step=self.street['Constructed arc max length'],
                           mud=palette.texture(palette.rows['environment/terrain/substances/env_mud_004_col.texture']))
        for key,field,side in [('street','Street heat zone melt',64), ('generator','Generator heat zone melt',128),
                               ('buildings','Buildings melt quad atlas',512)]:
            row = self.texture(snow[field+' texture path'])
            self.masks[key] = palette.mask(row,side)
        self.shared['snowNormal'] = palette.texture(palette.rows['environment/terrain/substances/snow_flat_nor_shiny.texture'],channels='normal')
        self.shared['highlight'] = rgb(self.street['Highlight color'])
        self.shared['pulse'] = self.street['Pulse animation duration']
        self.shared['noise'] = palette.texture(self.texture(snow['Snow fall noise texture path']))

    def texture(self, path):
        return self.palette.rows[path.replace('\\','/').lower().removesuffix('.dds')+'.texture']

    def particle(self,row):
        key=row['id']
        if key in self.profiles:
            return self.profiles[key]
        b = self.body(row)['Particle system definition']
        frames = [b['Texture frames X'],b['Texture frames Y']]
        times = [b['Node 1 time'],b['Node 2 time']]
        check(0 < times[0] < times[1] < 1 and min(frames)>0,'Perfil de partículas '+row['label'])
        sheet = None
        if not row['label'].startswith('EFF_SnowFall'):
            sheet = self.palette.texture(self.texture(b['Texture file name']),channels='sprite')
            check(sheet,'Textura de partículas '+row['label'])
        self.profiles[key]=dict(id=key,frames=frames,sheet=sheet,times=times,
                    sizes=[b[f'Node {i} size'] for i in range(4)],
                    opacity=[(b[f'Node {i} color'][0]>>24)/255 for i in range(4)],
                    rotation=b['Rotation speed'],wind=b['Global wind influence'],
                    life=b['Life time'], rate=b['Spawn rate'], velocity=b['Initial velocity'][:3],
                    variation=b['Initial velocity var'][:3], size=b['Emitter size'][:3],gravity=b['Global gravity'][:3])
        return self.profiles[key]

    def weather(self,scene):
        if scene=='0d8ed6c5':
            return None
        name='EFF_SnowFallBig_Clear-30' if scene=='f3b88360' else 'EFF_SnowFallBig_Clear-20'
        return self.particle(self.particles[name])

    def water(self,items,world,local):
        for g,x in items.items():
            if x['kind']==25:
                b = self.body(self.refs[x['template']])
                return dict(splash=self.particle(self.particles['EFF_Splash_02']),
                    sources=[local(world[k][3]) for k,item in items.items() if item['kind']==7 and
                             self.refs[item['template']]['label']=='SFX_Splash_02'],level=local(world[g][3])[1], wind=b['Wind direction'],time=b['Simulation time scale '],
                    amplitude=b['Amplitude for transverse wave'],flow=b['BumpMapFlowDir (move dir)'][:2],
                    tiling=b['BumpMapTiling (scale, offset)'][:2],bounds=b['Foam mask mapping (min XZ, max XZ)'],
                    drift=b['Foam flow dir (move dir - xy)'],foamScale=b['FoamTextureTiling (scale, offset)'][:2],
                    **{k:self.palette.texture(self.texture(b[field]),
                         channels={'foam':'foam','normal':'normal'}.get(k)) for k,field in
                       [('foam','Foam texture'), ('normal','Bump map texture'), ('mask','Foam mask')]})

    def quad(self,row):
        if row['key'] not in self.quads:
            raw = spatial.frost.load(row)
            name = row['label']
            cell = re.match(r'SnowQuad_(\d\d)_',name)
            if cell:
                tile = int(cell[1])
                check(len(raw)==2221 and b'meltquad_atlas_01.dds' in raw and
                      struct.unpack_from('<2f',raw,1794)==(tile%8/8,tile//8/8),'UV '+name)
                mask = ['buildings',tile]
            else:
                path = re.search(rb'Environment[/\\]Snow system[/\\][ -~]+?\.dds',raw,re.I)
                if not path:
                    return None
                tex = self.texture(path[0].decode())
                self.masks[tex['id']] = self.palette.mask(tex,64)
                mask = [tex['id'],0]
            self.quads[row['key']] = mask
        return self.quads[row['key']]

    def elements(self,row):
        if row['key'] not in self.children:
            body = self.codec.decode_template(spatial.frost.load(row),row)['body']
            elements = []
            for el in scenes.entities.atlas.walk(body):
                if el['$type']!='CompoundTemplateElement' or el['Parent bone name']:
                    continue
                child = self.paths.get(el['Template name'].replace('\\','/').lower()+'.binarytemplate')
                if child and (not el['HiddenInGame'] or 'snowquad' in child['label'].lower()):
                    elements.append((child,spatial.rows(el['Location matrix']),el['Name']))
            self.children[row['key']] = elements
        return self.children[row['key']]

    def effects(self,row,world,local,depth=0):
        out = []
        if depth>3 or row['kind'] not in (5,1281):
            return out
        for child,m,name in self.elements(row):
            label = child['label']
            if child['kind']==1 and 'snowquad' in label.lower():
                mask = self.quad(child)
                if mask:
                    a,_,b,p = [spatial.transform(v,world) for v in m]
                    out.append(['melt',local(p),*mask,a[0],a[2],b[0],b[2]])
            elif child['kind']==5 and re.search('light|lamp',label,re.I) and label!='generator_lights_setup':
                out.extend(self.effects(child,[spatial.transform(v,world) for v in m],local,depth+1))
            elif child['kind']==7 and not re.search('critical|overdrive|startup|damaged|construction|smokestart',name,re.I):
                chimney = re.search('smokehouse|whitesteam|generator_smokes|smokemain',label,re.I)
                if not chimney and not re.search('light|lantern|fireplace|firesmall',label,re.I):
                    continue
                matrix = [spatial.transform(v,world) for v in m]
                elements = self.body(child)['Element definitions']['Element definitions']
                if chimney:
                    particle = next((e for e in elements if e['Enabled'] and e.get('Particle template') in self.refs),None)
                    if particle:
                        p = local(spatial.transform(particle['Position']['Constant value'][:3]+[1.],matrix))
                        out.append(['stack' if label.startswith('GENERATOR_') else 'steam',p,
                                    self.particle(self.refs[particle['Particle template']])])
                if 'FireSmall' in label:
                    out.append(['fire',local(matrix[3])])
                for e in elements:
                    if not e['Enabled'] or e['$type'] not in ('SFXPhysicalPointLightElementDefinition','SFXPointLightElementDefinition'):
                        continue
                    def value(k):
                        return e[k]['Constant value'] if isinstance(e[k],dict) else e[k]
                    p = local(spatial.transform(value('Position')[:3]+[1.],matrix))
                    if 'Max Radius' in e:
                        radius,power,color = value('Max Radius')[0],value('Intensity')[0]/70000,value('Physical Color')
                    else:
                        radius,color = value('Range')[0],value('Color')
                        power = color[1]
                    if radius>0 and power>0:
                        out.append(['lamp',p,rgb(color),radius,power])
        return out
