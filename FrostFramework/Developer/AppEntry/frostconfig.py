"""Parches binarios declarativos FrostConfig/1 verificados por SHA-256 con composición Vía A / Vía B."""
from copy import deepcopy
import importlib
import os
from pathlib import Path
import re
import struct
import sys
import zlib

import gameplay_resources as gp
import integration as api
import session_composer as sc

require = api.require

SCHEMA = 'FrostConfig/1'
MAX_BYTES = api.DOCUMENT_BYTES
FAMILIES = frozenset({'common', 'templates', 'localizations'})
TARGETS = frozenset({'1.6.1', '1.6.2'})
REQUIRED_KEYS = frozenset({'schema', 'id', 'targetFamily', 'resourceId', 'targets'})
ALLOWED_KEYS = REQUIRED_KEYS | frozenset({'resourcePath'})
RESERVED = frozenset({('common', 0x962dd588), ('common', 0xdd232be3)})

MOD_ID = re.compile(r'[a-z][a-z0-9_-]{0,63}')
RESOURCE_ID = re.compile(r'[0-9a-f]{8}')
HASH = re.compile(r'[0-9a-f]{64}')
HEX = re.compile(r'(?:[0-9a-fA-F]{2})*')


_F4_CODEC_SPECS = {
    ('common', 0xaee5c154): (('tree_society', 'society'), 'parse', 'serialize'),
    ('common', 0x7e91730e): (('tree_tables', 'tables'), 'parse_tech', 'encode_tech'),
    ('common', 0x51306bed): (('tree_gameevents', 'gameevents'), 'parse', 'serialize'),
    ('common', 0x5ee5324d): (('tree_dilemmas', 'dilemmas'), 'parse', 'serialize'),
    ('common', 0xe4b887d4): (('tree_scenarios', 'scenarios'), 'parse', 'serialize'),
    ('common', 0xbe751249): (('tree_modifiers', 'modifiers'), 'parse', 'serialize'),
    ('common', 0x38894864): (('tree_effects', 'effects'), 'parse', 'serialize'),
    ('common', 0x5b8c693b): (('tree_difficulty', 'difficulty'), 'parse', 'serialize'),
    ('common', 0xe367b2e4): (('tree_economy', 'economy'), 'parse', 'serialize'),
    ('common', 0x7ba8d72d): (('tree_buildings', 'buildings'), 'parse', 'serialize'),
    ('common', 0x3f9580a7): (('tree_quests', 'quests'), 'parse', 'serialize'),
    ('common', 0x6c3d87cb): (('tree_messages', 'messages'), 'parse', 'serialize'),
    ('templates', 0x3763b071): (('ui',), 'parse', 'serialize'),
    ('templates', 0xfaae2b7c): (('ui',), 'parse', 'serialize'),
    ('templates', 0x27f609fb): (('ui',), 'parse', 'serialize'),
    ('templates', 0xfee9c48e): (('ui',), 'parse', 'serialize'),
    ('templates', 0x4172fc94): (('ui',), 'parse', 'serialize'),
    ('templates', 0xb30fcbf7): (('ui',), 'parse', 'serialize'),
}


def get_f4_codec(family, ident):
    """Resolver el par (parse, serialize) del codec F4 para (family, ident) si existe."""
    spec = _F4_CODEC_SPECS.get((family, ident))
    if spec is None:
        return None
    names, parse_attr, ser_attr = spec
    for name in names:
        try:
            mod = importlib.import_module(name)
            if hasattr(mod, parse_attr) and hasattr(mod, ser_attr):
                return getattr(mod, parse_attr), getattr(mod, ser_attr)
        except ImportError:
            continue

    if api.platform_io or Path(__file__).with_name('Manifest.json').exists():
        return None

    for anc in Path(__file__).resolve().parents:
        configs_dir = anc / 'FrostLibrary' / 'Tools' / 'configs'
        if configs_dir.is_dir():
            cfg_str = str(configs_dir)
            if cfg_str not in sys.path:
                sys.path.append(cfg_str)
            for name in names:
                try:
                    mod = importlib.import_module(name)
                    if hasattr(mod, parse_attr) and hasattr(mod, ser_attr):
                        return getattr(mod, parse_attr), getattr(mod, ser_attr)
                except ImportError:
                    continue
            break
    return None


