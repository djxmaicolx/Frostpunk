"""FrostCampaign/1 sobre SessionComposer con Frost162 en Mac y Steam 1.6.2 en Windows."""
from __future__ import annotations

from copy import deepcopy
from pathlib import Path
import re
import struct
import uuid
import zlib

import frostconfig
import frosttrees
import frostupdates
import gameplay_resources as gp
import integration as api
import menu_templates
import session_composer as sc

require = api.require

SCHEMA = 'FrostCampaign/1'
GROUP_MANIFEST_SCHEMA = 'FrostScenarioGroups/1'
ZERO = '0' * 32
HEX8 = re.compile(r'[0-9a-f]{8}')
HEX32 = re.compile(r'[0-9a-f]{32}')
GROUP_ID_RE = re.compile(r'[a-z][a-z0-9_-]{0,46}')
MOD_ID_RE = re.compile(r'[a-z][a-z0-9_-]{0,63}')

SCENARIOS_ID = 0xe4b887d4
QUESTS_ID = 0x3f9580a7
EVENTS_ID = 0x51306bed
DILEMMAS_ID = 0x5ee5324d
TECH_ID = 0x7e91730e
SOCIETY_ID = 0xaee5c154
ECONOMY_ID = 0xe367b2e4
MODIFIERS_ID = 0xbe751249
EFFECTS_ID = 0x38894864
CAROUSEL_TEMPLATE_ID = 0x27f609fb

SCENE_MAGIC = 0x5CE4EB14
SCENE_HEADER = struct.pack('<5I', SCENE_MAGIC, 101, 0xFFFFFFFF, 1, 1)
SCENE_SUBDIV_PREFIX_BYTES = 83
RAND_COMP_MARKER = b'\x01FrostpunkWorldMapRandomizationComponentTemplate\x00'
RESLIST_ARRAYS = (
    'Textures', 'Shaders', 'Templates', 'Fonts', 'Sounds',
    'StreamableSounds', 'Animations', 'Voices', 'Videos', 'Sequences',
)
MAX_CAMPAIGN_BYTES = api.DOCUMENT_BYTES


def _load_society_module():
    try:
        import tree_society as soc_mod
        return soc_mod
    except ImportError:
        import society as soc_mod
        return soc_mod


def _load_codecs():
    """Cargar codecs F4 empaquetados en AppEntry (o desde FrostLibrary/Tools/configs en desarrollo)."""
    names = (
        ('scenarios', 'common', SCENARIOS_ID),
        ('quests', 'common', QUESTS_ID),
        ('events', 'common', EVENTS_ID),
        ('dilemmas', 'common', DILEMMAS_ID),
        ('tech', 'common', TECH_ID),
        ('society', 'common', SOCIETY_ID),
        ('economy', 'common', ECONOMY_ID),
        ('modifiers', 'common', MODIFIERS_ID),
        ('effects', 'common', EFFECTS_ID),
    )
    loaded = {}
    for alias, fam, ident in names:
        pair = frostconfig.get_f4_codec(fam, ident)
        require(pair is not None, f'CAMPAIGN_MISSING_CODEC {fam}/{ident:08x}')
        loaded[alias] = pair
    return loaded


def _read_family_index(framework: Path, family: str) -> tuple[bytes, Path]:
    repo = api.repository(framework)
    resources = api.resources(framework)
    idx, dat = (resources / (family + ext) for ext in ('.idx', '.dat'))
    require(dat.resolve(strict=True) == dat and (repo / dat.name).resolve(strict=True) == dat,
            'CAMPAIGN_INVALID_DAT ' + family)
    index = api.read_verified(idx)[0]
    if api.platform_io:
        require(api.sha(index) == api.platform_io.INDEX.get(family), 'CAMPAIGN_INVALID_INDEX ' + family)
    require(index.startswith(gp.HEADER) and len(index) >= 11
            and len(index) == 11 + gp.ENTRY.size * int.from_bytes(index[3:11], 'little'),
            'CAMPAIGN_INVALID_INDEX ' + family)
    local = repo / idx.name
    require((api.platform_io and local == idx)
            or (local.is_symlink() and local.resolve(strict=True) == idx)
            or (family == 'common' and not local.is_symlink() and api.read_verified(local)[0] == index),
            'CAMPAIGN_INVALID_REPOSITORY ' + family)
    return index, dat


def _stock_ids_for(framework: Path, family: str, cache: dict[str, frozenset[int]]) -> frozenset[int]:
    if family not in cache:
        index, _ = _read_family_index(framework, family)
        cache[family] = frozenset(row[0] for row in gp.ENTRY.iter_unpack(index[11:]))
    return cache[family]


def _read_stock_member(framework: Path, family: str, ident: int) -> bytes:
    index, dat = _read_family_index(framework, family)
    limit = 68 * 1024 * 1024 if family == 'textures-s3' else gp.LIMIT
    matches = [row for row in gp.ENTRY.iter_unpack(index[11:]) if row[0] == ident]
    require(len(matches) == 1, f'CAMPAIGN_MISSING_MEMBER {family}/{ident:08x}')
    _, size, expanded, offset, flag = matches[0]
    allow_empty = family == 'scenes' and expanded == 0
    require(flag == 1 and 0 < size <= limit and (0 < expanded <= limit or allow_empty),
            f'CAMPAIGN_INVALID_MEMBER {family}/{ident:08x}')
    with dat.open('rb') as stream:
        stream.seek(offset)
        raw = stream.read(size)
    require(len(raw) == size, f'CAMPAIGN_INVALID_STREAM {family}/{ident:08x}')
    codec = zlib.decompressobj(31)
    body = codec.decompress(raw, expanded + 1)
    require(not codec.unused_data and not codec.unconsumed_tail and len(body) == expanded,
            f'CAMPAIGN_INVALID_GZIP {family}/{ident:08x}')
    return body


def parse_binary_scene(raw: bytes) -> dict:
    """Parsear contenedor .binaryscene preservando cuerpos de entidad y variaciones de SceneEntity."""
    require(isinstance(raw, (bytes, bytearray)) and len(raw) > 32 and raw[:20] == SCENE_HEADER,
            'CAMPAIGN_SCENE_HEADER')
    require(raw[20] == 1, 'CAMPAIGN_SCENE_NAME')
    end_name = raw.index(0, 21)
    scene_name = bytes(raw[21:end_name]).decode('ascii')
    require(bool(scene_name) and raw[end_name + 1] == 0, 'CAMPAIGN_SCENE_NAME')
    pos = end_name + 2
    se_len, = struct.unpack_from('<I', raw, pos)
    pos += 4
    require(SCENE_SUBDIV_PREFIX_BYTES < se_len <= len(raw) - pos, 'CAMPAIGN_SCENE_ENTITY')
    se_raw = bytes(raw[pos:pos + se_len])
    pos += se_len

    p = SCENE_SUBDIV_PREFIX_BYTES
    if se_raw[p] == 0:
        p += 1
    else:
        require(se_raw[p] == 1, 'CAMPAIGN_SCENE_SEQUENCES')
        p = se_raw.index(0, p + 1) + 1
    var_start = p
    var_count, = struct.unpack_from('<I', se_raw, p)
    p += 4
    require(var_count <= 64, 'CAMPAIGN_SCENE_VARIATIONS')
    variations = []
    for _ in range(var_count):
        require(p < len(se_raw) and se_raw[p] == 1, 'CAMPAIGN_SCENE_VARIATIONS')
        ve = se_raw.index(0, p + 1)
        variations.append(se_raw[p + 1:ve].decode('ascii'))
        p = ve + 1
    var_end = p

    item_count, = struct.unpack_from('<I', raw, pos)
    pos += 4
    require(item_count <= 65535, 'CAMPAIGN_SCENE_ITEMS')
    items = []
    seen_guids = set()
    for _ in range(item_count):
        ne = raw.index(0, pos)
        label = bytes(raw[pos:ne]).decode('ascii')
        pos = ne + 1
        require(pos + 51 <= len(raw), 'CAMPAIGN_SCENE_ITEM_HEADER')
        guid = bytes(raw[pos:pos + 16]).hex()
        parent = bytes(raw[pos + 16:pos + 32]).hex()
        template = bytes(raw[pos + 32:pos + 48]).hex()
        pos += 48
        kind, layer = struct.unpack_from('<HB', raw, pos)
        pos += 3
        require(guid != ZERO and guid not in seen_guids, 'CAMPAIGN_SCENE_ITEM_GUID')
        seen_guids.add(guid)
        items.append({
            'name': label,
            'guid': guid,
            'parent': parent,
            'template': template,
            'kind': kind,
            'layer': layer,
            'body': b'',
        })
    for item in items:
        require(pos + 20 <= len(raw), 'CAMPAIGN_SCENE_BODY_HEADER')
        bguid = bytes(raw[pos:pos + 16]).hex()
        blen, = struct.unpack_from('<I', raw, pos + 16)
        pos += 20
        require(bguid == item['guid'] and pos + blen <= len(raw), 'CAMPAIGN_SCENE_BODY')
        item['body'] = bytes(raw[pos:pos + blen])
        pos += blen
    require(pos + 4 == len(raw) and struct.unpack_from('<I', raw, pos)[0] == 0, 'CAMPAIGN_SCENE_SETS')
    return {
        'name': scene_name,
        'se_prefix': se_raw[:var_start],
        'variations': variations,
        'se_suffix': se_raw[var_end:],
        'items': items,
    }


def encode_binary_scene(doc: dict) -> bytes:
    """Serializar contenedor .binaryscene con round-trip binario exacto."""
    require(isinstance(doc.get('name'), str) and bool(doc['name']) and doc['name'].isascii(),
            'CAMPAIGN_SCENE_NAME')
    enc_vars = bytearray(struct.pack('<I', len(doc['variations'])))
    for v in doc['variations']:
        require(isinstance(v, str) and bool(v) and v.isascii() and '\0' not in v,
                'CAMPAIGN_SCENE_VARIATIONS')
        enc_vars.extend(b'\x01' + v.encode('ascii') + b'\x00')
    se_raw = doc['se_prefix'] + bytes(enc_vars) + doc['se_suffix']
    out = bytearray(SCENE_HEADER)
    out.extend(b'\x01' + doc['name'].encode('ascii') + b'\x00\x00')
    out.extend(struct.pack('<I', len(se_raw)) + se_raw)
    items = doc['items']
    out.extend(struct.pack('<I', len(items)))
    for item in items:
        out.extend(item['name'].encode('ascii') + b'\x00')
        out.extend(bytes.fromhex(item['guid']))
        out.extend(bytes.fromhex(item['parent']))
        out.extend(bytes.fromhex(item['template']))
        out.extend(struct.pack('<HB', item['kind'], item['layer']))
    for item in items:
        body = item['body']
        out.extend(bytes.fromhex(item['guid']) + struct.pack('<I', len(body)) + body)
    out.extend(struct.pack('<I', 0))
    return bytes(out)


