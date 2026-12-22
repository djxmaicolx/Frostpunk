"""Escenas de invierno. Coordenadas de archivo, capas por variante y biblioteca común de mallas."""
import json
import math
import re
from builders_scene import Materials, export_mesh
from campaigns import check, rgb, spatial
from campaign_environment import Lighting


class WinterMaterials(Materials):
    def texture(self, path):
        name=path.lower().replace('\\','/').replace('.dds','.texture')
        if name not in self.rows:
            key=f'{spatial.graphics.frostarchive.murmur2(name.encode()):08x}'
            if name in ('resources/res_coalpile_000_alb_00.texture','resources/res_coalpile_000_nor_00.texture') and key not in self.by_id:
                # El par de RES_ClaoPile_001 está ausente. Compartir la roca de RES_Coal_001.
                return self.texture('environment/rocks/rock_col.texture') if '_alb_' in name else None
            self.rows[name]=self.by_id[key]
        return super().texture(name)

    def color(self, block):
        paths=[m.decode() for m in re.findall(rb'[ -~]{3,170}\.dds',block,re.I)]
        if not paths: return None
        albedo=next((p for p in paths if re.search(r'_(alb|col|dif|diff|color|c)(_|\.| )|[0-9]col\.',p,re.I)),paths[0])
        normal=next((p for p in paths if re.search(r'nor|_n\.',p,re.I)),None)
        return dict(color=self.texture(albedo),normal=self.texture(normal) if normal else None)