def _list_key_field(items):
    if not items or not all(isinstance(x, dict) for x in items):
        return None
    for field in ('id', 'template', 'quest', 'name'):
        vals = [x.get(field) for x in items]
        if all(isinstance(v, str) and v for v in vals) and len(set(vals)) == len(vals):
            return field
    return None


def _format_ast_key(steps):
    parts = []
    for step in steps:
        kind = step[0]
        if kind == 'dict':
            parts.append(str(step[1]))
        elif kind == 'list_key':
            parts.append(f'{step[1]}={step[2]}')
        elif kind == 'list_idx':
            parts.append(f'[{step[1]}]')
    return '.'.join(parts) or 'root'


_AST_META_KEYS = frozenset({'at', 'end', 'codec'})


def ast_diff(base_node, mod_node, steps=()):
    """Calcular diff estructural determinista ignorando metadatos de offset (at/end/codec)."""
    if type(base_node) is not type(mod_node):
        return [('set', steps, _format_ast_key(steps), deepcopy(base_node), deepcopy(mod_node))]
    if isinstance(base_node, dict):
        diffs = []
        keys = sorted((set(base_node) | set(mod_node)) - _AST_META_KEYS)
        for k in keys:
            if k not in base_node:
                diffs.append(('set', steps + (('dict', k),), _format_ast_key(steps + (('dict', k),)), None, deepcopy(mod_node[k])))
            elif k not in mod_node:
                raise ValueError('CONFIG_AST_DELETE')
            else:
                diffs.extend(ast_diff(base_node[k], mod_node[k], steps + (('dict', k),)))
        return diffs
    if isinstance(base_node, list):
        if len(mod_node) < len(base_node):
            raise ValueError('CONFIG_AST_DELETE')
        key_field = _list_key_field(base_node)
        mod_key_field = _list_key_field(mod_node) if key_field else None
        if key_field and mod_key_field != key_field:
            raise ValueError('CONFIG_AST_LIST_IDENTITY')
        if key_field:
            base_map = {x[key_field]: x for x in base_node}
            mod_map = {x[key_field]: x for x in mod_node}

            if list(mod_map)[:len(base_map)] != list(base_map):
                raise ValueError('CONFIG_AST_LIST_ORDER')
            diffs = []
            for k, b_item in base_map.items():
                diffs.extend(ast_diff(b_item, mod_map[k], steps + (('list_key', key_field, k),)))
            for m_item in mod_node:
                k = m_item[key_field]
                if k not in base_map:
                    step = steps + (('list_key', key_field, k),)
                    diffs.append(('list_add', steps, _format_ast_key(step), key_field, deepcopy(m_item)))
            return diffs
        if len(base_node) == len(mod_node):
            diffs = []
            for i, (b_item, m_item) in enumerate(zip(base_node, mod_node)):
                diffs.extend(ast_diff(b_item, m_item, steps + (('list_idx', i),)))
            return diffs
        return [('set', steps, _format_ast_key(steps), deepcopy(base_node), deepcopy(mod_node))]
    if base_node != mod_node:
        return [('set', steps, _format_ast_key(steps), base_node, mod_node)]
    return []


def _ast_equal(a, b):
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        ka = set(a) - _AST_META_KEYS
        kb = set(b) - _AST_META_KEYS
        return ka == kb and all(_ast_equal(a[k], b[k]) for k in ka)
    if isinstance(a, list):
        return len(a) == len(b) and all(_ast_equal(x, y) for x, y in zip(a, b))
    return a == b


def _resolve_container(root, steps):
    node = root
    for step in steps:
        kind = step[0]
        if kind == 'dict':
            if not isinstance(node, dict) or step[1] not in node:
                return None, False
            node = node[step[1]]
        elif kind == 'list_key':
            _, field, val = step
            if not isinstance(node, list):
                return None, False
            found = next((x for x in node if isinstance(x, dict) and x.get(field) == val), None)
            if found is None:
                return None, False
            node = found
        elif kind == 'list_idx':
            idx = step[1]
            if not isinstance(node, list) or not (0 <= idx < len(node)):
                return None, False
            node = node[idx]
    return node, True