def parse_randomization_point_body(body: bytes) -> dict:
    """Parsear FrostpunkWorldMapRandomizationComponentTemplate dentro de DefaultRandomizationPoint_*."""
    idx = body.find(RAND_COMP_MARKER)
    require(idx >= 109 and body.count(RAND_COMP_MARKER) == 1, 'CAMPAIGN_WORLDMAP_POINT')
    x, y, z, w = struct.unpack_from('<4f', body, 91)
    random_id, = struct.unpack_from('<H', body, 107)
    p = idx + len(RAND_COMP_MARKER)
    comp_guid = bytes(body[p:p + 16]).hex()
    p += 16
    req_cnt, = struct.unpack_from('<I', body, p)
    p += 4
    require(p + 16 * req_cnt <= len(body), 'CAMPAIGN_WORLDMAP_POINT')
    req_tags = [bytes(body[p + 16 * i:p + 16 * (i + 1)]).hex() for i in range(req_cnt)]
    p += 16 * req_cnt
    allow_cnt, = struct.unpack_from('<I', body, p)
    p += 4
    require(p + 16 * allow_cnt <= len(body), 'CAMPAIGN_WORLDMAP_POINT')
    allow_tags = [bytes(body[p + 16 * i:p + 16 * (i + 1)]).hex() for i in range(allow_cnt)]
    p += 16 * allow_cnt
    rev_cnt, = struct.unpack_from('<I', body, p)
    p += 4
    require(rev_cnt <= (len(body)-p)//2, 'CAMPAIGN_WORLDMAP_POINT')
    reveals = []
    for _ in range(rev_cnt):
        require(p < len(body) and body[p] == 1, 'CAMPAIGN_WORLDMAP_POINT')
        re_end = body.index(0, p + 1)
        reveals.append(bytes(body[p + 1:re_end]).decode('ascii'))
        p = re_end + 1
    require(p + 13 <= len(body), 'CAMPAIGN_WORLDMAP_POINT')
    multipliers = bytes(body[p:p + 12])
    p += 12
    initially_revealed = bool(body[p])
    p += 1
    return {
        'head_before_pos': bytes(body[:91]),
        'pos': [x, y, z, w],
        'random_id': random_id,
        'mid_before_comp': bytes(body[109:idx + len(RAND_COMP_MARKER)]),
        'comp_guid': comp_guid,
        'required_tags': req_tags,
        'allowed_tags': allow_tags,
        'reveals': reveals,
        'multipliers': multipliers,
        'initially_revealed': initially_revealed,
        'tail': bytes(body[p:]),
    }


def encode_randomization_point_body(parsed: dict) -> bytes:
    out = bytearray(parsed['head_before_pos'])
    out.extend(struct.pack('<4f', *parsed['pos']))
    out.extend(struct.pack('<H', parsed['random_id']))
    out.extend(parsed['mid_before_comp'])
    out.extend(bytes.fromhex(parsed['comp_guid']))
    out.extend(struct.pack('<I', len(parsed['required_tags'])))
    for g in parsed['required_tags']:
        out.extend(bytes.fromhex(g))
    out.extend(struct.pack('<I', len(parsed['allowed_tags'])))
    for g in parsed['allowed_tags']:
        out.extend(bytes.fromhex(g))
    out.extend(struct.pack('<I', len(parsed['reveals'])))
    for rev in parsed['reveals']:
        out.extend(b'\x01' + rev.encode('ascii') + b'\x00')
    out.extend(parsed['multipliers'])
    out.append(1 if parsed['initially_revealed'] else 0)
    out.extend(parsed['tail'])
    return bytes(out)


def parse_reslist(raw: bytes) -> dict[str, list[tuple[str | None, int, int]]]:
    pos = 0
    result = {}
    for arr_name in RESLIST_ARRAYS:
        require(pos + 4 <= len(raw), 'CAMPAIGN_RESLIST_FORMAT')
        cnt, = struct.unpack_from('<I', raw, pos)
        pos += 4
        require(cnt <= 100000, 'CAMPAIGN_RESLIST_FORMAT')
        rows = []
        for _ in range(cnt):
            require(pos < len(raw), 'CAMPAIGN_RESLIST_FORMAT')
            flag = raw[pos]
            pos += 1
            if flag == 0:
                name = None
            else:
                require(flag == 1, 'CAMPAIGN_RESLIST_FORMAT')
                end = raw.index(0, pos)
                name = bytes(raw[pos:end]).decode('ascii')
                pos = end + 1
            require(pos + 8 <= len(raw), 'CAMPAIGN_RESLIST_FORMAT')
            param, flags = struct.unpack_from('<II', raw, pos)
            pos += 8
            rows.append((name, param, flags))
        result[arr_name] = rows
    require(pos == len(raw), 'CAMPAIGN_RESLIST_TRAILING')
    return result


def encode_reslist(doc: dict[str, list[tuple[str | None, int, int]]]) -> bytes:
    out = bytearray()
    for arr_name in RESLIST_ARRAYS:
        rows = doc[arr_name]
        out.extend(struct.pack('<I', len(rows)))
        for name, param, flags in rows:
            if name is None:
                out.append(0)
            else:
                out.extend(b'\x01' + name.encode('ascii') + b'\x00')
            out.extend(struct.pack('<II', param, flags))
    return bytes(out)


def _check_guid(value: str, label: str, *, allow_zero: bool = False) -> str:
    require(isinstance(value, str) and bool(HEX32.fullmatch(value.lower())), f'CAMPAIGN_INVALID_GUID {label}')
    low = value.lower()
    require(allow_zero or low != ZERO, f'CAMPAIGN_ZERO_GUID {label}')
    return low


def _scenario_predicate(scenario_guid: str, mode_unlock: str | None = None) -> list[dict]:
    preds = [{'kind': 'FrostpunkCurrentScenarioCheckExpression', 'scenario': scenario_guid, 'negate': False}]
    if mode_unlock:
        preds.append({'kind': 'FrostpunkUnlockCheckExpression', 'unlock': mode_unlock, 'negate': False})
    return preds


def _not_scenario_predicate(scenario_guid: str, mode_unlock: str | None = None) -> dict:
    neg_scen = {'kind': 'FrostpunkCurrentScenarioCheckExpression', 'scenario': scenario_guid, 'negate': True}
    if not mode_unlock:
        return neg_scen
    return {
        'kind': 'BooleanOperationExpression',
        'operator': 1,
        'children': [
            neg_scen,
            {'kind': 'FrostpunkUnlockCheckExpression', 'unlock': mode_unlock, 'negate': True},
        ],
    }


def _switch_effect(conditions: list[dict], effects: list[dict], otherwise: list[dict] | None = None) -> dict:
    cases = [{'name': 'Yes', 'conditions': deepcopy(conditions), 'effects': deepcopy(effects)}]
    if otherwise is not None:
        cases.append({'name': 'Otherwise', 'conditions': [], 'effects': deepcopy(otherwise)})
    return {'kind': 'FrostpunkSwitchEffect', 'cases': cases}


def _convert_dds_to_ui_texture(dds: bytes) -> bytes:
    """Convertir un DDS DXT5 de una cara al contenedor .texture de FrostFramework si es necesario."""
    if not dds.startswith(b'DDS '):
        return dds
    require(len(dds) >= 144 and dds[84:88] == b'DXT5', 'CAMPAIGN_TEXTURE_DDS')
    height, width = struct.unpack_from('<II', dds, 12)
    pixels = dds[128:]
    expected = ((width + 3) // 4) * ((height + 3) // 4) * 16
    require(width > 0 and height > 0 and len(pixels) >= expected, 'CAMPAIGN_TEXTURE_SIZE')
    pixels = pixels[:expected]
    return struct.pack('<II4sI2HI', width, height, b'DXT5', 1, width, height, len(pixels)) + bytes(120) + pixels


def _template_file(value, content, owner):
    """Una ruta común o una variante binaria explícita por versión del juego."""
    if isinstance(value, dict):
        import mods
        require(value.keys() == frostconfig.TARGETS, f'CAMPAIGN_TEMPLATE_TARGETS {owner}')
        for path in value.values():
            require(isinstance(path, str) and mods.CAMPAIGN_ASSET.fullmatch(path)
                    and path.endswith('.bin') and path in content,
                    f'CAMPAIGN_TEMPLATE_VARIANT {owner}')
        value = value[frostconfig.active_target()]
    require(isinstance(value, str) and value in content, f'CAMPAIGN_UNDECLARED_ASSET {owner} {value}')
    return value


def _patch_cloned_template(
    raw: bytes,
    base_guid: str,
    new_guid: str,
    replace_guids: list[list[str]] | None = None,
    replace_strings: list[list[str]] | None = None,
) -> bytes:
    base_b = bytes.fromhex(base_guid)
    new_b = bytes.fromhex(new_guid)
    require(len(raw) >= 32 and raw[:16] == base_b, 'CAMPAIGN_TEMPLATE_BASE_GUID')
    body = bytearray(new_b + raw[16:])
    for pair in (replace_guids or ()):
        require(isinstance(pair, (list, tuple)) and len(pair) == 2, 'CAMPAIGN_TEMPLATE_PATCH')
        src_b = bytes.fromhex(_check_guid(pair[0], 'replaceGuid.src', allow_zero=True))
        dst_b = bytes.fromhex(_check_guid(pair[1], 'replaceGuid.dst', allow_zero=True))
        require(src_b in body, 'CAMPAIGN_TEMPLATE_GUID_NOT_FOUND')
        body = bytearray(bytes(body).replace(src_b, dst_b, 1))
    for pair in (replace_strings or ()):
        require(isinstance(pair, (list, tuple)) and len(pair) == 2
                and all(isinstance(s, str) and s.isascii() and '\0' not in s for s in pair),
                'CAMPAIGN_TEMPLATE_STRING_PATCH')
        src_s = b'\x01' + pair[0].encode('ascii') + b'\x00'
        dst_s = b'\x01' + pair[1].encode('ascii') + b'\x00'
        require(src_s in body, f'CAMPAIGN_TEMPLATE_STRING_NOT_FOUND {pair[0]}')
        body = bytearray(bytes(body).replace(src_s, dst_s))
    return bytes(body)


def _move_city_entities(city, moves):
    """Trasladar raíces y vértices peatonales del clon conservando ejes, enlaces y W."""
    by_id = {item['guid']: item for item in city['items']}
    moved = set()
    require(isinstance(moves, list) and len(moves) <= len(by_id), 'CAMPAIGN_CITY_MOVES')
    for move in moves:
        require(isinstance(move, dict) and set(move) == {'guid', 'bodySHA', 'xyz'},
                'CAMPAIGN_CITY_MOVE_SCHEMA')
        guid = _check_guid(move['guid'], 'city.entityMoves')
        item = by_id.get(guid)
        require(item and guid not in moved and len(item['body']) >= 107
                and api.sha(item['body']) == move['bodySHA'], 'CAMPAIGN_CITY_MOVE_TARGET')
        moved.add(guid)
        xyz = move['xyz']
        require(isinstance(xyz, list) and len(xyz) == 3 and
                all(type(v) in (float, int) and -10000 <= v <= 10000 for v in xyz),
                'CAMPAIGN_CITY_MOVE_COORDINATES')
        if item['kind'] == 2:
            graph = by_id.get(item['parent'])
            mesh = graph and by_id.get(graph['parent'])
            require(graph and graph['kind'] == 3 and mesh and mesh['kind'] == 1
                    and mesh['name'] in ('AGENT_MOVEMENT_BOUNDS', 'AGENT_VISIBILITY_BOUNDS')
                    and graph['layer'] == item['layer'] == mesh['layer']
                    and mesh['parent'] == mesh['body'][8:24].hex()
                    and xyz[1] == struct.unpack_from('<f', item['body'], 95)[0],
                    'CAMPAIGN_CITY_MOVE_AGENT_BOUNDS')
        else:
            require(item['kind'] in (1, 5, 1281) and item['parent'] == item['body'][8:24].hex(),
                    'CAMPAIGN_CITY_MOVE_TARGET')
        item['body'] = item['body'][:91] + struct.pack('<3f', *xyz) + item['body'][103:]


def _clone_city_terrain(framework, bus, owner, doc, city, reslist, folder, content, stock):
    """Aislar la familia de alturas y materiales de Builders para las dos nevadas."""
    import frostterrain
    from frost_ids import murmur2
    from frost_ui import TEXTURE_INDEX

    spec = doc['city']['terrain']
    targets = [it for it in city['items'] if it['name'] == 'SNOW_TERRAIN' and it['kind'] == 22]
    require(doc['city']['baseScene'] == '0d8ed6c5' and doc['city']['baseReslist'] == '1f35b360'
            and len(targets) == 1 and folder is not None and type(spec) is dict
            and spec.keys() == {'hm', 'hm_low', 'hm_stage1', 'hm_stage2'}, 'CAMPAIGN_TERRAIN_PROFILE')
    templates = [t for t in doc['templates'] if t['guid'] == targets[0]['template']]
    require(len(templates) == 1 and templates[0]['kind'] == 22
            and templates[0].get('baseTemplateId') == '9dcaec08'
            and templates[0].get('baseGuid') == 'feaa4d843236d38fbe4f7a4a01dd5bbd'
            and not {'file', 'replaceGuids', 'replaceStrings'}.intersection(templates[0]),
            'CAMPAIGN_TERRAIN_TEMPLATE')
    old = 'graphics/environment/snowpro/builders/stage0/snowterrainbuilders'
    new = templates[0]['vfsPath'].removesuffix('.binarytemplate')
    require(re.fullmatch(r'graphics/(?:[a-z0-9_]+/)*[a-z0-9_]+', new)
            and ('templates/' + new, 22, 0) in reslist['Templates'], 'CAMPAIGN_TERRAIN_PRELOAD')
    index, _ = _read_family_index(framework, 'textures-s3')
    require(api.sha(index) == TEXTURE_INDEX, 'CAMPAIGN_TERRAIN_INDEX')


    base_sha = b'2bf86f7c18967e022cc358f5bd8862e8963e04c1a37634b7b6b47246faacaccf'
    prefix = frostterrain.MAGIC + b'0d8ed6c5' + base_sha + b'H'
    changed = set()
    copied = 0
    updated = []
    for name, param, flags in reslist['Textures']:
        if not name or not name.startswith(old + '.'):
            updated.append((name, param, flags))
            continue
        suffix = name[len(old):]
        resource = suffix.removesuffix('.dds') + '.texture' if suffix.endswith('.dds') else suffix
        ident = murmur2((old + resource).encode('ascii'))
        data = _read_stock_member(framework, 'textures-s3', ident)
        stage = suffix[1:].removesuffix('.dds')
        if stage in spec:
            path = spec[stage]
            require(type(path) is str and path in content and path.startswith('Campaigns/Assets/'),
                    'CAMPAIGN_TERRAIN_ASSET')
            patch, record = api.read_verified(api.safe_path(folder, path), max_bytes=frostterrain.LIMIT)
            side = 1024 if stage == 'hm_low' else 4096
            require(record['sha256'] == content[path] and patch.startswith(prefix)
                    and struct.unpack_from('<4I2HI', data) == (side, side, 111, 1, side, side, 2 * side**2)
                    and len(data) == 144 + 2 * side**2, 'CAMPAIGN_TERRAIN_DELTA')
            data = bytearray(data)
            end, _ = frostterrain.apply_runs(data, patch, len(prefix), 'H', 0)
            require(end == len(patch), 'CAMPAIGN_TERRAIN_TRAILING')
            changed.add(stage)
        bus.register_new_member('textures-s3', new + resource, data, owner, stock_ids=stock)
        updated.append((new + suffix, param, flags))
        copied += 1
    require(changed == spec.keys() and copied == 38, 'CAMPAIGN_TERRAIN_INCOMPLETE')
    reslist['Textures'] = sorted(updated, key=lambda row: row[0] or '')


def _validate_group(gid, label):
    require(isinstance(gid, str) and bool(GROUP_ID_RE.fullmatch(gid)) and gid != 'main',
            'CAMPAIGN_GROUP_ID')
    require(isinstance(label, str) and label.isprintable() and label.strip()
            and len(label.encode('utf-8')) <= 63 and label.strip().lower() != 'principales',
            'CAMPAIGN_GROUP_LABEL')


def _register_assets(framework, bus, owner, doc, pkg_folder, pkg_content, stock_cache, load_stock):
    cat_additions: list[tuple[str, str]] = []
    cat_kinds: dict[str, int] = {}
    cat_folders: dict[str, str] = {}
    tpl_stock = _stock_ids_for(framework, 'templates', stock_cache)

    for tpl_item in doc.get('templates', ()):
        require(isinstance(tpl_item, dict), f'CAMPAIGN_TEMPLATE_SCHEMA {owner}')
        t_guid = _check_guid(tpl_item.get('guid'), f'{owner}:template.guid')
        t_name = tpl_item.get('name')
        t_kind = tpl_item.get('kind')
        t_folder = tpl_item.get('folder', 'templates/Graphics')
        t_vfs = tpl_item.get('vfsPath')
        require(isinstance(t_name, str) and bool(t_name) and t_name.isascii() and '\0' not in t_name
                and type(t_kind) is int and 0 < t_kind <= 65535
                and isinstance(t_folder, str) and bool(t_folder) and t_folder.isascii()
                and isinstance(t_vfs, str) and t_vfs.endswith('.binarytemplate') and t_vfs.isascii(),
                f'CAMPAIGN_TEMPLATE_META {owner}')
        if 'file' in tpl_item:
            require(pkg_folder is not None, f'CAMPAIGN_UNDECLARED_ASSET {owner}')
            rel_asset = _template_file(tpl_item['file'], pkg_content, owner)
            t_raw, t_rec = api.read_verified(api.safe_path(pkg_folder, rel_asset), max_bytes=gp.LIMIT)
            require(t_rec['sha256'] == pkg_content[rel_asset], f'CAMPAIGN_ASSET_CHANGED {rel_asset}')
            require(len(t_raw) >= 16 and bytes(t_raw[:16]).hex() == t_guid,
                    f'CAMPAIGN_TEMPLATE_GUID_MISMATCH {t_name}')
        else:
            base_tid_str = tpl_item.get('baseTemplateId')
            require(isinstance(base_tid_str, str) and bool(HEX8.fullmatch(base_tid_str)),
                    f'CAMPAIGN_TEMPLATE_BASE_ID {t_name}')
            base_guid = _check_guid(tpl_item.get('baseGuid'), f'{owner}:{t_name}.baseGuid')
            donor_raw = bus.get_base_member('templates', int(base_tid_str, 16), load_stock)
            t_raw = _patch_cloned_template(
                donor_raw,
                base_guid,
                t_guid,
                tpl_item.get('replaceGuids'),
                tpl_item.get('replaceStrings'),
            )
        bus.register_new_member('templates', t_vfs, t_raw, owner, stock_ids=tpl_stock)
        cat_additions.append((t_guid, t_name))
        cat_kinds[t_guid] = t_kind
        cat_folders[t_guid] = t_folder

    if cat_additions:
        bus.merge_template_catalog(
            cat_additions,
            cat_kinds,
            owner,
            load_stock,
            folders=cat_folders,
        )


    if not doc.get("textures"):
        return
    tex_stock = _stock_ids_for(framework, 'textures-s3', stock_cache)
    for tex_item in doc.get('textures', ()):
        require(isinstance(tex_item, dict), f'CAMPAIGN_TEXTURE_SCHEMA {owner}')
        tex_vfs = tex_item.get('vfsPath')
        rel_file = tex_item.get('file')
        require(isinstance(tex_vfs, str) and tex_vfs.endswith('.texture') and tex_vfs.isascii()
                and isinstance(rel_file, str) and pkg_folder is not None and rel_file in pkg_content,
                f'CAMPAIGN_TEXTURE_META {owner}')
        raw_tex, rec_tex = api.read_verified(api.safe_path(pkg_folder, rel_file), max_bytes=16 * 1024 * 1024)
        require(rec_tex['sha256'] == pkg_content[rel_file], f'CAMPAIGN_ASSET_CHANGED {rel_file}')
        tex_body = _convert_dds_to_ui_texture(raw_tex)
        bus.register_new_member('textures-s3', tex_vfs, tex_body, owner, stock_ids=tex_stock)

def validate_selector(recipe):
    """Un mod elige su panel y su consulta. No se ejecutan scripts de terceros al arrancar."""
    required = {'schema', 'createPanel', 'registerCampaigns'}
    require(isinstance(recipe, dict) and required <= recipe.keys() <= required | {'localization', 'templates', 'textures'}
            and recipe['schema'] == 'FrostScenarioSelector/1', 'SELECTOR_SCHEMA')
    import mods
    for field, suffix, keys in (
            ('templates', '.bin', {'file', 'name', 'guid', 'kind', 'folder', 'vfsPath'}),
            ('textures', '.dds', {'file', 'vfsPath'})):
        rows = recipe.get(field, [])
        require(isinstance(rows, list) and len(rows) <= 32, 'SELECTOR_ASSETS')
        for row in rows:
            require(isinstance(row, dict) and row.keys() == keys
                    and isinstance(row['file'], str) and mods.SELECTOR_ASSET.fullmatch(row['file'])
                    and row['file'].endswith(suffix) and isinstance(row['vfsPath'], str),
                    'SELECTOR_ASSET')
            if field == 'templates':
                require(row['kind'] == 7 and isinstance(row['name'], str)
                        and re.fullmatch(r'[A-Za-z0-9_]{1,96}', row['name'])
                        and isinstance(row['folder'], str)
                        and re.fullmatch(r'templates/Graphics/[A-Za-z0-9_]+', row['folder'])
                        and row['vfsPath'] == (row['folder'][10:] + '/' + row['name']).lower() + '.binarytemplate',
                        'SELECTOR_GRAPHIC')
            else:
                require(re.fullmatch(r'ui/[a-z0-9_]+/[a-z0-9_]+\.texture', row['vfsPath']),
                        'SELECTOR_TEXTURE')
    languages = recipe.get('localization', {})
    require(isinstance(languages, dict), 'SELECTOR_LOCALIZATION')
    for code, labels in languages.items():
        require(isinstance(code, str) and HEX8.fullmatch(code) and isinstance(labels, dict)
                and labels, 'SELECTOR_LANGUAGE')
        for key, text in labels.items():
            require(isinstance(key, str) and key.strip() and isinstance(text, str)
                    and text.strip(), 'SELECTOR_TEXT')
    panel = recipe['createPanel']
    require(isinstance(panel, dict) and set(panel) == {'id','label','emptyText'}, 'SELECTOR_PANEL')
    _validate_group(panel['id'], panel['label'])
    text = panel['emptyText']
    require(isinstance(text, str) and text.isprintable() and text.strip()
            and len(text.encode('utf-8')) <= 120, 'SELECTOR_EMPTY_TEXT')
    query = recipe['registerCampaigns']
    require(isinstance(query, dict) and set(query) == {'source','match'} and
            isinstance(query['source'], str) and re.fullmatch(r'[A-Za-z][A-Za-z0-9_-]{0,63}',query['source']),
            'SELECTOR_SOURCE')
    match = query['match']
    require(isinstance(match, dict) and match.get('schema') == SCHEMA
            and set(match) <= {'schema','id','scenario.enabled','scenario.main','scenario.baseScenario','scenario.name'},
            'SELECTOR_MATCH')
    for key, value in match.items():
        if key in ('scenario.enabled','scenario.main'):
            require(type(value) is bool, 'SELECTOR_MATCH')
        else:
            require(isinstance(value, str) and 0 < len(value) <= 64, 'SELECTOR_MATCH')


def register_hosts(composer, hosts, *, framework=None, packages=()):
    """Crear los paneles del mod aunque la consulta no encuentre destinos."""
    def load_stock(family, ident):
        return _read_stock_member(framework, family, ident)

    providers = {folder.name: (folder, content) for folder, _, content in packages}
    stock_cache = {}
    for owner, recipe in hosts.items():
        if recipe.get('templates') or recipe.get('textures'):
            require(framework is not None and owner in providers, 'SELECTOR_ASSET_PROVIDER')
            folder, content = providers[owner]
            _register_assets(framework, composer, owner, recipe, folder, content, stock_cache, load_stock)

        for code, labels in recipe.get('localization', {}).items():
            require(framework is not None, 'SELECTOR_FRAMEWORK')
            lid = int(code, 16)
            current = composer.get_member('localizations', lid, load_stock)
            existing = {key for _, key, _ in sc._parse_lang(current)}
            require(all(key.encode('utf-8') not in existing for key in labels),
                    'SELECTOR_TEXT_CONFLICT ' + owner)
            composer.merge_lang(lid, labels, owner, load_stock, additions=labels.keys())
        group = recipe['createPanel']
        composer.claim('campaign:scenario_group', group['id'], owner)
        composer.ui_requests.setdefault('scenario_groups', []).append(dict(
            id=group['id'], label=group['label'].strip(), emptyText=group['emptyText'],
            provider=owner, exclusive=False, scenarios=[], owners=[owner]))
    composer.ui_requests['campaign_hosts'] = hosts


def _scenario_header(doc, owner):
    mod_id = doc.get('id')
    require(isinstance(mod_id, str) and MOD_ID_RE.fullmatch(mod_id) and mod_id == owner.lower(),
            f'CAMPAIGN_OWNER {owner}')
    scenario = doc.get('scenario')
    require(isinstance(scenario, dict), f'CAMPAIGN_SCENARIO_SCHEMA {owner}')
    guid = _check_guid(scenario.get('id'), f'{owner}:scenario.id')
    name = scenario.get('name')
    require(isinstance(name, str) and 0 < len(name) <= 64 and name.isascii(),
            f'CAMPAIGN_SCENARIO_NAME {owner}')
    for key, limit in (('displayName', 120), ('description', 2048)):
        value = scenario.get(key)
        require(isinstance(value, str) and 0 < len(value.strip()) <= limit, f'CAMPAIGN_SCENARIO_TEXT {owner}')
    return guid


def validate_hosted_campaign(doc, owner, match=None):
    """El hijo aporta su ficha y su partida. Solo el padre declara el selector."""
    require(isinstance(doc, dict) and doc.get('schema') == SCHEMA, f'CAMPAIGN_SCHEMA {owner}')
    require('nativeSelector' not in doc and 'group' not in doc, f'CAMPAIGN_HOST_SELECTOR {owner}')
    guid = _scenario_header(doc, owner)
    scenario = doc['scenario']
    fields = scenario.get('fields', {})
    require(scenario.get('enabled', True) is True and scenario.get('main', False) is False
            and isinstance(fields, dict) and not {'main', 'enabled'} & fields.keys(),
            f'CAMPAIGN_HOST_SCENARIO {owner}')
    for key, expected in (match or {}).items():
        if key.startswith('scenario.'):
            actual = scenario.get(key.split('.')[1], {'scenario.enabled': True, 'scenario.main': False}.get(key))
        else:
            actual = doc.get(key)
        require(actual == expected, f'CAMPAIGN_NOT_SELECTED {owner}')
    if 'titleFrames' in scenario:
        frames = scenario['titleFrames']
        require(isinstance(frames, list) and 1 <= len(frames) <= 32, 'CAMPAIGN_TITLE_FRAMES')
        for frame in frames:
            require(isinstance(frame, dict) and set(frame) == {'text', 'duration'}
                    and isinstance(frame['text'], str) and frame['text'].isprintable()
                    and 0 < len(frame['text'].encode('utf-8')) <= 127
                    and type(frame['duration']) in (int, float) and 0.06 <= frame['duration'] <= 60,
                    'CAMPAIGN_TITLE_FRAME')
    return guid


def _enqueue_scenario_group(composer: sc.SessionComposer, group_spec: dict, scenario_guid: str, owner: str,
                            *, provider=None) -> dict:
    require(isinstance(group_spec, dict) and {'id', 'label'} <= set(group_spec) <= {'id', 'label', 'exclusive'},
            'CAMPAIGN_GROUP_SCHEMA')
    gid = group_spec['id']
    label = group_spec['label']
    exclusive = group_spec.get('exclusive', False)
    _validate_group(gid, label)
    require(type(exclusive) is bool, 'CAMPAIGN_GROUP_EXCLUSIVE')
    clean_label = label.strip()

    queue = composer.ui_requests.setdefault('scenario_groups', [])
    existing = next((g for g in queue if g['id'] == gid), None)
    if existing is None:
        composer.claim('campaign:scenario_group', gid, owner)
        entry = {
            'id': gid,
            'label': clean_label,
            'exclusive': exclusive,
            'scenarios': [scenario_guid],
            'owners': [owner],
        }
        queue.append(entry)
        return entry


    if (existing.get('provider') != provider or existing['label'] != clean_label or existing['exclusive']
            or exclusive or scenario_guid in existing['scenarios']):
        composer.claim('campaign:scenario_group', gid, owner)
    composer.claim('campaign:scenario_group', f'{gid}:{scenario_guid}', owner)
    existing['scenarios'].append(scenario_guid)
    if owner not in existing['owners']:
        existing['owners'].append(owner)
    return existing


def ensure_frost162(framework: Path, composer: sc.SessionComposer):
    """Comprobar el origen 1.6.2 antes de componer las campañas de la sesión."""
    if api.platform_io:


        profile = getattr(api.platform_io, 'current', None)
        require(profile and api.platform_io.current_home == framework
                and profile[0].get(0xdd232be3, b'')[:12] == struct.pack('<3I', 1, 6, 2),
                'CAMPAIGN_WINDOWS_PROFILE')
        return None
    layer = None
    report = composer.base_update_report
    if not report and not composer.base_updates:
        layer = frostupdates.load(framework, '1.6.1')
        report = layer[2]
    require(sc.is_frost162_report(report), 'CAMPAIGN_REQUIRES_FROST162')
    if layer is not None:
        frostupdates.register_in_composer(composer, layer)
    return layer


def _install_mode_unlock(bus, load_stock, owner, guid, name, starting):
    """Registrar el símbolo en UnlocksConfig antes de enlazarlo desde el escenario."""
    import tree_tables as codec
    require(guid and isinstance(name, str) and 0 < len(name) <= 96, 'CAMPAIGN_MODE_NAME')
    ident = 0x75c34e75
    raw = bus.get_member('common', ident, load_stock)
    reader = codec.Reader(raw)
    known = set()
    for _ in reader.count(65534):
        require(reader.take(1) == b'\1' and reader.string(), 'CAMPAIGN_UNLOCK_ENTRY')
        known.add(reader.take(16).hex())
        reader.string()
    reader.end()
    require(guid not in known and set(starting) <= known, 'CAMPAIGN_UNLOCK_REFERENCE')
    bus.claim('ast:common/75c34e75', guid, owner)
    row = b'\1' + codec.string(name) + codec.ident(guid) + codec.string(None)
    result = codec.u(int.from_bytes(raw[:4], 'little') + 1) + raw[4:] + row
    bus.put_member('common', ident, result, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC',
                   based_on_update=bus.is_updated_input('common', ident, raw))


def _phase_tabs(tabs, scenario, spec):
    """El cambio se persiste mediante el desbloqueo del escenario, incluso al recargar."""
    transition = _check_guid(spec['transitionUnlock'], 'technology.transitionUnlock')
    initial = set(spec['constructionTabs'])
    winter = set(spec['winterTabs'])
    hidden = set(spec.get('excludedTabs', ()))
    require(initial and winter and not initial & winter and not hidden & (initial | winter) and
            initial | winter | hidden <= {row['name'] for row in tabs}, 'CAMPAIGN_TAB_PHASE')
    def expr(op, *children):
        return dict(kind='BooleanOperationExpression', op=op, children=list(children))
    site = dict(kind='FrostpunkCurrentScenarioCheckExpression', id=scenario, flag=0)
    for tab in tabs:
        name = tab['name']
        if name in hidden:
            tab['expressions'] = [expr(0, dict(site, flag=1), *tab['expressions'])]
            continue
        if name not in initial | winter:
            continue
        outside = dict(site, flag=1)
        if tab['expressions']:
            outside = expr(0, outside, *tab['expressions'])
        phase = dict(kind='FrostpunkUnlockCheckExpression', id=transition, flag=int(name in initial))
        tab['expressions'] = [expr(1, outside, expr(0, site, phase))]


def _world_variations(source, spec, owner):


    require(len(source) == len(spec), f'CAMPAIGN_WORLDMAP_VARIATION_COUNT {owner}')
    stock_names = {name.lower() for name in source}
    require(len(stock_names) == len(source), f'CAMPAIGN_WORLDMAP_AMBIGUOUS_SOURCE {owner}')
    if isinstance(spec, dict):
        require(set(spec) == set(source), f'CAMPAIGN_WORLDMAP_VARIATION_KEYS {owner}')
        spec = [spec[name] for name in source]
    replacements = {}
    used_ids = set()
    for original, item in zip(source, spec):
        require(isinstance(item, dict), f'CAMPAIGN_WORLDMAP_VARIATION {owner}')
        guid = _check_guid(item.get('id'), f'{owner}:worldmap.variation.id')
        require(guid not in used_ids, f'CAMPAIGN_DUPLICATE_VARIATION_ID {guid}')
        name = item.get('name')
        require(isinstance(name, str) and 0 < len(name) <= 64 and name.isascii()
                and name.lower() not in stock_names, f'CAMPAIGN_DUPLICATE_VARIATION_NAME {name}')
        used_ids.add(guid)
        stock_names.add(name.lower())
        replacements[original] = name, guid
    return replacements


def _bind_world_variations(active, replacements, table, owner):


    names = [entry['name'] for entry in active]
    require(len(set(names)) == len(names) and set(names) <= replacements.keys(),
            f'CAMPAIGN_WORLDMAP_ACTIVE_VARIATION {owner}')
    for entry in active:
        name, guid = replacements[entry['name']]
        entry.update(name=name, id=guid)
        if table is not None:
            entry['tables'] = [table]


def apply(
    framework: Path,
    members_fn,
    payload: dict,
    campaign_entries: list[tuple[str, str, object, str]],
    *,
    composer: sc.SessionComposer | None = None,
    packages: list | tuple = (),
) -> list[dict]:
    """Componer una lista ordenada de campañas FrostCampaign/1 sobre SessionComposer."""
    del members_fn
    if not campaign_entries:
        return []
    bus = composer if composer is not None else sc.SessionComposer(payload=payload)

    pkg_by_name = {folder.name: (folder, spec, content) for folder, spec, content in packages}
    stock_cache: dict[str, frozenset[int]] = {}
    parsed_docs = []
    reports = []

    for owner, rel_key, path, digest in campaign_entries:
        raw, info = api.read_verified(path, max_bytes=MAX_CAMPAIGN_BYTES)
        require(info['sha256'] == digest, f'CAMPAIGN_CHANGED {owner} {rel_key}')
        doc = api.parse_json(raw)
        require(isinstance(doc, dict) and isinstance(doc.get('schema'), str), f'CAMPAIGN_SCHEMA {owner}')
        if doc['schema'] == 'FrostTrees/1':

            reports.append({'mod': owner, 'path': rel_key, 'sha256': digest})
            continue
        require(doc['schema'] == SCHEMA, f'CAMPAIGN_SCHEMA {owner}')
        if api.platform_io:
            package = pkg_by_name.get(owner)
            require(not doc.get('nativeSelector') and
                    not (package and {'Native/mod.dylib', 'Native/Mod.m'}.intersection(package[2])),
                    f'CAMPAIGN_MAC_NATIVE {owner}')
        parsed_docs.append((owner, rel_key, digest, doc))

    if not parsed_docs:
        return reports

    ensure_frost162(framework, bus)
    codecs = _load_codecs()

    def load_stock(fam: str, ident: int) -> bytes:
        return _read_stock_member(framework, fam, ident)

    for owner, rel_key, digest, doc in parsed_docs:
        pkg_tuple = pkg_by_name.get(owner)
        pkg_folder = pkg_tuple[0] if pkg_tuple else None
        pkg_content = pkg_tuple[2] if pkg_tuple else {}


        hosts = bus.ui_requests.get('campaign_hosts', {})
        parents = [d['id'] for d in pkg_tuple[1].get('dependencies', ()) if d['id'] in hosts] if pkg_tuple else []
        require(len(parents) <= 1, f'CAMPAIGN_MULTIPLE_HOSTS {owner}')
        provider = parents[0] if parents else None
        if provider:
            recipe = hosts[provider]
            scenario_guid = validate_hosted_campaign(doc, owner, recipe['registerCampaigns']['match'])
            group = {k: recipe['createPanel'][k] for k in ('id', 'label')}
        else:
            scenario_guid = _scenario_header(doc, owner)
            group = doc.get('group')
        bus.claim('campaign:scenario', scenario_guid, owner)
        scen_spec = doc['scenario']
        scen_name = scen_spec['name']
        display_name = scen_spec['displayName']
        description = scen_spec['description']

        mode_unlock = scen_spec.get('modeUnlock')
        if mode_unlock is not None:
            mode_unlock = _check_guid(mode_unlock, f'{owner}:scenario.modeUnlock')
            bus.claim('campaign:symbol', f'unlock:{mode_unlock}', owner)

        if doc.get('nativeSelector'):
            require('Native/mod.dylib' in pkg_content, 'CAMPAIGN_NATIVE_SELECTOR')
            bus.ui_requests['native_selector'] = scenario_guid
        group_entry = _enqueue_scenario_group(bus, group, scenario_guid, owner, provider=provider)
        if parents and 'titleFrames' in scen_spec:
            group_entry['titleFrames'] = scen_spec['titleFrames']
        scen_pred = _scenario_predicate(scenario_guid, mode_unlock)
        not_scen_pred = _not_scenario_predicate(scenario_guid, mode_unlock)

        campaign_langs: dict[int, dict[bytes, str]] = {}

        def add_text_both(key_str: str, text_val: str) -> None:
            bkey = key_str.encode('utf-8')
            for lid in (0x93d6426a, 0x781880b4):
                campaign_langs.setdefault(lid, {})[bkey] = text_val


        _register_assets(framework, bus, owner, doc, pkg_folder, pkg_content, stock_cache, load_stock)


        city_spec = doc.get('city')
        require(isinstance(city_spec, dict), f'CAMPAIGN_CITY_SCHEMA {owner}')
        city_guid = _check_guid(city_spec.get('id'), f'{owner}:city.id')
        city_name = city_spec.get('name')
        city_scene_name = city_spec.get('sceneName')
        city_vfs_prefix = city_spec.get('vfsPrefix')
        base_city_scene = city_spec.get('baseScene')
        base_city_gi = city_spec.get('baseGi')
        base_city_opt = city_spec.get('baseOpt')
        base_city_rl = city_spec.get('baseReslist')
        require(isinstance(city_name, str) and 0 < len(city_name) <= 64 and city_name.isascii()
                and isinstance(city_scene_name, str) and 0 < len(city_scene_name) <= 128 and city_scene_name.isascii()
                and isinstance(city_vfs_prefix, str) and 0 < len(city_vfs_prefix) <= 128 and city_vfs_prefix.isascii()
                and all(isinstance(x, str) and bool(HEX8.fullmatch(x))
                        for x in (base_city_scene, base_city_gi, base_city_opt, base_city_rl)),
                f'CAMPAIGN_CITY_META {owner}')
        require(city_vfs_prefix.lower() == city_scene_name.lower(),
                f'CAMPAIGN_CITY_VFS_MISMATCH {owner}')

        bus.claim('world:city_id', city_guid, owner)
        bus.claim('world:city', city_scene_name.lower(), owner)

        scenes_stock = _stock_ids_for(framework, 'scenes', stock_cache)
        stock_city_raw = bus.get_base_member('scenes', int(base_city_scene, 16), load_stock)
        city_model = parse_binary_scene(stock_city_raw)
        require(encode_binary_scene(city_model) == stock_city_raw, f'CAMPAIGN_CITY_BASE_ROUNDTRIP {owner}')
        require(city_scene_name.lower() != city_model['name'].lower(),
                f'CAMPAIGN_DUPLICATE_SCENE_NAME {city_scene_name}')
        city_model['name'] = city_scene_name

        if 'entityMoves' in city_spec:
            _move_city_entities(city_model, city_spec['entityMoves'])

        for ov in city_spec.get('entityReplacements', ()):
            require(isinstance(ov, dict) and isinstance(ov.get('entityName'), str),
                    f'CAMPAIGN_CITY_REPLACEMENT {owner}')
            new_tpl_guid = _check_guid(ov.get('template'), f'{owner}:city.entityReplacements')
            matched = [it for it in city_model['items'] if it['name'] == ov['entityName']]
            require(len(matched) == 1, f"CAMPAIGN_CITY_ENTITY_NOT_FOUND {ov['entityName']}")
            matched[0]['template'] = new_tpl_guid

        city_out = encode_binary_scene(city_model)
        require(encode_binary_scene(parse_binary_scene(city_out)) == city_out, f'CAMPAIGN_CITY_ROUNDTRIP {owner}')

        rl_base_raw = bus.get_base_member('scenes', int(base_city_rl, 16), load_stock)
        rl_doc = parse_reslist(rl_base_raw)
        require(encode_reslist(rl_doc) == rl_base_raw, f'CAMPAIGN_RESLIST_BASE_ROUNDTRIP {owner}')
        if city_spec.get('reslistCopies') or city_spec.get('reslistFromDonor'):
            known_tpl = {name: (name, param, flags) for name, param, flags in rl_doc['Templates'] if name is not None}
            donor_rl_hex = city_spec.get('donorReslist')
            donor_map = {}
            if donor_rl_hex is not None:
                require(isinstance(donor_rl_hex, str) and bool(HEX8.fullmatch(donor_rl_hex)),
                        f'CAMPAIGN_DONOR_RESLIST {owner}')
                donor_rl_doc = parse_reslist(bus.get_base_member('scenes', int(donor_rl_hex, 16), load_stock))
                donor_map = {n: (n, p, f) for n, p, f in donor_rl_doc['Templates'] if n is not None}
            for dpath in city_spec.get('reslistFromDonor', ()):
                require(isinstance(dpath, str) and dpath in donor_map, f'CAMPAIGN_RESLIST_DONOR_MISSING {dpath}')
                if dpath not in known_tpl:
                    known_tpl[dpath] = donor_map[dpath]
            for cp_spec in city_spec.get('reslistCopies', ()):
                src_p = cp_spec.get('from')
                dst_p = cp_spec.get('to')
                require(isinstance(src_p, str) and src_p in known_tpl
                        and isinstance(dst_p, str) and dst_p.isascii() and '\0' not in dst_p,
                        f'CAMPAIGN_RESLIST_COPY {owner}')
                _, param, flags = known_tpl[src_p]
                known_tpl[dst_p] = (dst_p, param, flags)
            rl_doc['Templates'] = [known_tpl[k] for k in sorted(known_tpl)]
        if 'terrain' in city_spec:
            tex_stock = _stock_ids_for(framework, 'textures-s3', stock_cache)
            _clone_city_terrain(framework, bus, owner, doc, city_model, rl_doc, pkg_folder, pkg_content, tex_stock)
        city_rl_out = encode_reslist(rl_doc)
        require(encode_reslist(parse_reslist(city_rl_out)) == city_rl_out, f'CAMPAIGN_RESLIST_ROUNDTRIP {owner}')

        city_gi_raw = bus.get_base_member('scenes', int(base_city_gi, 16), load_stock)
        city_opt_raw = bus.get_base_member('scenes', int(base_city_opt, 16), load_stock)
        bus.register_new_member('scenes', f'{city_vfs_prefix}.binaryscene', city_out, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{city_vfs_prefix}.gi', city_gi_raw, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{city_vfs_prefix}.opt', city_opt_raw, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{city_vfs_prefix}.reslist', city_rl_out, owner, stock_ids=scenes_stock)


        wm_spec = doc.get('worldmap')
        require(isinstance(wm_spec, dict), f'CAMPAIGN_WORLDMAP_SCHEMA {owner}')
        wm_guid = _check_guid(wm_spec.get('id'), f'{owner}:worldmap.id')
        wm_name = wm_spec.get('name')
        wm_scene_name = wm_spec.get('sceneName')
        wm_vfs_prefix = wm_spec.get('vfsPrefix')
        base_wm_scene = wm_spec.get('baseScene')
        base_wm_gi = wm_spec.get('baseGi')
        base_wm_opt = wm_spec.get('baseOpt')
        base_wm_rl = wm_spec.get('baseReslist')
        wm_variations_spec = wm_spec.get('variations')
        require(isinstance(wm_name, str) and 0 < len(wm_name) <= 64 and wm_name.isascii()
                and isinstance(wm_scene_name, str) and 0 < len(wm_scene_name) <= 128 and wm_scene_name.isascii()
                and isinstance(wm_vfs_prefix, str) and 0 < len(wm_vfs_prefix) <= 128 and wm_vfs_prefix.isascii()
                and all(isinstance(x, str) and bool(HEX8.fullmatch(x))
                        for x in (base_wm_scene, base_wm_gi, base_wm_opt, base_wm_rl))
                and isinstance(wm_variations_spec, (list, dict)) and bool(wm_variations_spec),
                f'CAMPAIGN_WORLDMAP_META {owner}')
        require(wm_vfs_prefix.lower() == wm_scene_name.lower(), f'CAMPAIGN_WORLDMAP_VFS_MISMATCH {owner}')

        bus.claim('world:worldmap_scene', wm_scene_name.lower(), owner)

        stock_wm_raw = bus.get_base_member('scenes', int(base_wm_scene, 16), load_stock)
        wm_model = parse_binary_scene(stock_wm_raw)
        require(encode_binary_scene(wm_model) == stock_wm_raw, f'CAMPAIGN_WORLDMAP_BASE_ROUNDTRIP {owner}')
        require(wm_scene_name.lower() != wm_model['name'].lower(),
                f'CAMPAIGN_DUPLICATE_SCENE_NAME {wm_scene_name}')
        replacements = _world_variations(wm_model['variations'], wm_variations_spec, owner)
        for v_name, _ in replacements.values():
            bus.claim('world:worldmap_scene', f'variation:{v_name.lower()}', owner)

        wm_model['name'] = wm_scene_name
        wm_model['variations'] = [name for name, _ in replacements.values()]

        rand_spec = wm_spec.get('randomization')
        if rand_spec is not None:
            require(isinstance(rand_spec, dict), f'CAMPAIGN_RANDOMIZATION_SCHEMA {owner}')
            points_by_num = {
                int(it['name'][-3:]): it
                for it in wm_model['items']
                if it['name'].startswith('DefaultRandomizationPoint_') and it['name'][-3:].isdigit()
            }
            for add_pt in rand_spec.get('addedPoints', ()):
                pt_num = add_pt['number']
                donor_num = add_pt['donor']
                require(type(pt_num) is int and pt_num not in points_by_num and donor_num in points_by_num,
                        f'CAMPAIGN_WORLDMAP_ADD_POINT {owner}')
                cloned_item = deepcopy(points_by_num[donor_num])
                cloned_item['name'] = f'DefaultRandomizationPoint_{pt_num:03d}'
                cloned_item['guid'] = _check_guid(add_pt['guid'], f'{owner}:addedPoint.guid')
                cloned_item['layer'] = int(add_pt['layer'])
                pt_body = parse_randomization_point_body(cloned_item['body'])
                require(encode_randomization_point_body(pt_body) == cloned_item['body'],
                        f'CAMPAIGN_WORLDMAP_POINT_ROUNDTRIP {owner}')
                pt_body['pos'] = [float(add_pt['x']), 0.0, float(add_pt['z']), 1.0]
                pt_body['random_id'] = int(add_pt.get('randomId', 32300 + pt_num))
                pt_body['comp_guid'] = _check_guid(add_pt['slotGuid'], f'{owner}:addedPoint.slotGuid')
                cloned_item['body'] = encode_randomization_point_body(pt_body)
                wm_model['items'].append(cloned_item)
                points_by_num[pt_num] = cloned_item

            for variant in rand_spec.get('variants', ()):
                require(isinstance(variant, dict) and isinstance(variant.get('slots'), list) and variant['slots'],
                        f'CAMPAIGN_WORLDMAP_VARIANT {owner}')
                variant_targets = set()
                variant_nums = set()
                anchor_layer = None
                for slot in variant['slots']:
                    pt_num = slot['point']
                    require(pt_num in points_by_num, f'CAMPAIGN_WORLDMAP_SLOT {pt_num}')
                    pt_item = points_by_num[pt_num]
                    if anchor_layer is None:
                        anchor_layer = pt_item['layer']
                    variant_nums.add(pt_num)
                    variant_targets.add(pt_item['name'])
                    pt_body = parse_randomization_point_body(pt_item['body'])
                    pt_body['required_tags'] = [_check_guid(t, 'slot.tag') for t in slot['tags']]
                    pt_body['initially_revealed'] = bool(slot.get('initiallyRevealed', False))
                    pt_body['reveals'] = [points_by_num[r_num]['name'] for r_num in slot.get('revealsPoints', ())]
                    pt_item['body'] = encode_randomization_point_body(pt_body)
                if variant.get('pruneLayerReveals', True) and anchor_layer is not None:
                    for num, pt_item in points_by_num.items():
                        if pt_item['layer'] != anchor_layer or num in variant_nums:
                            continue
                        pt_body = parse_randomization_point_body(pt_item['body'])
                        cleaned = [v for v in pt_body['reveals'] if v not in variant_targets]
                        if cleaned != pt_body['reveals']:
                            pt_body['reveals'] = cleaned
                            pt_item['body'] = encode_randomization_point_body(pt_body)

        wm_out = encode_binary_scene(wm_model)
        require(encode_binary_scene(parse_binary_scene(wm_out)) == wm_out, f'CAMPAIGN_WORLDMAP_ROUNDTRIP {owner}')
        wm_gi_raw = bus.get_base_member('scenes', int(base_wm_gi, 16), load_stock)
        wm_opt_raw = bus.get_base_member('scenes', int(base_wm_opt, 16), load_stock)
        wm_rl_raw = bus.get_base_member('scenes', int(base_wm_rl, 16), load_stock)
        bus.register_new_member('scenes', f'{wm_vfs_prefix}.binaryscene', wm_out, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{wm_vfs_prefix}.gi', wm_gi_raw, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{wm_vfs_prefix}.opt', wm_opt_raw, owner, stock_ids=scenes_stock)
        bus.register_new_member('scenes', f'{wm_vfs_prefix}.reslist', wm_rl_raw, owner, stock_ids=scenes_stock)


        sc_parse, sc_serialize = codecs['scenarios']
        sc_curr = bus.get_member('common', SCENARIOS_ID, load_stock)
        sc_doc = sc_parse(sc_curr)
        require(sc_serialize(sc_doc) == sc_curr, 'CAMPAIGN_SCENARIOS_BASE_ROUNDTRIP')

        base_scen_ref = scen_spec.get('baseScenario', 'BUILDERS')
        donor_scen = next(
            (s for s in sc_doc['scenarios'] if s['name'] == base_scen_ref or s['id'] == base_scen_ref),
            None,
        )
        require(donor_scen is not None, f'CAMPAIGN_UNKNOWN_BASE_SCENARIO {base_scen_ref}')
        require(all(s['id'] != scenario_guid and s['name'].lower() != scen_name.lower() for s in sc_doc['scenarios']),
                f'CAMPAIGN_DUPLICATE_SCENARIO {scen_name}')

        tech_parse, tech_encode = codecs['tech']
        tech_spec = doc.get('technology')
        tech_dirty = False
        tech_curr = bus.get_member('common', TECH_ID, load_stock)
        tech_doc = tech_parse(tech_curr)
        require(tech_encode(tech_doc) == tech_curr, 'CAMPAIGN_TECH_BASE_ROUNDTRIP')

        tech_setup_ids = list(donor_scen['technologies'])
        if tech_spec is not None:
            require(isinstance(tech_spec, dict), f'CAMPAIGN_TECH_SCHEMA {owner}')
            tech_set_guid = _check_guid(tech_spec.get('techSetId'), f'{owner}:technology.techSetId')
            tech_set_name = tech_spec.get('techSetName')
            setup_guid = _check_guid(tech_spec.get('setupId'), f'{owner}:technology.setupId')
            setup_name = tech_spec.get('setupName')
            require(isinstance(tech_set_name, str) and 0 < len(tech_set_name) <= 64
                    and isinstance(setup_name, str) and 0 < len(setup_name) <= 64,
                    f'CAMPAIGN_TECH_META {owner}')
            bus.claim('campaign:tech_set', tech_set_guid, owner)
            require(all(s['id'] != tech_set_guid for s in tech_doc['scenarios']),
                    f'CAMPAIGN_DUPLICATE_TECH_SET {tech_set_guid}')

            if tech_spec.get('prioritizeBuildersTabs'):
                if getattr(bus, '_tech_tabs_policy', None) != 'builders_first':
                    bus.claim('campaign:tech_tabs_order', 'global', owner)
                    bus._tech_tabs_policy = 'builders_first'

                gen_tab = next((tb for tb in tech_doc['tabs'] if tb['id'] == '40546df3d421bf903d466d9850b96c47'), None)
                if gen_tab is not None:
                    b_tabs = [tb for tb in tech_doc['tabs'] if tb['name'].startswith('Builders_') and tb['id'] != gen_tab['id']]
                    o_tabs = [tb for tb in tech_doc['tabs'] if not tb['name'].startswith('Builders_')]
                    reordered = [gen_tab, *b_tabs, *o_tabs]
                    if reordered != tech_doc['tabs']:
                        tech_doc['tabs'] = reordered
                        tech_dirty = True

            merged_ids: list[str] = []
            if 'phaseTabs' in tech_spec:
                _phase_tabs(tech_doc['tabs'], scenario_guid, tech_spec['phaseTabs'])
            for set_ref in tech_spec.get('mergeSets', ()):
                src_set = next(
                    (s for s in tech_doc['scenarios'] if s['name'] == set_ref or s['id'] == set_ref),
                    None,
                )
                require(src_set is not None, f'CAMPAIGN_UNKNOWN_TECH_SET {set_ref}')
                for tid in src_set['ids']:
                    if tid not in merged_ids:
                        merged_ids.append(tid)
            for tid in tech_spec.get('extraTechs', ()):
                tid_low = _check_guid(tid, f'{owner}:extraTech')
                if tid_low not in merged_ids:
                    merged_ids.append(tid_low)
            if not merged_ids:
                donor_ts_id = next(t for t in sc_doc['technologies'] if t['id'] == donor_scen['technologies'][0])['tech_set']
                merged_ids = list(next(s for s in tech_doc['scenarios'] if s['id'] == donor_ts_id)['ids'])

            tech_doc['scenarios'].append({'name': tech_set_name, 'id': tech_set_guid, 'ids': merged_ids})
            tech_dirty = True

            donor_tech_cfg = deepcopy(next(t for t in sc_doc['technologies'] if t['id'] == donor_scen['technologies'][0]))
            donor_tech_cfg.update(name=setup_name, id=setup_guid, tech_set=tech_set_guid)
            if 'starting' in tech_spec and tech_spec['starting'] is not None:
                donor_tech_cfg['starting'] = [_check_guid(x, 'tech.starting') for x in tech_spec['starting']]
            sc_doc['technologies'].append(donor_tech_cfg)
            tech_setup_ids = [setup_guid]


        donor_city = deepcopy(next(c for c in sc_doc['cities'] if c['id'] == donor_scen['cities'][0]))
        donor_city.update(name=city_name, id=city_guid, scene=city_scene_name)
        sc_doc['cities'].append(donor_city)


        donor_world = deepcopy(next(w for w in sc_doc['worlds'] if w['id'] == donor_scen['worlds'][0]))
        rand_table_id = None
        if rand_spec is not None and 'id' in rand_spec:
            rand_table_id = _check_guid(rand_spec['id'], f'{owner}:randomization.id')
            rand_name = rand_spec.get('name', wm_name)
            orig_rand_id = donor_world['variations'][0]['tables'][0]
            rand_entry = deepcopy(next(r for r in sc_doc['randomization'] if r['id'] == orig_rand_id))
            rand_entry.update(name=rand_name, id=rand_table_id)
            repl_map = {
                _check_guid(k, 'siteMap.src'): _check_guid(v, 'siteMap.dst')
                for k, v in (rand_spec.get('templateReplacements') or {}).items()
            }
            if repl_map:
                rand_entry['templates'] = [repl_map.get(g, g) for g in rand_entry['templates']]
            for extra_site in rand_spec.get('extraTemplates', ()):
                eg = _check_guid(extra_site, 'extraTemplates')
                if eg not in rand_entry['templates']:
                    rand_entry['templates'].append(eg)
            sc_doc['randomization'].append(rand_entry)

        donor_world.update(name=wm_name, id=wm_guid, scene=wm_scene_name)
        _bind_world_variations(donor_world['variations'], replacements, rand_table_id, owner)
        sc_doc['worlds'].append(donor_world)


        laws_setup_ids = list(donor_scen['laws'])
        if 'laws' in scen_spec and scen_spec['laws'] is not None:
            l_spec = scen_spec['laws']
            l_id = _check_guid(l_spec['id'], f'{owner}:scenario.laws.id')
            donor_laws = deepcopy(next(l for l in sc_doc['laws'] if l['id'] == donor_scen['laws'][0])) if donor_scen['laws'] else {
                'name': l_spec.get('name', scen_name), 'id': l_id, 'starting': [], 'locked': []
            }
            donor_laws.update(name=l_spec.get('name', scen_name), id=l_id)
            if 'locked' in l_spec and l_spec['locked'] is not None:
                donor_laws['locked'] = [_check_guid(g, 'laws.locked') for g in l_spec['locked']]
            if 'starting' in l_spec and l_spec['starting'] is not None:
                donor_laws['starting'] = [_check_guid(g, 'laws.starting') for g in l_spec['starting']]
            sc_doc['laws'].append(donor_laws)
            laws_setup_ids = [l_id]

        bldg_setup_ids = list(donor_scen['buildings'])
        if 'buildings' in scen_spec and scen_spec['buildings'] is not None:
            b_spec = scen_spec['buildings']
            b_id = _check_guid(b_spec['id'], f'{owner}:scenario.buildings.id')
            donor_bldg = deepcopy(next(b for b in sc_doc['buildings'] if b['id'] == donor_scen['buildings'][0]))
            donor_bldg.update(name=b_spec.get('name', scen_name), id=b_id)
            if 'locked' in b_spec and b_spec['locked'] is not None:
                donor_bldg['locked'] = [_check_guid(g, 'buildings.locked') for g in b_spec['locked']]
            elif 'unlockGuids' in b_spec:
                remove_set = {_check_guid(g, 'buildings.unlockGuids') for g in b_spec['unlockGuids']}
                donor_bldg['locked'] = [g for g in donor_bldg['locked'] if g not in remove_set]
            sc_doc['buildings'].append(donor_bldg)
            bldg_setup_ids = [b_id]

        unlock_setup_ids = list(donor_scen['unlocks'])
        if mode_unlock is not None:
            unlock_cfg_id = _check_guid(
                scen_spec.get('unlockSetupId') or uuid.uuid5(uuid.UUID(scenario_guid), 'unlocks').hex,
                f'{owner}:unlockSetupId',
            )
            unlock_cfg_name = scen_spec.get('unlockSetupName', f'Mode_{scen_name}')
            starting = [_check_guid(x, 'scenario.startingUnlocks') for x in scen_spec.get('startingUnlocks', ())]
            if 'modeUnlockName' in scen_spec:
                _install_mode_unlock(bus, load_stock, owner, mode_unlock, scen_spec['modeUnlockName'], starting)
            sc_doc['unlocks'].append({'name': unlock_cfg_name, 'id': unlock_cfg_id, 'starting': [mode_unlock, *starting]})
            unlock_setup_ids = [unlock_cfg_id]

        disp_key = f'Generated/ScenariosConfig/Scenarios/{scen_name}/DisplayName'
        desc_key = f'Generated/ScenariosConfig/Scenarios/{scen_name}/Description'
        add_text_both(disp_key, display_name)
        add_text_both(desc_key, description)

        new_scen = deepcopy(donor_scen)
        new_scen.update(
            name=scen_name,
            id=scenario_guid,
            enabled=bool(scen_spec.get('enabled', True)),
            main=bool(scen_spec.get('main', False)),
            cities=[city_guid],
            worlds=[wm_guid],
            technologies=tech_setup_ids,
            laws=laws_setup_ids,
            buildings=bldg_setup_ids,
            unlocks=unlock_setup_ids,
            display='@' + disp_key,
            description='@' + desc_key,
        )
        for fk, fv in (scen_spec.get('fields') or {}).items():
            require(fk not in {'id', 'name', 'cities', 'worlds', 'at', 'end'}, f'CAMPAIGN_SCENARIO_FIELD {fk}')
            new_scen[fk] = deepcopy(fv)
        sc_doc['scenarios'].append(new_scen)

        sc_out = sc_serialize(sc_doc)
        require(sc_serialize(sc_parse(sc_out)) == sc_out, f'CAMPAIGN_SCENARIOS_ROUNDTRIP {owner}')
        bus.put_member('common', SCENARIOS_ID, sc_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')


        eco_spec = doc.get('economy')
        if eco_spec is not None:
            require(isinstance(eco_spec, dict), f'CAMPAIGN_ECONOMY_SCHEMA {owner}')
            eco_parse, eco_serialize = codecs['economy']
            eco_curr = bus.get_member('common', ECONOMY_ID, load_stock)
            eco_doc = eco_parse(eco_curr)
            require(eco_serialize(eco_doc) == eco_curr, 'CAMPAIGN_ECONOMY_BASE_ROUNDTRIP')

            for sp in eco_spec.get('steamProfiles', ()):
                sp_guid = _check_guid(sp.get('id'), f'{owner}:steamProfile.id')
                sp_name = sp.get('name')
                copy_from = sp.get('copyFrom', 'OffBuilders')
                require(isinstance(sp_name, str) and 0 < len(sp_name) <= 64, f'CAMPAIGN_STEAM_NAME {owner}')
                bus.claim('campaign:steam_profile', sp_guid, owner)
                donor_steam = next((s for s in eco_doc['steam'] if s['name'] == copy_from or s['id'] == copy_from), None)
                require(donor_steam is not None, f'CAMPAIGN_STEAM_DONOR {copy_from}')

                scen_req = {
                    'kind': 'FrostpunkScenarioRequirement',
                    'error': ZERO,
                    'error_text': None,
                    'scenario': scenario_guid,
                    'negate': False,
                }
                not_scen_req = {
                    'kind': 'FrostpunkScenarioRequirement',
                    'error': ZERO,
                    'error_text': None,
                    'scenario': scenario_guid,
                    'negate': True,
                }
                if sp.get('excludeScenarioFromStandardLevels', True):
                    endless_unlock = _check_guid(
                        sp.get('endlessUnlock', '03f364605ff562bced4cd6e34ab0a9fb'),
                        'steam.endlessUnlock',
                    )
                    for steam_row in eco_doc['steam'][:4]:
                        steam_row['requirements'].append({
                            'kind': 'FrostpunkCompositeRequirement',
                            'error': ZERO,
                            'error_text': None,
                            'operator': 1,
                            'children': [
                                deepcopy(not_scen_req),
                                {'kind': 'FrostpunkUnlockRequirement', 'unlock': endless_unlock,
                                 'error': ZERO, 'error_text': None},
                            ],
                        })
                    for steam_row in eco_doc['steam'][4:6]:
                        steam_row['requirements'].append(deepcopy(not_scen_req))

                cloned_sp = deepcopy(donor_steam)
                cloned_sp.update(
                    name=sp_name,
                    id=sp_guid,
                    upkeep=float(sp.get('upkeep', 0.0)),
                    requirements=[scen_req],
                )
                if sp.get('excludeFromDonor'):
                    donor_steam['requirements'].append(deepcopy(not_scen_req))
                eco_doc['steam'].append(cloned_sp)

            eco_out = eco_serialize(eco_doc)
            require(eco_serialize(eco_parse(eco_out)) == eco_out, f'CAMPAIGN_ECONOMY_ROUNDTRIP {owner}')
            bus.put_member('common', ECONOMY_ID, eco_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')


        quest_hooks = doc.get('quests', ())
        if quest_hooks:
            q_parse, q_serialize = codecs['quests']
            q_curr = bus.get_member('common', QUESTS_ID, load_stock)
            q_doc = q_parse(q_curr)
            require(q_serialize(q_doc) == q_curr, 'CAMPAIGN_QUESTS_BASE_ROUNDTRIP')
            q_by_id = {q['id']: q for d in q_doc['directories'] for q in d['entries']}

            for qh in quest_hooks:
                require(isinstance(qh, dict), f'CAMPAIGN_QUEST_HOOK_SCHEMA {owner}')
                q_guid = _check_guid(qh.get('quest'), f'{owner}:quest')
                bus.claim('campaign:quest', f'{q_guid}:{scenario_guid}', owner)
                require(q_guid in q_by_id, f'CAMPAIGN_UNKNOWN_QUEST {q_guid}')
                q_entry = q_by_id[q_guid]

                target = qh.get('target') or {'section': 'success'}
                section = target.get('section', 'success')
                require(section in ('initial', 'success', 'failure'), f'CAMPAIGN_QUEST_SECTION {section}')
                local_q_lang: dict[bytes, str] = {}
                q_effects = frosttrees.localized(
                    deepcopy(qh['effects']),
                    '',
                    f'Generated/FrostCampaign/{owner}/quest/{q_guid}',
                    local_q_lang,
                )
                for bkey, tval in local_q_lang.items():
                    add_text_both(bkey.decode('utf-8'), tval)

                if 'caseIndex' in target:
                    eff_idx = int(target.get('effectIndex', 0))
                    case_idx = int(target['caseIndex'])
                    sw_node = q_entry[section][eff_idx]
                    require(sw_node.get('kind') == 'FrostpunkSwitchEffect', 'CAMPAIGN_QUEST_TARGET_SWITCH')
                    case_node = sw_node['cases'][case_idx]
                    if 'caseName' in target:
                        require(case_node.get('name') == target['caseName'], 'CAMPAIGN_QUEST_CASE_NAME')
                    case_node['effects'] = [_switch_effect(scen_pred, q_effects, case_node['effects'])]
                else:
                    q_entry[section] = [_switch_effect(scen_pred, q_effects, q_entry[section])]

            q_out = q_serialize(q_doc)
            require(q_serialize(q_parse(q_out)) == q_out, f'CAMPAIGN_QUESTS_ROUNDTRIP {owner}')
            bus.put_member('common', QUESTS_ID, q_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC',
                           based_on_update=bus.is_updated_input('common', QUESTS_ID, q_curr))


        tree_nodes = doc.get('trees', ())
        scen_hooks = doc.get('scenarioHooks', ())
        if tree_nodes or scen_hooks or tech_dirty:
            ev_parse, ev_serialize = codecs['events']
            dl_parse, dl_serialize = codecs['dilemmas']
            soc_parse, soc_serialize = codecs['society']
            mod_parse, _ = codecs['modifiers']
            eff_parse, _ = codecs['effects']

            need_events = any(x.get('type') == 'event' for x in (*tree_nodes, *scen_hooks))
            need_dilemmas = need_events or any(x.get('type') in ('dilemma', 'law') for x in (*tree_nodes, *scen_hooks))
            need_society = any(x.get('type') in ('law', 'category') for x in (*tree_nodes, *scen_hooks))
            need_tech = tech_dirty or any(x.get('type') in ('tech', 'tab') for x in (*tree_nodes, *scen_hooks))

            ev_doc = dl_doc = soc_doc = None
            if need_events:
                ev_curr = bus.get_member('common', EVENTS_ID, load_stock)
                ev_doc = ev_parse(ev_curr)
                require(ev_serialize(ev_doc) == ev_curr, 'CAMPAIGN_EVENTS_BASE_ROUNDTRIP')
            if need_dilemmas:
                dl_curr = bus.get_member('common', DILEMMAS_ID, load_stock)
                dl_doc = dl_parse(dl_curr)
                require(dl_serialize(dl_doc) == dl_curr, 'CAMPAIGN_DILEMMAS_BASE_ROUNDTRIP')
            if need_society:
                soc_curr = bus.get_member('common', SOCIETY_ID, load_stock)
                soc_doc = soc_parse(soc_curr)
                require(soc_serialize(soc_doc) == soc_curr, 'CAMPAIGN_SOCIETY_BASE_ROUNDTRIP')

            mod_ids = {m['id'] for m in mod_parse(bus.get_member('common', MODIFIERS_ID, load_stock))['entries']}
            eff_ids = {e['id'] for e in eff_parse(bus.get_member('common', EFFECTS_ID, load_stock))['effects']}

            groups = {}
            by_kind_id = {}
            if ev_doc is not None:
                groups['event'] = {e['id']: d['entries'] for d in ev_doc['directories'] for e in d['entries']}
                by_kind_id['event'] = {e['id']: e for d in ev_doc['directories'] for e in d['entries']}
            if dl_doc is not None:
                groups['dilemma'] = {e['id']: d['entries'] for d in dl_doc['directories'] for e in d['entries']}
                by_kind_id['dilemma'] = {e['id']: e for d in dl_doc['directories'] for e in d['entries']}
            if soc_doc is not None:
                groups['law'] = {e['id']: soc_doc['laws'] for e in soc_doc['laws']}
                by_kind_id['law'] = {e['id']: e for e in soc_doc['laws']}
                groups['category'] = {e['id']: soc_doc['categories'] for e in soc_doc['categories']}
                by_kind_id['category'] = {e['id']: e for e in soc_doc['categories']}
            if need_tech:
                groups['tech'] = {e['id']: tech_doc['entries'] for e in tech_doc['entries']}
                by_kind_id['tech'] = {e['id']: e for e in tech_doc['entries']}
                groups['tab'] = {e['id']: tech_doc['tabs'] for e in tech_doc['tabs']}
                by_kind_id['tab'] = {e['id']: e for e in tech_doc['tabs']}


            for tn in tree_nodes:
                require(isinstance(tn, dict) and 'copy' in tn and isinstance(tn.get('set'), dict),
                        f'CAMPAIGN_TREE_NODE_REQUIRES_COPY {owner}')
                kind = tn.get('type')
                require(kind in ('event', 'dilemma', 'law', 'tech', 'tab', 'category'),
                        f'CAMPAIGN_TREE_KIND {kind}')
                new_id = _check_guid(tn.get('id'), f'{owner}:tree.id')
                src_id = _check_guid(tn.get('copy'), f'{owner}:tree.copy')
                table_hex = frosttrees.TABLE[kind]
                bus.claim('campaign:tree_node', f'{kind}:{new_id}', owner)
                bus.claim(f'ast:common/{table_hex}', f'{new_id}.__copy__', owner)
                require(src_id in groups[kind] and all(new_id not in m for m in by_kind_id.values()),
                        f'CAMPAIGN_TREE_COPY_SOURCE {new_id}')
                cloned_row = deepcopy(by_kind_id[kind][src_id])
                cloned_row['id'] = new_id
                groups[kind][src_id].append(cloned_row)
                by_kind_id[kind][new_id] = cloned_row

            for tn in tree_nodes:
                kind = tn['type']
                new_id = tn['id'].lower()
                row = by_kind_id[kind][new_id]
                require(tn['set'].keys() <= row.keys() - {'id', 'kind', 'at', 'end', 'codec'},
                        f'CAMPAIGN_TREE_UNKNOWN_FIELD {new_id}')
                local_t_lang: dict[bytes, str] = {}
                row.update(frosttrees.localized(deepcopy(tn['set']), '', f'Generated/FrostEditor/{new_id}', local_t_lang))
                for bkey, tval in local_t_lang.items():
                    add_text_both(bkey.decode('utf-8'), tval)


                if kind == 'event':
                    has_scen_cond = any(
                        isinstance(c, dict)
                        and c.get('kind') == 'FrostpunkCurrentScenarioCheckExpression'
                        and c.get('scenario') == scenario_guid
                        and c.get('negate') is False
                        for c in row.get('conditions', ())
                    )
                    if not has_scen_cond:
                        row['conditions'] = [*deepcopy(scen_pred), *row.get('conditions', ())]

                for field in ('triggers', 'choices'):
                    for j, part in enumerate(row.get(field, ())):
                        part['id'] = uuid.uuid5(uuid.UUID(new_id), field + str(j)).hex

                soc_helper = _load_society_module()
                cond_nodes = {id(n) for n in soc_helper.walk(row.get('conditions', ()))} if kind == 'tech' else set()
                for j, node in enumerate(soc_helper.walk(row)):
                    if node.get('kind') == 'FrostpunkTimedEffect' and 'guid' in node:
                        node['guid'] = uuid.uuid5(uuid.UUID(new_id), 'timer' + str(j)).hex
                    if node.get('kind') == 'FrostpunkRandomizedEffect' and 'id' in node:
                        node['id'] = uuid.uuid5(uuid.UUID(new_id), 'random' + str(j)).hex
                    if kind == 'tech' and node.get('kind') == 'FrostpunkTechnologyRequirement' and node.get('id') == tn['copy'].lower() and id(node) in cond_nodes:
                        node['id'] = new_id
                    if node.get('kind') == 'FrostpunkPredefinedEffect':
                        require(node['reference'] in eff_ids, f'CAMPAIGN_UNKNOWN_EFFECT {new_id}')
                    if node.get('kind') in ('FrostpunkApplyModifierEffect', 'FrostpunkRemoveModifierEffect'):
                        require(node['modifier'] in mod_ids, f'CAMPAIGN_UNKNOWN_MODIFIER {new_id}')
                    if kind in ('law', 'event') and 'dilemma' in node:
                        d_ref = node.get('dilemma', ZERO)
                        require(d_ref == ZERO or d_ref in by_kind_id['dilemma'],
                                f'CAMPAIGN_UNKNOWN_DILEMMA {d_ref}')


            for hk in scen_hooks:
                require(isinstance(hk, dict), f'CAMPAIGN_HOOK_SCHEMA {owner}')
                kind = hk.get('type')
                require(kind in ('event', 'dilemma', 'tech', 'law', 'category'), f'CAMPAIGN_HOOK_KIND {kind}')
                target_id = _check_guid(hk.get('id'), f'{owner}:hook.id')
                mode = hk.get('mode')
                bus.claim('campaign:scenario_hook', f'{kind}:{target_id}:{scenario_guid}', owner)
                require(target_id in by_kind_id.get(kind, {}), f'CAMPAIGN_HOOK_TARGET_MISSING {kind}:{target_id}')
                row = by_kind_id[kind][target_id]

                local_h_lang: dict[bytes, str] = {}
                prefix_h = f'Generated/FrostCampaign/{owner}/{kind}/{target_id}'

                if kind == 'event' and mode == 'wrap_effects':
                    effs = frosttrees.localized(deepcopy(hk['effects']), '', prefix_h, local_h_lang)
                    row['effects'] = [_switch_effect(scen_pred, effs, row['effects'])]
                elif kind == 'event' and mode == 'prepend_effects':
                    effs = frosttrees.localized(deepcopy(hk['effects']), '', prefix_h, local_h_lang)
                    row['effects'] = [_switch_effect(scen_pred, effs), *deepcopy(row['effects'])]
                elif kind == 'dilemma' and mode == 'replace_choice':
                    stock_choice_id = _check_guid(hk['stockChoiceId'], f'{owner}:stockChoiceId')
                    stock_choice = next((c for c in row['choices'] if c['id'] == stock_choice_id), None)
                    require(stock_choice is not None, f'CAMPAIGN_HOOK_CHOICE_MISSING {stock_choice_id}')
                    stock_choice['show'] = [*stock_choice['show'], deepcopy(not_scen_pred)]
                    new_choice = frosttrees.localized(deepcopy(hk['choice']), '', prefix_h + '/choice', local_h_lang)
                    new_choice['id'] = _check_guid(new_choice['id'], f'{owner}:newChoice.id')
                    has_pred = any(
                        isinstance(c, dict)
                        and c.get('kind') == 'FrostpunkCurrentScenarioCheckExpression'
                        and c.get('scenario') == scenario_guid
                        for c in new_choice.get('show', ())
                    )
                    if not has_pred:
                        new_choice['show'] = [*new_choice.get('show', ()), *deepcopy(scen_pred)]
                    row['choices'].append(new_choice)
                elif kind == 'dilemma' and mode == 'wrap_initial':
                    effs = frosttrees.localized(deepcopy(hk['effects']), '', prefix_h, local_h_lang)
                    row['initial'] = [_switch_effect(scen_pred, effs, row['initial'])]
                elif kind == 'tech' and mode == 'append_condition':
                    cond = frosttrees.localized(deepcopy(hk['condition']), '', prefix_h, local_h_lang)
                    row['conditions'] = [*row['conditions'], cond]
                    tech_dirty = True
                elif kind == 'law' and mode == 'append_requirement':
                    req_node = frosttrees.localized(deepcopy(hk['requirement']), '', prefix_h, local_h_lang)
                    row['requirements'] = [*row['requirements'], req_node]
                elif kind == 'category' and mode == 'or_requirement':
                    req_node = frosttrees.localized(deepcopy(hk['requirement']), '', prefix_h, local_h_lang)
                    row['requirements'] = [{
                        'kind': 'FrostpunkCompositeRequirement',
                        'operator': 1,
                        'error': ZERO,
                        'error_text': None,
                        'children': [*deepcopy(row['requirements']), req_node],
                    }]
                else:
                    raise RuntimeError(f'CAMPAIGN_UNKNOWN_HOOK_MODE {kind}:{mode}')

                for bkey, tval in local_h_lang.items():
                    add_text_both(bkey.decode('utf-8'), tval)


            soc_mod = _load_society_module()
            if need_society and soc_doc is not None:
                frosttrees.check_graph('law', soc_doc, soc_mod)
                soc_out = soc_serialize(soc_doc)
                require(soc_serialize(soc_parse(soc_out)) == soc_out, f'CAMPAIGN_SOCIETY_ROUNDTRIP {owner}')
                bus.put_member('common', SOCIETY_ID, soc_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')
            if need_tech:
                frosttrees.check_graph('tech', tech_doc, soc_mod)
                tech_out = tech_encode(tech_doc)
                require(tech_encode(tech_parse(tech_out)) == tech_out, f'CAMPAIGN_TECH_ROUNDTRIP {owner}')
                bus.put_member('common', TECH_ID, tech_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')
            if need_dilemmas and dl_doc is not None:
                dl_out = dl_serialize(dl_doc)
                require(dl_serialize(dl_parse(dl_out)) == dl_out, f'CAMPAIGN_DILEMMAS_ROUNDTRIP {owner}')
                bus.put_member('common', DILEMMAS_ID, dl_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC')
            if need_events and ev_doc is not None:
                ev_out = ev_serialize(ev_doc)
                require(ev_serialize(ev_parse(ev_out)) == ev_out, f'CAMPAIGN_EVENTS_ROUNDTRIP {owner}')
                bus.put_member('common', EVENTS_ID, ev_out, allow_replace=True, owner=owner, mode='STRUCTURAL_CODEC',
                               based_on_update=bus.is_updated_input('common', EVENTS_ID, ev_curr))


        loc_spec = doc.get('localization') or {}
        require(isinstance(loc_spec, dict), f'CAMPAIGN_LOCALIZATION_SCHEMA {owner}')
        for lang_hex, mapping in loc_spec.items():
            require(isinstance(lang_hex, str) and bool(HEX8.fullmatch(lang_hex)) and isinstance(mapping, dict),
                    f'CAMPAIGN_LOCALIZATION_ENTRY {owner}')
            lid = int(lang_hex, 16)
            dest = campaign_langs.setdefault(lid, {})
            for k_str, v_str in mapping.items():
                require(isinstance(k_str, str) and bool(k_str) and isinstance(v_str, str),
                        f'CAMPAIGN_LOCALIZATION_KEY {owner}')
                dest[k_str.encode('utf-8')] = v_str

        for lid in sorted(campaign_langs):
            updates_map = campaign_langs[lid]
            if updates_map:
                bus.merge_lang(lid, updates_map, owner, load_stock)

        reports.append({
            'mod': owner,
            'path': rel_key,
            'sha256': digest,
            'schema': SCHEMA,
            'scenario': scenario_guid,
            'scenarioName': scen_name,
            'group': group_entry['id'],
            'groupLabel': group_entry['label'],
            'cityScene': city_scene_name,
            'worldScene': wm_scene_name,
        })

    return reports


def finalize_scenario_groups(framework: Path, composer: sc.SessionComposer) -> dict | None:
    """Etapa 5: inyectar FF_SCENARIO_GROUP_SELECTOR una sola vez en templates/27f609fb y emitir manifiesto."""
    queue = composer.ui_requests.get('scenario_groups') or []
    if not queue:
        return None

    groups = [{'id': 'main', 'label': 'Principales', 'scenarios': []}]
    for grp in queue:
        groups.append({
            'id': grp['id'],
            'label': grp['label'],
            'scenarios': list(grp['scenarios']),
        })
        if not grp['scenarios']:
            groups[-1]['emptyText'] = grp['emptyText']
        elif len(grp['scenarios']) == 1 and 'titleFrames' in grp:
            groups[-1]['titleFrames'] = grp['titleFrames']
    for group in groups[1:]:
        _validate_group(group['id'], group['label'])

    owner = queue[0].get('provider', 'frostframework')
    composer.claim('ui:node', '27f609fb:CONTENT/FF_SCENARIO_GROUP_SELECTOR', owner)
    empty = any('emptyText' in group for group in groups)
    if empty:
        composer.claim('ui:node', '27f609fb:CONTENT/FF_GROUP_EMPTY', owner)

    def load_carousel(fam: str, ident: int) -> bytes:
        return _read_stock_member(framework, fam, ident)

    curr_raw = composer.get_member('templates', CAROUSEL_TEMPLATE_ID, load_carousel)
    patched_raw = menu_templates.add_scenario_group_selector(
        curr_raw,
        empty=empty,
        allow_chained=(CAROUSEL_TEMPLATE_ID in composer.payload.get('templates', {})),
    )
    composer.put_member(
        'templates',
        CAROUSEL_TEMPLATE_ID,
        patched_raw,
        allow_replace=True,
        owner=owner,
        mode='UI_RECIPE_MERGE',
        delta_bytes=len(patched_raw) - len(curr_raw),
    )


    if len(groups) == 2 and groups[1]['scenarios'] == [composer.ui_requests.get('native_selector')]:
        return None
    return {
        'schema': GROUP_MANIFEST_SCHEMA,
        'groups': groups,
    }
