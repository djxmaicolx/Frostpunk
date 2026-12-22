"""Efectos iniciales de Builders. Mantener el GUID de la entidad para las ediciones."""
from campaigns import check, spatial, rgb
import re


def effects(sources, refs, codec, mats, write_mesh, instances, winter=False):
    lights, sprites = [], []
    cache = {}

    def body(r):
        if r['key'] not in cache:
            cache[r['key']] = spatial.graphics.decode_template(spatial.frost.load(r), r, codec)
        return cache[r['key']]

    def rgba(pair):
        return [v / 255 for v in rgb(pair)] + [(pair[0] >> 24) / 255]

    def position(m, v):
        return spatial.transform(v[:3] + [1.], m)[:3]

    for guid, layer, ref, m in sources:
        name = ref['label']
        b = body(ref)
        if ref['kind'] == 8:
            lights.append(dict(root=guid, p=m[3][:3], radius=b['End falloff'],
                               power=b['Color'][1], rgb=rgb(b['Color'])))
            continue
        if winter and not re.search(r'SnowCap_|FOG|snowMyst|SnowSFX|EndlessCapSnow|Freezing_Falling|Smoke|WhiteSteam|Flame|Light|Lantern|FireSmall|Sparkling|V[Aa][Uu][Ll][Tt]_CLOSED',name,re.I):
            continue
        if not winter and name == 'SFX_SnowCap_03_Stockpiles':
            continue  # La cubierta de nieve se reserva para invierno.
        for e in b['Element definitions']['Element definitions']:
            if not e['Enabled']:
                continue

            def value(k):
                return e[k]['Constant value'] if isinstance(e[k], dict) else e[k]

            if winter and e['$type'] not in ('SFXMeshElementDefinition','SFXPhysicalPointLightElementDefinition','SFXPointLightElementDefinition','SFXQuadElementDefinition','SFXParticleElementDefinition'):
                continue
            p = position(m, value('Position'))
            kind = e['$type']
            if kind == 'SFXMeshElementDefinition':
                if winter and not name.startswith(('SFX_SnowCap_', 'SFX_VAULT_CLOSED')): continue
                mesh = refs[e['Mesh template']]
                check(winter or layer == 73 and mesh['id'] == 'ae848afa' and
                      value('Rotation')[:3] == [0]*3, name)
                write_mesh(mesh)
                matrix = [[v*s for v in axis] for axis, s in zip(m[:3], value('Scale'))]
                instances.append(dict(root=guid, layer=layer, group='site' if winter else 'birds', mesh=mesh['id'],
                                      matrix=sum(matrix, []) + p + [1.], clip=e.get('Animation')))
            elif winter and kind == 'SFXPointLightElementDefinition':
                lights.append(dict(root=guid,p=p,radius=value('Range')[0],
                                   power=value('Color')[1],rgb=rgb(value('Color'))))
            elif kind == 'SFXPhysicalPointLightElementDefinition':
                lights.append(dict(root=guid, p=p, radius=value('Max Radius')[0],
                                   power=value('Intensity')[0]/70000, rgb=rgb(value('Physical Color'))))
            elif kind == 'SFXQuadElementDefinition':
                color = value('Color')
                sprites.append(dict(root=guid, texture=mats.texture(e['Texture file name']),
                                    p=p, size=value('Scale')[:2], tint=rgba(color), gain=color[1]))
            elif kind == 'SFXParticleElementDefinition':
                q = body(refs[e['Particle template']])['Particle system definition']
                gain = value('Color multiplier')
                colors = [q[f'Node {i} color'] for i in range(4)]
                sprites.append(dict(root=guid, texture=mats.texture(q['Texture file name']), p=p,
                    size=[v*value('Shape multiplier')[0] for v in q['Shape'][:2]],
                    tint=rgba(gain), gain=gain[1], particle=dict(
                        fog=bool(re.search("fog|snow|freezing",name,re.I)) if winter else layer == 15, basis=sum(m[:3], []), extent=q['Emitter size'][:3],
                        velocity=q['Initial velocity'][:3], variation=q['Initial velocity var'][:3],
                        life=q['Life time']*value('Life time multiplier')[0],
                        rate=q['Spawn rate']*value('Spawn rate multiplier')[0],
                        rotation=q['Rotation speed'], frames=[q['Texture frames X'],q['Texture frames Y']],
                        times=[0, q['Node 1 time'], q['Node 2 time'], 1],
                        sizes=[q[f'Node {i} size'] for i in range(4)],
                        colors=[rgba(c) for c in colors])))
            else:
                raise ValueError(name + ' · ' + kind)
    return lights, sprites