def ast_apply(curr_ast, diffs, composer, domain, owner, prior_owner, *, allow_same_owner=False):
    """Aplicar operaciones de ast_diff sobre curr_ast reclamando propiedad atómica por campo."""
    for op in diffs:
        kind = op[0]
        if kind == 'list_add':
            _, parent_steps, key_str, key_field, new_item = op
            if composer is not None:
                composer.claim(domain, key_str, owner, allow_same_owner=allow_same_owner)
            container, ok = _resolve_container(curr_ast, parent_steps)
            if not ok or not isinstance(container, list):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            val = new_item[key_field]
            if any(isinstance(x, dict) and x.get(key_field) == val for x in container):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            container.append(deepcopy(new_item))
            continue

        _, steps, key_str, old_val, new_val = op
        if composer is not None:
            composer.claim(domain, key_str, owner, allow_same_owner=allow_same_owner)
        if not steps:
            raise sc.ModConflictError(domain, key_str, prior_owner, owner)
        parent, ok = _resolve_container(curr_ast, steps[:-1])
        if not ok:
            raise sc.ModConflictError(domain, key_str, prior_owner, owner)
        last = steps[-1]
        if last[0] == 'dict':
            field = last[1]
            if not isinstance(parent, dict) or field not in parent:
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            if not _ast_equal(parent[field], old_val):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            parent[field] = deepcopy(new_val)
        elif last[0] == 'list_idx':
            idx = last[1]
            if not isinstance(parent, list) or not (0 <= idx < len(parent)):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            if not _ast_equal(parent[idx], old_val):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            parent[idx] = deepcopy(new_val)
        elif last[0] == 'list_key':
            _, field, val = last
            if not isinstance(parent, list):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            pos = next((i for i, x in enumerate(parent) if isinstance(x, dict) and x.get(field) == val), None)
            if pos is None or not _ast_equal(parent[pos], old_val):
                raise sc.ModConflictError(domain, key_str, prior_owner, owner)
            parent[pos] = deepcopy(new_val)


def active_target():
    """Seleccionar la versión objetivo según la plataforma activa."""
    return '1.6.2' if api.platform_io else '1.6.1'


def validate_edits(edits, tag):
    """Validar la lista de splices [offset, count, hex] en orden estrictamente no solapado."""
    require(isinstance(edits, list) and bool(edits), 'CONFIG_EDITS ' + tag)
    parsed = []
    prev_off = None
    prev_end = None
    for edit in edits:
        require(isinstance(edit, list) and len(edit) == 3, 'CONFIG_SPLICE ' + tag)
        offset, count, value = edit
        require(type(offset) is int and type(count) is int and offset >= 0 and count >= 0,
                'CONFIG_OFFSET ' + tag)
        require(isinstance(value, str) and len(value) % 2 == 0 and len(value) <= gp.LIMIT * 2
                and HEX.fullmatch(value), 'CONFIG_HEX ' + tag)
        if prev_off is not None:
            require(prev_off < offset and prev_end <= offset, 'CONFIG_EDIT_OVERLAP ' + tag)
        prev_off = offset
        prev_end = offset + count
        parsed.append((offset, count, bytes.fromhex(value)))
    return parsed


