import hashlib

from map_export import scenes, editable, check, spatial

import campaigns

import missions

def sha(raw):
    return hashlib.sha256(raw).hexdigest()

def assets(db,models,codec):
    refs={r['key']:r for r in spatial.graphics.inventory(db)}
    paths={p:refs[k] for k,p in db.execute('select key,path from template') if p and k in refs}
    cache={}
    out={}
    for _,scene,_,_,rocks,_ in campaigns.PROFILES:
        items=models[scene]['items']
        parents={i['parent'] for i in items.values()}
        for g,i in items.items():
            ref=refs.get(i['template'])
            if not ref or i['name']=='Vault_001' or ref['label'].startswith('Dock'):
                continue
            kind=campaigns.group(scene,i,ref['label'],rocks)
            if not kind:
                continue
            if ref['key'] not in cache:
                cache[ref['key']]=next((m['id'] for m,_ in campaigns.parts(ref,paths,codec)),None)
            mesh=cache[ref['key']]
            if not mesh or mesh in out:
                continue
            # Solo cuerpos raíz independientes. Un GUID de malla nunca se usa como plantilla.
            b=i['body']
            component={c['$type'] for c in b['Components']}
            independent=(i['depth']==1 and g not in parents and not b['Additional components']
                         and not b['Additional component sets'] and not b['Mount to bone'])
            safe=independent and (i['kind'] in (1,5) and not component or i['kind']==1281
                and component<={'HeatMapComponent','FrostpunkCurvedAreaComponent'}
                and not i['name'].startswith(('Generator','Stockpiles','silo','Vault','Elevator')))
            out[mesh]=[scene,g,kind,i['template']] if safe else None
    check(len(out)==162,'Selección de F7 distinta')
    variants={}
    for mesh,(scene,guid,_,template) in ((k,v) for k,v in out.items() if v and v[2]=='city'):
        label=refs[template]['label']
        if label not in ('Tent','Bunkhouse'):
            continue
        variant,=[r for r in refs.values() if r['label']=='[Builders] '+label]
        def parts(row):
            b=codec.decode_template(spatial.frost.load(row),row)['body']
            return [e['Name'] for e in scenes.entities.atlas.walk(b) if e['$type']=='CompoundTemplateElement']
        check(parts(variant)==parts(refs[template]),'Elementos de variante '+label)
        b=codec.decode_template(spatial.frost.load(variant),variant)['body']
        component,=[c for c in b['Components'] if c['$type']=='FrostpunkCurvedAreaComponentTemplate']
        i=models[scene]['items'][guid]
        raw=codec.encode(scenes.profile.BODIES[i['kind']],i['body'])
        check(raw[226:242]==bytes.fromhex(i['body']['Components'][0]['TemplateGUID']),'GUID de sector')
        variants[mesh]=[variant['key'],component['GUID']]
    check(len(variants)==2,'Variantes de Builders')
    return out,variants

