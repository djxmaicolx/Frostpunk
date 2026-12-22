"""Plantilla de terreno privada de El último otoño para el modo de edición.

Usar únicamente sobre la salida efímera de compile_saved. Se conserva la etapa
inicial, sin las transiciones de nieve de campaña. El relieve original no se publica
en ninguna clave propia de Steam. Igual que frostendless, se registran recursos
nuevos y se actualizan las referencias de la copia de la escena.
"""
from pathlib import Path
import struct

import frostmesh
import gameplay_resources as gp
from integration import read_json, read_verified, require, resources, sha


TERRAIN = 'feaa4d843236d38fbe4f7a4a01dd5bbd'
STEM = 'graphics/environment/snowpro/builders/stage0/snowterrainbuilders'

# F1 macOS 1.6.1. Cada sufijo da el ID, la huella descomprimida y la almacenada.
# Se coteja por ruta en test_project.py y por ambos hashes en gp.members.
MEMBERS = {
    '.binarytemplate': ('9dcaec08',
        'e1957f499823c6be5a70b4594fd9971d0583f6b41b80ae3e810481ffe80ee559',
        'eacaff94de1e48e72cc4fbf8504cc08878d662439ebfdcdcd98d7fdb1696a61b'),
    '.albedo.texarray': ('42d1d858',
        'aebcfdb4a215a46090eb7054915207118fd0296e6ec826207c2b1f21f74dd1e6',
        'ba74f0229f08c4441f26be28f63fd0df0496dbdca8eb71528961926c88d91fe6'),
    '.complementarypbr.texture': ('9c613fd4',
        'bb270151eaf72a6675c08b867c963f305339f89de19225d578b69f73aee9aa8b',
        '6395554a09b7187da9261762c196667b246ae66787413c5bd79efe28ac24efcb'),
    '.complementarypbr_low.texture': ('45fa3a2e',
        '5b322e0cef66fa6fd723395c27116c131f9fb9b77b9dbfb4860613faa0907f94',
        '8e0984ae692d80a31dbfbdea265d1424ee8d2135e4f8024b2faf8a4c60aa785e'),
    '.density.texture': ('52dda1fb',
        '76def60268d98943ccd0b9f9a80083854e5c34924f48ec525614e58c03e323d8',
        'fbd4b43ec1e0a768f881b930a8b1727685deed72003b3459e9791f40f4b41dad'),
    '.hm.texture': ('9fc30ac4',
        '9698e39bdcdfc7d9eec43817a7c3dd5b7c8ea9b25d4825c4ba0d2c9c144ea8cd',
        'daabd280dc9248a6be0d655b9845be28437a78c0efc8513a5297eecd0a3d447c'),
    '.hm_low.texture': ('ff0415a5',
        'f5db0a5aa2e42d2efc0cf1b3748cc25dee7b972a3085e5c4abcfee29746e6dae',
        'e2566f19462b0f8f599fa61be19c9e36956ee81047fd00b03e24a88a908e4645'),
    '.materialblend.texture': ('664c080c',
        '0600926191035208a9bbc5a0e9bcf9cabaf5e8942f63afe319ed2e3a611a5f2a',
        'adddb42a1d6bf5170f36ec05fff3ef1cf07b4c268cacefd2d837724de542d715'),
    '.materialblend_low.texture': ('0b01636e',
        '8e2e17548f7eff7c146bf0ffedc4a6fd88e1037e2b04f851e4de5c362b872338',
        '4400bb03c54e483c99668dc3759b9e8c40da72e5287fc3c7407b84edca5a303b'),
    '.materialblendup.texture': ('592246f9',
        '29c52290dfb02352c9135f9639265df9fa56f90622e7e6fa9e8900b2d9046afb',
        'c5541e18fddd03734729b4d85b20c22292cf1196fd9780c8e908bfc478296a48'),
    '.materialblendup_low.texture': ('a515036b',
        'b2152bee3a4f7174234cffd22031fb26a476ef0c34a5526f6d20dcfafbe0de94',
        'd7917cb3cd0ff590a9a0592d28a9f6db0324271309a7a40bb666f50489f29347'),
    '.materiallayer.texture': ('6a7a28c7',
        'ea540aef137bd22b5b050d8a2a4915704a7091dfe4cc47d9a675d3234457fe0a',
        'fbf4172d8bf93d286f006f62b9bc1eaebe79748288d2b3753a415c8b0a926f49'),
    '.materiallayer_low.texture': ('f622a9bd',
        'ae80c16eae4b6d6f9a1f0532b934e39bf151751ff707c91c90f239e9d558c123',
        '96aad1e7b2f9778ea1c78ebe965c827d99c192348d39d6ace19a14529ab3aef1'),
    '.materiallayerup.texture': ('8e56666c',
        'ccb26735ee3234b389cf12b8e0efac8f4d68b1a506d94da0b61f6aa4c4569df8',
        '7e188f1244a85b157c661ea0de90eb7a4dcd9e6276da733f6de8ceb4155d1ae3'),
    '.materiallayerup_low.texture': ('3ab6c9f6',
        '61c9a2aa5b9677f291e9d0507e6103d7e4e6a122edcf669af16b375836058735',
        '91ec518a91395d225ffda060f9e10be532e6aec3dab7fa11346ec7329cb2e440'),
    '.pbr.texarray': ('1da6923c',
        'd512c7707266b8c2b021fb6b46fd4ee361a57589bfc9d8b070d510e720be2c15',
        'f9279bf44124378a655d800a1b43152cac78504a6788329e20ce290d04e559a5'),
    '.softness.texture': ('1047dd30',
        '8bfbd067c2d5fab16820a0b9176b67f8ad78333dbb5c53431f525c53a782b148',
        'a0c080315102132507fc90ab49570c85d6e840b94df6935b064c914487a809f5'),
}