def validate_document(doc, owner, key):
    """Validar un documento FrostConfig/1 y devolver la especificación del target activo."""
    tag = f'{owner}:{key}'
    require(isinstance(doc, dict) and REQUIRED_KEYS <= doc.keys() <= ALLOWED_KEYS
            and doc.get('schema') == SCHEMA, 'CONFIG_SCHEMA ' + tag)
    mod_id = doc['id']
    require(isinstance(mod_id, str) and MOD_ID.fullmatch(mod_id) and mod_id == owner.lower(),
            'CONFIG_OWNER ' + tag)
    family = doc['targetFamily']
    require(isinstance(family, str) and family in FAMILIES, 'CONFIG_FORBIDDEN_FAMILY ' + str(family))
    resource_id = doc['resourceId']
    require(isinstance(resource_id, str) and RESOURCE_ID.fullmatch(resource_id),
            'CONFIG_RESOURCE_ID ' + tag)
    ident = int(resource_id, 16)
    require((family, ident) not in RESERVED, f'CONFIG_RESERVED {family}/{resource_id}')
    resource_path = doc.get('resourcePath')
    if resource_path is not None:
        require(isinstance(resource_path, str) and 0 < len(resource_path) <= 256
                and '\\' not in resource_path and '..' not in resource_path and ':' not in resource_path
                and api.canonical(resource_path) and all(32 <= ord(c) < 127 for c in resource_path),
                'CONFIG_RESOURCE_PATH ' + tag)
    targets = doc['targets']
    require(isinstance(targets, dict) and targets and set(targets) <= TARGETS,
            'CONFIG_TARGETS ' + tag)
    parsed_targets = {}
    for ver, spec in targets.items():
        vtag = f'{tag}@{ver}'
        require(isinstance(spec, dict) and set(spec) == {'baseSha256', 'afterSha256', 'edits'},
                'CONFIG_TARGET_SCHEMA ' + vtag)
        base_sha = spec['baseSha256']
        after_sha = spec['afterSha256']
        require(isinstance(base_sha, str) and HASH.fullmatch(base_sha)
                and isinstance(after_sha, str) and HASH.fullmatch(after_sha),
                'CONFIG_TARGET_HASH ' + vtag)
        parsed_targets[ver] = dict(baseSha256=base_sha, afterSha256=after_sha,
                                   edits=validate_edits(spec['edits'], vtag))
    target = active_target()
    require(target in parsed_targets, f'CONFIG_TARGET_UNSUPPORTED {owner} {target}')
    chosen = parsed_targets[target]
    return dict(owner=owner.lower(), key=key, family=family, resourceId=resource_id, ident=ident,
                resourcePath=resource_path, target=target, baseSha256=chosen['baseSha256'],
                afterSha256=chosen['afterSha256'], edits=chosen['edits'])


def splice(source, edits, tag):
    """Aplicar splices binarios ordenados y disjuntos sobre source sin mutarlo."""
    out = bytearray()
    last = 0
    length = len(source)
    for offset, count, payload in edits:
        require(last <= offset <= length and 0 <= count <= length - offset, 'CONFIG_BOUNDS ' + tag)
        out.extend(source[last:offset])
        out.extend(payload)
        last = offset + count
    out.extend(source[last:])
    require(0 < len(out) <= gp.LIMIT, 'CONFIG_SIZE ' + tag)
    return bytes(out)