def construction(db,codec,models,assets):
    """Una sola extracción para las calles, reservas y huellas de ambas aplicaciones."""
    import math
    refs={r['key']:r for r in spatial.graphics.inventory(db)}
    cache={}
    def components(key):
        if key not in cache:
            row=refs[key]
            cache[key]=codec.decode_template(spatial.frost.load(row),row)['body']['Components']
        return cache[key]
    scenarios=missions.decode(missions.CURRENT,missions.resources()[missions.CURRENT])
    rules={scenarios[2]['cities'][s['cities'][0]]['scene']:s['min_ring'] or 0
           for s in scenarios[0]['scenarios'] if s['enabled']}
    check(rules['CityMaps/BUILDERS/Builders_14']==6 and sum(rules.values())==6,'Mínimo de campaña')
    lots={}
    for mesh,spec in assets.items():
        if not spec or spec[2]!='city':
            continue
        scene,guid,_,key=spec
        item=models[scene]['items'][guid]
        areas=[a['Area'] for a in item['body']['Components'] if 'Area' in a and 'CityCenter' in a]
        if not areas:
            continue
        a,=areas
        lo,hi=spatial.collision(db,codec,refs[key]['id'])['box']
        mat=spatial.rows(item['body']['Local location matrix'])
        yaw=math.degrees(math.atan2(mat[0][2],mat[0][0]))
        direction=a['StartAngle']+a['AngleLength']/2
        axis=round((yaw-direction)/90)
        check(abs(yaw-direction-90*axis)<.01,'Orientación del donante')
        w,h=[round((hi[j]-lo[j])/5) for j in (0,2)]
        if axis%2==0:
            w,h=h,w
        check(h==a['RingCount']-1,'Profundidad del donante')
        building,=[c for c in components(key) if 'Minimal valid ring' in c]
        minimum=building['Minimal valid ring']
        check(minimum in (None,0) and building['Max valid ring'] is None,'Restricción de plantilla')
        lots[mesh]=dict(width=w,depth=h,bearing=direction,minimum=minimum)
    grids={}
    for scene,model in models.items():
        items=model['items']
        layers={o['Id']:o['Enabled in game'] for o,*_ in scenes.corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
        masks={o['Id']:o['Scene variation mask'] for o,*_ in scenes.corpus.objects(model['scene']) if o['$type']=='EntityLayer'}
        variants=model['scene']['Scene variations']
        nets={}
        piles={}
        for guid,i in items.items():
            for n in i['body']['Components']:
                if n['$type']!='FrostpunkRadialStreetNetComponent':
                    continue
                tpl,=[c for c in components(i['template']) if 'Base radius' in c]
                base,step=n['BaseRadius'],n['RingStep']
                check(step==tpl['Ring step']==5 and i['depth']==1,'Red radial')
                # Intervalo local desde el contador de segmentos hasta RingStep (excluido).
                begin=n['SerializationHelper'][0]['$at']-4
                end=n['$end']-4
                body=codec.encode(i['body']['$type'],i['body'])
                check(n['InitMode']==1 and all(l['Segment']['Type']==l['Segment']['LastConstructedType']==0
                      for l in n['SerializationHelper']),'Estado de las calles')
                check(all(x['ConnectionToCenter']==x['PlannedConnectionToCenter']==0 and
                          x['NetPosition']['Ring']==j for j,r in enumerate(n['Rings']) for x in r['Nodes']),
                      'Estado de los nodos')
                roads=[]
                links=[]
                for l in n['SerializationHelper']:
                    pair=[]
                    for side in ('First','Second'):
                        ring,index=l[side+'NodeRing'],l[side+'NodeIndex']
                        node=n['Rings'][ring]['Nodes'][index]
                        pair.append((ring,index,node['NetPosition']['Angle']))
                    links.append((pair,l['Segment'].get('Radius',0)))
                connected={v for pair,_ in links for v in pair if v[0]==0}
                while True:
                    old=len(connected)
                    for pair,_ in links:
                        if connected.intersection(pair):connected.update(pair)
                    if len(connected)==old:break
                for (u,v),radius in links:
                    a,b=u[0],v[0]
                    check((radius and a==b) or (not radius and a!=b),'Tipo de calle')
                    roads.append(dict(inner=min(a,b),outer=max(a,b),start=u[2]%360,
                                      span=((v[2]-u[2])%360 or 360) if radius else 0,connected=u in connected))
                mode='builders' if 'BuildersEndless' in i['name'] else 'normal'
                check(mode not in nets and layers[i['layer']],'Red duplicada o inactiva')
                if model['name'] not in rules:
                    check(all(bool(masks[i['layer']] & (1<<j)) == (v.startswith('Builders')==(mode=='builders'))
                              for j,v in enumerate(variants)),'Variantes de red incompatibles')
                nets[mode]=dict(id=guid,streetData=[begin,end,sha(body[begin:end])],center=n['Center'][::2],base=base,step=step,
                    reserve=base+step*rules.get(model['name'],0),roads=roads,occupied=[])
        for guid,i in items.items():
            for c in i['body']['Components']:
                if c['$type']!='FrostpunkCurvedAreaComponent':continue
                a=c['Area']
                for net in nets.values():
                    if c['CityCenter']==net['id'] and a['RingCount']>1:
                        net['occupied'].append(dict(id=guid,ring=a['StartRing'],depth=a['RingCount']-1,
                            start=a['StartAngle']%360,span=a['AngleLength']))
            if not (i['depth']==1 and (i['name'].startswith('RES_Pickable') or
                    i['kind']==1281 and refs[i['template']]['label'].startswith('RES_Pickable_')) and layers[i['layer']]):continue
            if not any(c.get('Block other buildings placement') for c in components(i['template'])):continue
            mat=spatial.rows(i['body']['Local location matrix'])
            try:
                lo,hi=spatial.collision(db,codec,refs[i['template']]['id'])['box']
            except ValueError as exc:
                if 'único CollisionBox' not in str(exc):raise
                continue
            corners=[[math.fsum(a*mat[j][k] for j,a in ((0,x),(2,z),(3,1))) for k in (0,2)]
                     for x,z in [(lo[0],lo[2]),(hi[0],lo[2]),(hi[0],hi[2]),(lo[0],hi[2])]]
            piles[guid]=corners
        check(set(nets)==({'normal'} if model['name'] in rules else {'normal','builders'}),'Redes de ciudad incompletas')
        grids[scene]=dict(nets=nets,piles=piles)
    check(len(lots)==13,'Catálogo radial distinto')
    return dict(lots=lots,grids=grids)