# Relectura y reserialización F4 de TerrainTemplate de 364 bytes.
_PHASES = b'\x01\x02\0\0\0\x01LittleSnow\0\x01\x01\x01\x01\x01Snow\0\x01\x01\x01\x01'


def _clone_template(source, guid):
    require(len(source) == 364 and source[:16].hex() == TERRAIN
            and source[309:340] == _PHASES, 'EDITOR_GROUND_PROFILE')
    # Enable terrain upgrade stages = false y cero TerrainStageUpgradeDescriptor.
    return bytes.fromhex(guid) + source[16:309] + bytes(5) + source[340:]


def _preload(body, stem):
    # La precarga de Builders incluye además otras 22 texturas de las dos
    # transiciones. El resto de plantillas y los parámetros permanecen intactos.
    old, new = STEM.encode(), stem.encode()
    expected = {old + s.replace('.texture', '.dds').encode()
                for s in MEMBERS if s != '.binarytemplate'}
    at = removed = templates = 0
    out = bytearray()
    for group in range(3):
        count, = struct.unpack_from('<I', body, at)
        at += 4
        entries = []
        for _ in range(count):
            end = body.index(0, at + 1)
            key = body[at + 1:end]
            record = body[at:end+9]
            at = end + 9
            if group == 0 and key.startswith(old + b'.'):
                if b'_stage1.' in key or b'_stage2.' in key:
                    removed += 1
                    continue
                require(key in expected, 'EDITOR_GROUND_PRELOAD')
                expected.remove(key)
                record = record.replace(old, new)
            elif group == 2 and key == b'templates/' + old:
                record = record.replace(old, new)
                templates += 1
            entries.append(record)
        out.extend(struct.pack('<I', len(entries)))
        out.extend(b''.join(sorted(entries) if group != 1 else entries))
    require(not expected and removed == 22 and templates == 1, 'EDITOR_GROUND_PRELOAD')
    return bytes(out) + body[at:]