def read_base_members(framework, family, idents):
    """Leer y descomprimir miembros originales desde .idx/.dat verificando repositorio e índice."""
    require(family in FAMILIES, 'CONFIG_FORBIDDEN_FAMILY ' + str(family))
    if api.platform_io and hasattr(api.platform_io, 'read_member'):
        return {ident: api.platform_io.read_member(framework, family, ident) for ident in sorted(idents)}
    repo = api.repository(framework)
    resources = api.resources(framework)
    idx, dat = (resources / (family + ext) for ext in ('.idx', '.dat'))
    require(dat.resolve(strict=True) == dat and (repo / dat.name).resolve(strict=True) == dat,
            'CONFIG_INVALID_DAT ' + family)
    index = api.read_verified(idx)[0]
    require(index.startswith(gp.HEADER) and len(index) >= 11
            and len(index) == 11 + gp.ENTRY.size * int.from_bytes(index[3:11], 'little'),
            'CONFIG_INVALID_INDEX ' + family)
    if api.platform_io and hasattr(api.platform_io, 'INDEX'):
        require(family in api.platform_io.INDEX and api.sha(index) == api.platform_io.INDEX[family],
                'CONFIG_INVALID_INDEX ' + family)
    local = repo / idx.name
    require((api.platform_io and local == idx)
            or (local.is_symlink() and local.resolve(strict=True) == idx)
            or (family == 'common' and not local.is_symlink() and api.read_verified(local)[0] == index),
            'CONFIG_INVALID_REPOSITORY ' + family)
    wanted = set(idents)
    found = {}
    with dat.open('rb') as stream:
        length = os.fstat(stream.fileno()).st_size
        for key, size, expanded, offset, flag in gp.ENTRY.iter_unpack(index[11:]):
            if key not in wanted:
                continue
            require(key not in found and flag == 1 and 0 < size <= gp.LIMIT
                    and 0 < expanded <= gp.LIMIT and offset + size <= length,
                    f'CONFIG_INVALID_MEMBER {family}/{key:08x}')
            stream.seek(offset)
            raw = stream.read(size)
            require(len(raw) == size, f'CONFIG_INVALID_MEMBER {family}/{key:08x}')
            codec = zlib.decompressobj(31)
            body = codec.decompress(raw, expanded + 1)
            require(not codec.unused_data and not codec.unconsumed_tail and len(body) == expanded,
                    f'CONFIG_INVALID_GZIP {family}/{key:08x}')
            found[key] = body
    missing = sorted(wanted - found.keys())
    require(not missing, f'CONFIG_MISSING_MEMBER {family}/{missing[0]:08x}' if missing else '')
    return found


def _find_range_overlap(ranges_a, ranges_b):
    """Devolver (ov_start, ov_end, owner_a, owner_b) si algún rango de A solapa con B; None si disjuntos."""
    for a_off, a_cnt, _, a_owner in ranges_a:
        a_end = a_off + a_cnt
        for b_off, b_cnt, _, b_owner in ranges_b:
            b_end = b_off + b_cnt
            first_s, first_e, second_s, second_e = (
                (a_off, a_end, b_off, b_end) if (a_off, a_end) <= (b_off, b_end) else (b_off, b_end, a_off, a_end)
            )
            disjoint = first_s < second_s and first_e <= second_s
            if not disjoint:
                ov_s = max(a_off, b_off)
                ov_e = min(a_end, b_end)
                if ov_e < ov_s:
                    ov_e = ov_s
                return ov_s, ov_e, a_owner, b_owner
    return None


def _compose_via_b(bus, family, ident, base_161, curr_bytes, entries, patched_singles, prior_owner, *, recompose=False):
    """Vía B (AST F4): extraer Δ_ast contra 1.6.1 puro y reaplicar sobre el AST mutado actual."""
    codec = get_f4_codec(family, ident)
    if codec is None:
        return None
    parse_fn, serialize_fn = codec
    try:
        base_ast = parse_fn(base_161)
        if serialize_fn(base_ast) != base_161:
            return None
        curr_ast = parse_fn(curr_bytes)
        if serialize_fn(curr_ast) != curr_bytes:
            return None
    except sc.ModConflictError:
        raise
    except (ValueError, RuntimeError, KeyError, IndexError, TypeError, struct.error):
        return None

    domain = f'ast:{family}/{ident:08x}'
    for entry, mod_single in zip(entries, patched_singles):
        mod_ast = parse_fn(mod_single)
        require(serialize_fn(mod_ast) == mod_single, f'CONFIG_ROUNDTRIP {family}/{ident:08x}')

        probe = deepcopy(base_ast)
        try:
            diffs = ast_diff(base_ast, mod_ast)
            ast_apply(probe, diffs, None, domain, entry['owner'], 'base')
            exact = serialize_fn(probe) == mod_single
        except sc.ModConflictError:
            raise
        except (ValueError, RuntimeError, KeyError, IndexError, TypeError, struct.error) as error:
            raise RuntimeError(f'CONFIG_AST_LOSSY {family}/{ident:08x}') from error
        require(exact, f'CONFIG_AST_LOSSY {family}/{ident:08x}')
        require(bool(diffs), f'CONFIG_AST_EMPTY {family}/{ident:08x}')
        ast_apply(curr_ast, diffs, bus, domain, entry['owner'], prior_owner, allow_same_owner=recompose)

    composed = serialize_fn(curr_ast)
    require(0 < len(composed) <= gp.LIMIT, f'CONFIG_SIZE {family}/{ident:08x}')
    require(serialize_fn(parse_fn(composed)) == composed, f'CONFIG_ROUNDTRIP {family}/{ident:08x}')
    return composed