class WinterScene:
    def __init__(self,db,codec,refs,rows,out,atlas):
        self.codec,self.refs,self.out,self.atlas=codec,refs,out,atlas
        self.paths={p:refs[k] for k,p in db.execute('select key,path from template') if p and k in refs}
        self.by_id={r['id']:r for r in refs.values()}
        self.meshes,self.children={},{}
        self.materials=WinterMaterials({r['resolved']:r for r in rows.values()},out)
        self.materials.by_id=rows

    def lighting(self,scene,city):
        if city and len(city['lighting']['presets'])==5: return city['lighting']
        env=Lighting(self.refs,self.codec)
        presets={}
        for suffix in ('_End_NoFog','_NoFog',''):
            presets.update(env.lighting(scene['items'],'',suffix)['presets'])
        if city: presets.update(city['lighting']['presets'])
        for hour in ('00','04','07','12','18'):
            if hour not in presets:
                item,= [dict(kind=9,template=k) for k,r in self.refs.items() if r['kind']==9 and r['label']=='FSE_'+hour]
                presets.update(env.lighting({hour:item},'','')['presets'])
        return dict(initial='07',presets=presets)

    def expand(self,row,matrix,parents=()):
        if row['kind'] in (1,7,8):
            yield row,matrix
        elif row['kind'] in (5,1281):
            key=row['key']
            check(key not in parents,'Ciclo de plantilla')
            if key not in self.children:
                body=self.codec.decode_template(spatial.frost.load(row),row)['body']
                self.children[key]=[]
                for el in spatial.entities.atlas.walk(body):
                    if el['$type']!='CompoundTemplateElement' or el['HiddenInGame'] or el['Parent bone name']: continue
                    child=self.paths.get(el['Template name'].lower().replace('\\','/')+'.binarytemplate')
                    if child and child['kind'] in (1,5,7,8,1281):
                        self.children[key].append((child,spatial.rows(el['Location matrix'])))
            for child,local in self.children[key]:
                yield from self.expand(child,[spatial.transform(v,matrix) for v in local],parents+(key,))

    def export(self,scene,world,city,nets,lighting,out):
        out.mkdir(exist_ok=True)
        layers={e['Id']:e for e in spatial.entities.atlas.walk(scene['scene']['Layer system'])
                if e['$type']=='EntityLayer' and e['Enabled in game'] and e['Visible in game']}
        instances,lights,sources=[],[],[]
        masks={}
        def add(mesh,guid,layer,group,matrix):
            export_mesh(mesh,self.meshes,self.codec,self.materials,self.out,autumn=False)
            descriptor=self.meshes[mesh['id']]
            if descriptor['projection'] or descriptor['translucent']: group='detail'
            instances.append(dict(mesh=mesh['id'],root=guid,layer=layer,group=group,matrix=matrix))
        for guid,item in scene['items'].items():
            layer=item['layer']
            if layer not in layers: continue
            l=layers[layer]
            masks[guid]=l['Scene variation mask']
            if item['kind'] not in (1,5,7,8,19,1281) or not item['body'].get('Visibility counter',1): continue
            if re.search('bound|placement|toxicgas|gradient|occlud',l['Name'],re.I): continue
            if item['kind'] in (8,19):
                physical=item['kind']==19
                b=item['body']['Common'] if physical else item['body']
                color=b['Color']
                radius=b['Max radius' if physical else 'End falloff']
                if radius>0:
                    lights.append(dict(root=guid,p=world[guid][3][:3],radius=radius,rgb=rgb(color),
                                       power=b['Intensity']/70000 if physical else color[1]))
                continue
            ref=self.refs.get(item['template'])
            if not ref or ref['label'].startswith(('BOX_','AIBasic','AutomatonRefueling','SYS_')): continue
            if item['kind']==7 and not item['body'].get('StartAtGameInit'): continue
            for mesh,m in self.expand(ref,world[guid]):
                name=mesh['label']
                if mesh['kind']!=1:
                    sources.append((guid,layer,mesh,m))
                    continue
                if re.search('marker|^selector$|^1U_tech|^LightProbe|^SCM_|collider|^BLD_Pyramid|^scene_|snowquad|gradient|placement|^cube$|^quad$|custommesh|oclude|^box_|^sys_|^dummy|^ENV_FakeGround',name,re.I): continue
                group='site'
                if 'decal' in name.lower() or 'decal' in l['Name'].lower(): group='detail'
                elif re.search('forest|tree|pine',name+' '+l['Name'],re.I): group='forest'
                elif item['kind']==1 and not name.startswith(('RES_','BLD_','Construction_site')): group='cliffs'
                add(mesh,guid,layer,group,sum(m,[]))
        for net in nets.values():
            root=net['id']
            layer=scene['items'][root]['layer']
            for matrix,key in self.roads(net):
                add(self.by_id[key],root,layer,'site',matrix)
        from builders_effects import effects
        attached,sprites=effects(sources,self.refs,self.codec,self.materials,
            lambda mesh:export_mesh(mesh,self.meshes,self.codec,self.materials,self.out,autumn=False),
            instances,winter=True)
        lights.extend(attached)
        lights=[p for p in lights if p['radius']>0 and p['power']>0]
        # Los atlas XYBA codifican vectores de movimiento en RG. Usar alfa y el color del emisor.
        for sprite in sprites:
            name=self.materials.textures[sprite['texture']]['path']
            if '/xyba/' in name or 'smoke' in name:
                sprite['opacityOnly']=True
                sprite['tint'][3]*=.12
            elif 'glow' in name:
                sprite['size']=[n*.16 for n in sprite['size']]
                sprite['tint'][3]*=.23
            elif 'snowfall' in name:
                sprite['tint'][3]*=.08
        snow=self.materials.texture('environment/terrain/substances/snow_col_dark.texture')
        meshes={i['mesh']:self.meshes[i['mesh']] for i in instances}
        textures={p[k] for mesh in meshes.values() for p in mesh['parts'] for k in ('color','normal') if p[k]}
        textures.add(snow)
        textures.update(s['texture'] for s in sprites)
        variants=scene['scene']['Scene variations'] or ['default']
        check(all(i['root'] in masks for i in instances) and len(variants)<=32,city['id'])
        check(all(any(masks[i['root']] & (1<<v) for i in instances) for v in range(len(variants))), 'Variante vacía')
        used={i['root'] for i in instances+sprites+lights} | {p['id'] for p in city['points']}
        masks={k:v for k,v in masks.items() if k in used}
        result=dict(snow=snow,sha=city['sha'],instances=instances,meshes=meshes,variants=variants,masks=masks,
                    textures={k:self.materials.textures[k] for k in sorted(textures)},
                    lights=lights,sprites=sprites,presets=lighting['presets'],lighting=lighting['presets']['07'])
        (out/'scene.json').write_text(json.dumps(result,allow_nan=False,separators=(',',':')))
        print(len(instances),len(meshes),len(textures),len(lights),len(sprites),flush=True)

    def roads(self,net):
        variants=self.atlas['street']['straight']
        x,z=net['center']
        for road in net['roads']:
            radius=net['base']+road['inner']*net['step']
            span=math.radians(road['span'])
            length=radius*span if span else (road['outer']-road['inner'])*net['step']
            n=math.ceil(length/self.atlas['environment']['step'])
            for i in range(n):
                t=(i+.5)/n
                a=math.radians(road['start'])+span*t
                c,s=math.cos(a),math.sin(a)
                r=radius if span else radius+t*length
                u,v=(-s,c) if span else (c,s)
                scale=length/n/4+.055
                yield [u*scale,0,v*scale,0, 0,1,0,0, -v,0,u,0, x+r*c,.16,z+r*s,1],variants[i%len(variants)]