def private_ground(framework, files, extras, terrain, *, document=None):
    """Devolver copias enlazadas, suplemento de plantillas/texturas e identidades."""
    if not terrain and not document:
        return files, extras, dict(guid=TERRAIN, textures={})
    import frostendless
    from frost_ids import murmur2
    layers = {'.hm': (2, 4), '.materiallayer': (4, 2), '.materiallayerup': (4, 2)}
    allowed = {int(MEMBERS[k + '.texture'][0], 16) for k in layers}
    require(terrain.keys() <= allowed and extras.keys() <= {'templates'}, 'EDITOR_GROUND_LAYERS')
    profile = read_json(Path(gp.__file__).with_name('EndlessProfile.json'))
    members = {'fdf27723': profile['members']['fdf27723']}
    for suffix, (key, digest, stored) in MEMBERS.items():
        family = 'templates' if suffix == '.binarytemplate' else 'textures-s3'
        require(f'{murmur2((STEM + suffix).encode()):08x}' == key, 'EDITOR_GROUND_PATH')
        members[key] = [family, digest, stored]
    source = gp.members(framework, dict(profile, members=members),
                        dict.fromkeys(members, []), terrain_sources=True)
    occupied = {}
    for family in ('templates', 'textures-s3'):
        index = read_verified(resources(framework) / (family + '.idx'))[0]
        require(sha(index) == profile['indices'][family], 'EDITOR_GROUND_INDEX')
        occupied[family] = {k for k, *_ in gp.ENTRY.iter_unpack(index[11:])}
    payload = {'templates': dict(extras.get('templates', {})), 'textures-s3': {}}

    def publish(family, key, data):
        ident = murmur2(key.encode('ascii'))
        require(ident not in occupied[family] and ident not in payload[family], 'EDITOR_GROUND_COLLISION')
        payload[family][ident] = data
        return f'{ident:08x}'

    identity = ''.join(f'{k:08x}' + sha(v) for k, v in sorted(terrain.items()))
    if document:
        require(document in ('new','custom','play0','play1'), 'EDITOR_GROUND_DOCUMENT')
        identity = document if document.startswith('play') else document + '/' + identity
    label = 'ff_terrain_' + sha(('Editor/1/' + identity).encode())[:20]
    stem = 'graphics/' + label
    guid = sha(stem.encode())[:32]
    scene = files['binaryscene']
    old = bytes.fromhex(TERRAIN)
    require(scene.count(old) == 1 and bytes.fromhex(guid) not in scene, 'EDITOR_GROUND_BINDING')
    files = dict(files, binaryscene=scene.replace(old, bytes.fromhex(guid)),
                 reslist=_preload(files['reslist'], stem))
    template = _clone_template(source['templates'][0x9dcaec08], guid)
    tpl = publish('templates', stem + '.binarytemplate', template)
    table = frostmesh.CATALOG
    catalog = payload['templates'].get(table, source['templates'][table])
    payload['templates'][table] = frostmesh.catalog(catalog, [(guid, label)], {guid: 22})

    textures = {suffix: source['textures-s3'][int(key, 16)]
                for suffix, (key, _, _) in MEMBERS.items() if suffix != '.binarytemplate'}
    for layer, (stride, factor) in layers.items():
        high, low = layer + '.texture', layer + '_low.texture'
        key = int(MEMBERS[high][0], 16)
        if key in terrain:
            raw = terrain[key]
            require(len(raw) == len(textures[high]) and raw[:144] == textures[high][:144],
                    'EDITOR_GROUND_TEXTURE')
            textures[high] = raw
            textures[low] = frostendless.downsample(raw, textures[low], stride, factor)
    ids = {k: publish('textures-s3', stem + k, v) for k, v in textures.items()}
    return files, payload, dict(guid=guid, template=tpl, stem=stem, textures=ids)