def merge_structural_with_update(family, key, base, current, updated, owner):
    """Reutilizar la prueba de Vía B también en el orden mods → Frost162."""
    if current == base:
        return updated
    merged = _compose_via_b(
        None, family, key, base, updated, [{'owner': owner}], [current], 'frost162'
    )
    if merged is None:
        raise sc.ModConflictError('member', f'{family}/{key:08x}', 'frost162', owner)
    return merged


def _compose_member(bus, family, resource_id, ident, base_161, entries, patched_singles, *, update_record=None, update_bytes=None, recompose=False):
    """Componer N entradas FrostConfig/1 (y opcionalmente Frost162/FrostGameplay/AST previo) por Vía A o Vía B."""
    tag = f'{family}/{resource_id}'
    meta = bus.layer_meta.get((family, ident)) if bus is not None else None
    prior_modes = list(meta['modes']) if meta else []
    prior_owner = meta['owner'] if meta else 'session'
    has_prior_payload = bus is not None and ident in bus.payload.get(family, {})
    prior_gameplay_splices = getattr(bus, 'gameplay_splices', {}).get((family, ident), []) if bus is not None else []

    if bus is not None:
        if update_record is None:
            update_record = bus.base_update_records.get((family, ident))
        if update_bytes is None:
            update_bytes = bus.base_updates.get(family, {}).get(ident)


    non_splice_modes = [m for m in prior_modes if m not in ('BASE_SPLICE', 'BASE_UPDATE')]
    has_structural_prior = has_prior_payload and bool(non_splice_modes)
    has_opaque_prior = has_prior_payload and not prior_gameplay_splices and not update_record and not non_splice_modes and ('BASE_SPLICE' not in prior_modes)


    mod_splices = []
    all_mod_zero_delta = True
    for entry in entries:
        for offset, count, value in entry['edits']:
            if len(value) != count:
                all_mod_zero_delta = False
            mod_splices.append((offset, count, value, entry['owner']))


    mod_sorted = sorted(mod_splices, key=lambda item: (item[0], item[1]))
    for (a_off, a_cnt, _, a_owner), (b_off, b_cnt, _, b_owner) in zip(mod_sorted, mod_sorted[1:]):
        if not (a_off < b_off and a_off + a_cnt <= b_off):
            ov_s = max(a_off, b_off)
            ov_e = min(a_off + a_cnt, b_off + b_cnt)
            if ov_e < ov_s:
                ov_e = ov_s
            raise sc.ModConflictError('bytes', f'{tag}:{ov_s}..{ov_e}', a_owner, b_owner)


    update_edits = None
    update_owner = 'frost162'
    if update_record is not None:
        update_owner = update_record.get('owner', 'frost162')
        raw_u_edits = update_record.get('edits')
        if isinstance(raw_u_edits, list):
            update_edits = [(o, c, v, update_owner) for o, c, v in raw_u_edits]

    can_try_via_a = (
        not has_structural_prior
        and not has_opaque_prior
        and ((update_record is None and update_bytes is None)
             or (update_edits is not None and all_mod_zero_delta))
    )

    if can_try_via_a:

        if prior_gameplay_splices:
            ov = _find_range_overlap(prior_gameplay_splices, mod_splices)
            if ov is not None:
                ov_s, ov_e, a_own, b_own = ov
                raise sc.ModConflictError('bytes', f'{tag}:{ov_s}..{ov_e}', a_own, b_own)


        update_overlap = None
        if update_edits is not None:
            update_overlap = _find_range_overlap(update_edits, mod_splices)

        if update_overlap is None:
            combined = list(prior_gameplay_splices) + list(mod_splices)
            if update_edits is not None:
                combined.extend(update_edits)
            combined.sort(key=lambda item: (item[0], item[1]))
            composed = splice(base_161, [(o, c, v) for o, c, v, _ in combined], tag)



            roundtrip_ok = None
            has_delta_before_mod = False
            if update_edits is not None:
                min_mod_off = min(o for o, *_ in mod_splices)
                has_delta_before_mod = any(o + c <= min_mod_off and len(v) != c for o, c, v, _ in update_edits)
            codec = get_f4_codec(family, ident)
            if codec is not None and (has_delta_before_mod or update_edits is not None):
                parse_fn, serialize_fn = codec
                try:
                    if serialize_fn(parse_fn(composed)) == composed:
                        roundtrip_ok = True
                    else:
                        roundtrip_ok = False
                except Exception:

                    try:
                        parse_fn(base_161)
                        roundtrip_ok = False
                    except Exception:
                        roundtrip_ok = None

            if roundtrip_ok is not False:

                if bus is not None and not recompose:
                    for offset, count, _, owner in mod_splices:
                        bus.claim_range(family, ident, offset, offset + count, owner)
                resolution = 'via_a' if (update_edits is not None or prior_gameplay_splices) else 'direct'
                return composed, resolution, roundtrip_ok, len(combined)


    if has_prior_payload:
        curr_bytes = bus.payload[family][ident]
        if update_bytes is not None and not bus.is_updated_input(family, ident, curr_bytes):
            curr_bytes = merge_structural_with_update(
                family, ident, base_161, curr_bytes, update_bytes, prior_owner)
    elif update_bytes is not None:
        curr_bytes = update_bytes
        prior_owner = update_owner
    else:
        curr_bytes = base_161

    composed_b = _compose_via_b(
        bus, family, ident, base_161, curr_bytes, entries, patched_singles, prior_owner, recompose=recompose
    )
    if composed_b is not None:
        return composed_b, 'via_b', True, len(mod_splices)


    if update_edits is not None:
        ov = _find_range_overlap(update_edits, mod_splices)
        if ov is not None:
            ov_s, ov_e, a_own, b_own = ov
            raise sc.ModConflictError('bytes', f'{tag}:{ov_s}..{ov_e}', a_own, b_own)
    raise sc.ModConflictError('member', tag, prior_owner, entries[0]['owner'])


def compose_with_update(bus, family, ident, update_record, update_bytes):
    """Recomponer entradas FrostConfig/1 ya validadas sobre un recurso actualizado por Frost162."""
    config_store = getattr(bus, 'config_entries', {})
    stored = config_store.get((family, ident))
    if not stored:
        return None
    resource_id = f'{ident:08x}'
    base_161 = stored['base']
    entries = stored['entries']
    patched_singles = stored['patched_singles']
    composed, resolution, roundtrip_ok, splice_count = _compose_member(
        bus,
        family,
        resource_id,
        ident,
        base_161,
        entries,
        patched_singles,
        update_record=update_record,
        update_bytes=update_bytes,
        recompose=True,
    )
    owners = sorted(entry['owner'] for entry in entries)
    owner_name = owners[0] if len(owners) == 1 else 'frostconfig'
    mode = 'STRUCTURAL_CODEC' if resolution == 'via_b' else 'BASE_SPLICE'
    bus.put_member(
        family,
        ident,
        composed,
        allow_replace=True,
        owner=owner_name,
        mode=mode,
        based_on_update=True,
        delta_bytes=len(composed) - len(base_161),
    )
    return dict(
        bytes=len(composed),
        afterSha256=api.sha(composed),
        resolution=resolution,
        roundtrip=roundtrip_ok,
        splices=splice_count,
        frost162_composed=True,
    )


def apply(framework, members, payload, configs, *, composer=None):
    """Validar FrostConfig/1 contra 1.6.1 puro y componer por Vía A / Vía B sobre SessionComposer."""
    del members
    require(configs, 'CONFIG_EMPTY')
    bus = composer if composer is not None else sc.SessionComposer(payload=payload)
    if not hasattr(bus, 'config_entries'):
        bus.config_entries = {}

    parsed = []
    seen_owner_target = set()
    for owner, key, path, digest in sorted(configs, key=lambda row: (row[0].lower(), row[1])):
        raw, info = api.read_verified(path, max_bytes=MAX_BYTES)
        require(info['sha256'] == digest, f'CONFIG_CHANGED {owner} {key}')
        doc = api.parse_json(raw)
        entry = validate_document(doc, owner, key)
        marker = (entry['owner'], entry['family'], entry['ident'])
        require(marker not in seen_owner_target,
                f"CONFIG_DUPLICATE_TARGET {entry['owner']} {entry['family']}/{entry['resourceId']}")
        seen_owner_target.add(marker)
        parsed.append(entry)

    grouped = {}
    by_family = {}
    for entry in parsed:
        family, ident, resource_id = entry['family'], entry['ident'], entry['resourceId']
        grouped.setdefault((family, resource_id, ident), []).append(entry)
        by_family.setdefault(family, set()).add(ident)

    originals = {}
    for family, idents in sorted(by_family.items()):
        missing = {i for i in idents if (family, i) not in bus.base_cache}
        if missing:
            loaded = read_base_members(framework, family, missing)
            for i, body in loaded.items():
                bus.base_cache[(family, i)] = body
        originals[family] = {i: bus.base_cache[(family, i)] for i in idents}

    summary_members = {}
    all_mods = set()
    total_splices = 0
    for family, resource_id, ident in sorted(grouped):
        entries = grouped[(family, resource_id, ident)]
        tag = f'{family}/{resource_id}'
        base_shas = {entry['baseSha256'] for entry in entries}
        require(len(base_shas) == 1, 'CONFIG_BASE_CONFLICT ' + tag)
        expected_base = next(iter(base_shas))
        base = originals[family][ident]
        require(api.sha(base) == expected_base, 'CONFIG_BASE_MISMATCH ' + tag)


        patched_singles = []
        for entry in entries:
            etag = f"{entry['owner']} {tag}"
            patched = splice(base, entry['edits'], etag)
            require(api.sha(patched) == entry['afterSha256'], 'CONFIG_AFTER_MISMATCH ' + etag)
            patched_singles.append(patched)


        update_bytes = bus.base_updates.get(family, {}).get(ident)
        final_bytes, resolution, roundtrip_ok, splice_count = _compose_member(
            bus, family, resource_id, ident, base, entries, patched_singles, update_bytes=update_bytes
        )
        applied_update = update_bytes is not None and resolution in ('via_a', 'via_b')
        if not applied_update:

            prior = bus.layer_meta.get((family, ident), {})
            bus.config_entries[(family, ident)] = {
                'base': base,
                'entries': entries,
                'patched_singles': patched_singles,
                'structural_input': bus.payload[family][ident] if 'STRUCTURAL_CODEC' in prior.get('modes', ()) else None,
            }

        owners = sorted(entry['owner'] for entry in entries)
        owner_name = owners[0] if len(owners) == 1 else 'frostconfig'
        mode = 'STRUCTURAL_CODEC' if resolution == 'via_b' else 'BASE_SPLICE'
        bus.put_member(
            family,
            ident,
            final_bytes,
            allow_replace=True,
            owner=owner_name,
            mode=mode,
            based_on_update=applied_update,
            delta_bytes=len(final_bytes) - len(base),
        )
        all_mods.update(owners)
        total_splices += sum(len(e['edits']) for e in entries)
        item = dict(
            mods=owners,
            splices=sum(len(e['edits']) for e in entries),
            baseSha256=expected_base,
            afterSha256=api.sha(final_bytes),
            bytes=len(final_bytes),
            resolution=resolution,
        )
        if roundtrip_ok is not None:
            item['roundtrip'] = roundtrip_ok
        if applied_update:
            item['frost162_composed'] = True
        paths = sorted({entry['resourcePath'] for entry in entries if entry['resourcePath']})
        if paths:
            item['resourcePaths'] = paths
        summary_members[tag] = item

    return dict(
        target=active_target(),
        mods=sorted(all_mods),
        splices=total_splices,
        members=summary_members,
    )
