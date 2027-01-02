"""Bus de composición multi-mod en memoria (SessionComposer) para AppEntry macOS 1.6.1."""
from __future__ import annotations

from contextlib import contextmanager
import inspect
import re
import struct
from typing import Any, Callable, Iterable

import integration as api

require = api.require

FAMILIES = ('common', 'templates', 'scenes', 'localizations', 'textures-s3', 'videos')
RESERVED_MEMBERS = frozenset({('common', 0x962dd588), ('common', 0xdd232be3)})
CATALOG_ID = 0xfdf27723
HEX8 = re.compile(r'[0-9a-fA-F]{8}')
HEX32 = re.compile(r'[0-9a-fA-F]{32}')
TOKEN_RE = re.compile(r'[\x21-\x7e]{1,256}')
LIMIT = 8 * 1024 * 1024


def _token(value: str) -> str:
    """Normalizar un token sin espacios en ASCII imprimible para MOD_CONFLICT."""
    require(isinstance(value, str) and value, 'COMPOSER_INVALID_TOKEN')
    parts = []
    for ch in value:
        code = ord(ch)
        if ch == '%':
            parts.append('%25')
        elif ch == ' ':
            parts.append('%20')
        elif 0x21 <= code <= 0x7E:
            parts.append(ch)
        else:
            parts.extend(f'%{b:02X}' for b in ch.encode('utf-8'))
    tok = ''.join(parts)
    if len(tok) > 256:
        tok = tok[:240] + '~' + api.sha(tok.encode('ascii'))[:15]
    require(bool(TOKEN_RE.fullmatch(tok)), 'COMPOSER_INVALID_TOKEN')
    return tok


class ModConflictError(ValueError):
    """Error canónico de colisión de propiedad multi-mod: MOD_CONFLICT <domain> <key> <prev> <owner>."""

    def __init__(self, domain: str, key: str, prev: str, owner: str, *, _encoded: bool = False) -> None:
        self.domain = domain if _encoded else _token(domain)
        self.key = key if _encoded else _token(key)
        self.prev = prev if _encoded else _token(prev)
        self.owner = owner if _encoded else _token(owner)
        self.owner_a = self.prev
        self.owner_b = self.owner
        super().__init__(f'MOD_CONFLICT {self.domain} {self.key} {self.prev} {self.owner}')


def _norm_family(family: str) -> str:
    require(isinstance(family, str) and family in FAMILIES, 'COMPOSER_INVALID_FAMILY ' + str(family))
    return family


def _norm_key(key: int | str) -> int:
    if type(key) is int:
        require(0 <= key <= 0xFFFFFFFF, 'COMPOSER_INVALID_KEY')
        return key
    if isinstance(key, str) and HEX8.fullmatch(key):
        return int(key, 16)
    raise RuntimeError('COMPOSER_INVALID_KEY ' + str(key))


def _check_target(family: str, key: int | str) -> tuple[str, int]:
    fam = _norm_family(family)
    ident = _norm_key(key)
    require((fam, ident) not in RESERVED_MEMBERS, f'COMPOSER_RESERVED_MEMBER {fam}/{ident:08x}')
    return fam, ident


def _murmur2(data: bytes, seed: int = 0) -> int:
    try:
        from frost_ids import murmur2
        return murmur2(data, seed)
    except ImportError:
        pass
    mask = 0xFFFFFFFF
    m = 0x5BD1E995
    h = (seed ^ len(data)) & mask
    offset = 0
    while len(data) - offset >= 4:
        k = int.from_bytes(data[offset:offset + 4], 'little')
        k = (k * m) & mask
        k ^= k >> 24
        k = (k * m) & mask
        h = ((h * m) & mask) ^ k
        offset += 4
    tail = data[offset:]
    if len(tail) == 3:
        h ^= tail[2] << 16
    if len(tail) >= 2:
        h ^= tail[1] << 8
    if tail:
        h ^= tail[0]
        h = (h * m) & mask
    h ^= h >> 13
    h = (h * m) & mask
    h ^= h >> 15
    return h & mask
def _slot_limit(family: str) -> int:
    import gameplay_resources as gp
    return gp.slot_limit(family + '_001.dat')


def _parse_lang(data: bytes) -> list[tuple[int, bytes, str]]:
    try:
        import tree_tables as lang_mod
        if hasattr(lang_mod, 'parse_lang'):
            return lang_mod.parse_lang(data)
    except ImportError:
        pass
    require(isinstance(data, (bytes, bytearray)) and len(data) >= 8, 'COMPOSER_LANG_FORMAT')
    total, count = struct.unpack_from('<II', data, 0)
    require(total == len(data) - 4 and count <= min(100000, (len(data) - 8) // 4), 'COMPOSER_LANG_FORMAT')
    pos = 8
    rows = []
    for _ in range(count):
        at = pos
        require(pos + 2 <= len(data), 'COMPOSER_LANG_TRUNCATED')
        klen, = struct.unpack_from('<H', data, pos)
        pos += 2
        require(pos + klen + 2 <= len(data), 'COMPOSER_LANG_TRUNCATED')
        key = bytes(data[pos:pos + klen])
        pos += klen
        tlen, = struct.unpack_from('<H', data, pos)
        pos += 2
        byte_len = 2 * tlen
        require(pos + byte_len <= len(data), 'COMPOSER_LANG_TRUNCATED')
        text = bytes(data[pos:pos + byte_len]).decode('utf-16le')
        pos += byte_len
        rows.append((at, key, text))
    require(pos == len(data), 'COMPOSER_LANG_TRAILING')
    return rows


def _encode_lang(rows: list[tuple[int, bytes, str]]) -> bytes:
    try:
        import tree_tables as lang_mod
        if hasattr(lang_mod, 'encode_lang'):
            return bytes(lang_mod.encode_lang(rows))
    except ImportError:
        pass
    out = bytearray(struct.pack('<I', len(rows)))
    for _, key, text in rows:
        raw = text.encode('utf-16le')
        out.extend(len(key).to_bytes(2, 'little'))
        out.extend(key)
        out.extend((len(raw) // 2).to_bytes(2, 'little'))
        out.extend(raw)
    return struct.pack('<I', len(out)) + bytes(out)


def _catalog_layout(table: bytes) -> tuple[int, int, int, int, dict[bytes, bytes]]:
    """Inspeccionar el layout del catálogo templates/0xfdf27723 (1.6.1 puro vs 1.6.2/Frost162)."""
    require(isinstance(table, (bytes, bytearray)) and len(table) >= 8, 'COMPOSER_CATALOG_FORMAT')
    magic, count = struct.unpack_from('<II', table, 0)
    require(magic == 0xC0DEEEEF and 6292 <= count <= 65535, 'COMPOSER_CATALOG_PROFILE')
    records: dict[bytes, bytes] = {}
    pos = 8
    for _ in range(count):
        end = table.index(0, pos) + 1
        guid = bytes(table[end:end + 16])
        records[guid] = bytes(table[pos:end + 20])
        pos = end + 20
    require(len(records) == count and pos < len(table), 'COMPOSER_CATALOG_FORMAT')
    tree = pos
    ext_at = tree + 21873
    base_at = tree + 21857
    if (
        ext_at + 4 <= len(table)
        and table[ext_at - 9:ext_at] == b'Graphics\0'
    ):
        g_count = struct.unpack_from('<I', table, ext_at)[0]
        base_count = count - g_count
        if base_count in (6304, 6305):
            return base_count, 21873, tree, count, records
    if (
        base_at + 4 <= len(table)
        and table[base_at - 9:base_at] == b'Graphics\0'
    ):
        g_count = struct.unpack_from('<I', table, base_at)[0]
        if count - g_count == 6292:
            return 6292, 21857, tree, count, records
    raise RuntimeError('COMPOSER_CATALOG_DIRECTORY')


def is_extended_catalog(table: bytes) -> bool:
    """Devolver True si la tabla templates/0xfdf27723 usa la jerarquía 6304/6305 + 21873 (Frost162/1.6.2)."""
    base_count, offset, *_ = _catalog_layout(table)
    return offset == 21873 and base_count in (6304, 6305)


def extract_catalog_additions(table: bytes) -> tuple[list[tuple[str, str]], dict[str, int]]:
    """Extraer altas de la carpeta Graphics en templates/0xfdf27723 como (additions, kinds)."""
    base_count, offset, tree, count, records = _catalog_layout(table)
    graphics = tree + offset
    added_count, = struct.unpack_from('<I', table, graphics)
    require(added_count == count - base_count, 'COMPOSER_CATALOG_DIRECTORY')
    start = graphics + 4
    stop = start + 16 * added_count
    require(stop <= len(table), 'COMPOSER_CATALOG_DIRECTORY')
    additions: list[tuple[str, str]] = []
    kinds: dict[str, int] = {}
    for pos in range(start, stop, 16):
        guid_bytes = bytes(table[pos:pos + 16])
        rec = records[guid_bytes]
        name = rec[:-21].decode('ascii')
        kind, = struct.unpack_from('<I', rec, len(rec) - 4)
        guid_hex = guid_bytes.hex()
        additions.append((guid_hex, name))
        kinds[guid_hex] = kind
    return additions, kinds


def _parse_full_catalog(table: bytes) -> dict[str, Any]:
    """Parsear templates/0xfdf27723 completo (registros + árbol recursivo de carpetas)."""
    require(isinstance(table, (bytes, bytearray)) and len(table) >= 16, 'COMPOSER_CATALOG_FORMAT')
    magic, count = struct.unpack_from('<II', table, 0)
    require(magic == 0xC0DEEEEF and 1 <= count <= 65535, 'COMPOSER_CATALOG_PROFILE')
    entries: dict[str, dict[str, Any]] = {}
    pos = 8
    for _ in range(count):
        end = table.index(0, pos) + 1
        require(end + 20 <= len(table), 'COMPOSER_CATALOG_FORMAT')
        name = bytes(table[pos:end - 1]).decode('ascii')
        guid_hex = bytes(table[end:end + 16]).hex()
        kind, = struct.unpack_from('<I', table, end + 16)
        require(guid_hex not in entries, 'COMPOSER_CATALOG_DUPLICATE')
        entries[guid_hex] = {'name': name, 'key': guid_hex, 'kind': kind}
        pos = end + 20
    require(pos < len(table), 'COMPOSER_CATALOG_DIRECTORY')

    def read_folder(cursor: int, depth: int) -> tuple[dict[str, Any], int]:
        require(depth < 128 and cursor + 4 <= len(table), 'COMPOSER_CATALOG_DIRECTORY')
        nsize, = struct.unpack_from('<I', table, cursor)
        cursor += 4
        require(1 <= nsize <= 512 and cursor + nsize <= len(table) and table[cursor + nsize - 1] == 0,
                'COMPOSER_CATALOG_DIRECTORY')
        fname = bytes(table[cursor:cursor + nsize - 1]).decode('ascii')
        cursor += nsize
        require(cursor + 4 <= len(table), 'COMPOSER_CATALOG_DIRECTORY')
        kcnt, = struct.unpack_from('<I', table, cursor)
        cursor += 4
        require(kcnt <= count and cursor + 16 * kcnt <= len(table), 'COMPOSER_CATALOG_DIRECTORY')
        keys = [bytes(table[cursor + 16 * i:cursor + 16 * (i + 1)]).hex() for i in range(kcnt)]
        cursor += 16 * kcnt
        require(cursor + 4 <= len(table), 'COMPOSER_CATALOG_DIRECTORY')
        ccnt, = struct.unpack_from('<I', table, cursor)
        cursor += 4
        require(ccnt <= 16384, 'COMPOSER_CATALOG_DIRECTORY')
        children = []
        for _ in range(ccnt):
            child, cursor = read_folder(cursor, depth + 1)
            children.append(child)
        return {'name': fname, 'keys': keys, 'children': children}, cursor

    root, end_pos = read_folder(pos, 0)
    require(end_pos == len(table), 'COMPOSER_CATALOG_TRAILING')
    return {'entries': entries, 'root': root}


def _encode_full_catalog(doc: dict[str, Any]) -> bytes:
    """Serializar templates/0xfdf27723 preservando el orden canónico SimpleGUID::Cmp."""
    entries = doc['entries']
    require(len(entries) <= 65535, 'COMPOSER_CATALOG_LIMIT')
    ordered = sorted(entries.values(), key=lambda item: bytes.fromhex(item['key'])[::-1])
    out = bytearray(struct.pack('<II', 0xC0DEEEEF, len(ordered)))
    for item in ordered:
        out.extend(item['name'].encode('ascii') + b'\0')
        out.extend(bytes.fromhex(item['key']))
        out.extend(struct.pack('<I', item['kind']))

    def write_folder(node: dict[str, Any]) -> None:
        raw_name = node['name'].encode('ascii') + b'\0'
        out.extend(struct.pack('<I', len(raw_name)) + raw_name)
        out.extend(struct.pack('<I', len(node['keys'])))
        for k in node['keys']:
            out.extend(bytes.fromhex(k))
        out.extend(struct.pack('<I', len(node['children'])))
        for child in node['children']:
            write_folder(child)

    write_folder(doc['root'])
    return bytes(out)


def _merge_full_catalog(
    table: bytes,
    additions: list[tuple[str, str]],
    kinds: dict[str, int],
    folders: dict[str, str] | None = None,
) -> bytes:
    """Insertar entradas en carpetas arbitrarias de templates/0xfdf27723 con round-trip exacto."""
    doc = _parse_full_catalog(table)
    require(_encode_full_catalog(doc) == bytes(table), 'COMPOSER_CATALOG_BASE_ROUNDTRIP')
    entries = doc['entries']
    root = doc['root']
    root_name = root['name']
    modified_nodes: list[dict[str, Any]] = []

    for guid_low, name in additions:
        require(guid_low not in entries, 'MESH_CATALOG_CONFLICT')
        raw_folder = (folders or {}).get(guid_low) or f'{root_name}/Graphics'
        parts = [p for p in raw_folder.strip('/').split('/') if p]
        require(bool(parts) and all(p.isascii() and '\0' not in p for p in parts), 'COMPOSER_CATALOG_FOLDER')
        if parts[0].lower() == root_name.lower():
            parts = parts[1:]
        node = root
        for part in parts:
            found = next((c for c in node['children'] if c['name'].lower() == part.lower()), None)
            if found is None:
                found = {'name': part, 'keys': [], 'children': []}
                node['children'].append(found)
                node['children'].sort(key=lambda c: c['name'].encode('ascii').lower())
            node = found
        folder_names = {entries[k]['name'].lower() for k in node['keys'] if k in entries}
        require(name.lower() not in folder_names, 'MESH_CATALOG_CONFLICT')
        entries[guid_low] = {'name': name, 'key': guid_low, 'kind': kinds.get(guid_low, 1)}
        node['keys'].append(guid_low)
        if node not in modified_nodes:
            modified_nodes.append(node)

    for node in modified_nodes:
        node['keys'].sort(key=lambda k: entries[k]['name'].encode('ascii').lower())

    out = _encode_full_catalog(doc)
    require(_encode_full_catalog(_parse_full_catalog(out)) == out, 'COMPOSER_CATALOG_ROUNDTRIP')
    return out


def _invoke_loader(loader: Callable[..., bytes], family: str, ident: int) -> bytes:
    """Invocar loader(family, ident) o loader() según la aridad declarada."""
    sig = inspect.signature(loader)
    positional = [
        p for p in sig.parameters.values()
        if p.kind in (inspect.Parameter.POSITIONAL_ONLY, inspect.Parameter.POSITIONAL_OR_KEYWORD)
    ]
    has_varargs = any(p.kind == inspect.Parameter.VAR_POSITIONAL for p in sig.parameters.values())
    if has_varargs or len(positional) >= 2:
        data = loader(family, ident)
    elif len(positional) == 1:
        data = loader(ident)
    else:
        data = loader()
    require(isinstance(data, (bytes, bytearray)), 'COMPOSER_LOADER_TYPE')
    return bytes(data)


def frost162_profile(resources):
    """Reconocer las bases que consumen los adaptadores tras validar todos los resultados."""
    results={(r['family'],r['key']):r['result'] for r in resources}
    required={
        ('common','3f9580a7'):'fd8fe0c342ec5437a67b010ec5eabc52d12696f79a67ab34d380b4beb4cb9089',
        ('common','7ba8d72d'):'c97759b3ca37576dec63bc5320f31162ca6add2d1ce23df428df375626c49a0f',
        ('templates','fdf27723'):'aa43a24d55fa82be31d878a9d6f257a29fa4c7cb5dd6d85a237550a93e7753f4',
    }
    if all(results.get(key)==value for key,value in required.items()):
        return 'Frost162/1'


def is_frost162_report(report):
    return (not api.platform_io and len(report)==1 and report[0].get('id')=='frost162'
            and report[0].get('profile')=='Frost162/1'
            and isinstance(report[0].get('sha256'),str)
            and bool(re.fullmatch(r'[0-9a-f]{64}',report[0]['sha256'])))


class SessionComposer:
    """Bus determinista en memoria para componer múltiples mods en una única pareja *_001."""

    def __init__(
        self,
        payload: dict[str, dict[int, bytes]] | None = None,
        *,
        provider: Any = None,
        base_updates: Any = None,
    ) -> None:
        self.provider = provider
        self.payload: dict[str, dict[int, bytes]] = payload if payload is not None else {}
        self.base_cache: dict[tuple[str, int], bytes] = {}
        self.claims: dict[tuple[str, str], str] = {}
        self.byte_ranges: dict[tuple[str, int], list[tuple[int, int, str]]] = {}
        self.layer_meta: dict[tuple[str, int], dict[str, Any]] = {}
        self.base_updates: dict[str, dict[int, bytes]] = {}
        self.base_update_texts: dict[int, dict[bytes, tuple[str | None, str]]] = {}
        self.base_update_report: list[dict[str, Any]] = []
        self.base_update_records: dict[tuple[str, int], dict[str, Any]] = {}
        self.frost162_active: bool = False
        self._composition_inputs = None
        self.ui_requests: dict[str, list[Any]] = {'scenario_groups': [], 'sheets': [], 'menus': []}
        self.report: dict[str, Any] = {}
        if base_updates is not None:
            self.register_base_updates(base_updates)

    def register_base_updates(
        self,
        layer: Any = None,
        *,
        protected: dict[str, dict[int, bytes]] | None = None,
        texts: dict[int, dict[bytes, tuple[str | None, str]]] | None = None,
        report: list[dict[str, Any]] | None = None,
        records: dict[tuple[str, int], dict[str, Any]] | None = None,
        seed_payload: bool = False,
    ) -> None:
        """Registrar la capa base de actualización (Frost162) preservando acceso a 1.6.1 puro."""
        if layer is not None:
            if isinstance(layer, tuple) and len(layer) == 3:
                l_prot, l_texts, l_report = layer
                if records is None:
                    records = getattr(layer, 'records', None)
                if protected is None:
                    protected = l_prot
                if texts is None:
                    texts = l_texts
                if report is None:
                    report = l_report
            elif isinstance(layer, dict):
                if protected is None:
                    protected = layer
            else:
                raise RuntimeError('COMPOSER_INVALID_BASE_UPDATES')

        if protected:
            for family, entries in protected.items():
                fam = _norm_family(family)
                dest = self.base_updates.setdefault(fam, {})
                for key, body in entries.items():
                    _, ident = _check_target(fam, key)
                    require(isinstance(body, (bytes, bytearray)), 'COMPOSER_INVALID_BODY')
                    dest[ident] = bytes(body)
        if texts:
            for lang_id, mapping in texts.items():
                ident = _norm_key(lang_id)
                protected_keys = self.base_update_texts.setdefault(ident, {})
                known = None
                for raw_key, change in mapping.items():
                    key = raw_key.encode('utf-8') if isinstance(raw_key, str) else raw_key
                    claim_key = f'{ident:08x}:{key.decode("utf-8")}'
                    slot = ('l10n', _token(claim_key))
                    previous = self.claims.get(slot)
                    if previous is not None and previous != 'frost162':

                        if known is None:
                            current = self.payload.get('localizations', {}).get(ident)
                            known = {k:v for _,k,v in _parse_lang(current)} if current is not None else {}
                        if known.get(key) != change[1]:
                            raise ModConflictError('l10n', slot[1], 'frost162', previous, _encoded=True)
                    self.claims[slot] = 'frost162'
                    protected_keys[key] = change
        if report is not None:
            self.base_update_report = [dict(item) for item in report]
        if records:
            for (family, key), meta in records.items():
                fam, ident = _check_target(family, key)
                self.base_update_records[(fam, ident)] = dict(meta)
                if 'base_bytes' in meta:
                    self.base_cache.setdefault((fam, ident), meta['base_bytes'])

        self.frost162_active = is_frost162_report(self.base_update_report)

        if seed_payload and protected:
            for item in self.base_update_report:
                if 'id' in item:
                    self.claim('update:id', str(item['id']), str(item['id']), allow_same_owner=True)
            for fam, entries in self.base_updates.items():
                for ident, body in entries.items():
                    self.put_member(
                        fam,
                        ident,
                        body,
                        allow_replace=True,
                        owner='frost162',
                        mode='BASE_UPDATE',
                        based_on_update=True,
                    )

    @contextmanager
    def composing_updates(self):
        """Acotar a un productor las lecturas encadenadas de FrostTrees y FrostMenu."""
        previous = self._composition_inputs
        self._composition_inputs = set()
        try:
            yield
        finally:
            self._composition_inputs = previous

    def is_updated_input(self, family, ident, body):
        updated = self.base_updates.get(family, {}).get(ident)
        if updated is None:
            return False
        meta = self.layer_meta.get((family, ident), {})
        return body == updated or (meta.get('based_on_update') is True and meta['sha256'] == api.sha(body))

    def has_base_update(self, family: str, key: int | str) -> bool:
        fam, ident = _check_target(family, key)
        return ident in self.base_updates.get(fam, {})

    def get_base_member(
        self,
        family: str,
        key: int | str,
        loader: Callable[..., bytes] | None = None,
    ) -> bytes:
        """Devolver siempre el binario original inmutable (1.6.1 puro), cacheado en base_cache."""
        fam, ident = _check_target(family, key)
        cache_key = (fam, ident)
        if cache_key in self.base_cache:
            return self.base_cache[cache_key]
        if loader is not None:
            data = _invoke_loader(loader, fam, ident)
        elif self.provider is not None:
            data = bytes(self.provider.read_member(fam, ident))
        else:
            raise RuntimeError(f'COMPOSER_NO_LOADER {fam}/{ident:08x}')
        self.base_cache[cache_key] = data
        return data

    def get_updated_member(
        self,
        family: str,
        key: int | str,
        loader: Callable[..., bytes] | None = None,
    ) -> bytes:
        """Devolver el estado parcheado por Frost162 si existe; si no, el 1.6.1 puro."""
        fam, ident = _check_target(family, key)
        updated = self.base_updates.get(fam, {}).get(ident)
        if updated is not None:
            return updated
        return self.get_base_member(fam, ident, loader=loader)

    def get_member(
        self,
        family: str,
        key: int | str,
        loader: Callable[..., bytes] | None = None,
    ) -> bytes:
        """Resolver estado acumulativo: payload -> base_updates (Frost162) -> base 1.6.1."""
        fam, ident = _check_target(family, key)
        current = self.payload.get(fam, {}).get(ident)
        if current is None:
            current = self.get_updated_member(fam, ident, loader)
        if self._composition_inputs is not None and self.is_updated_input(fam, ident, current):
            self._composition_inputs.add((fam, ident))
        return current

    def put_member(
        self,
        family: str,
        key: int | str,
        body: bytes | bytearray,
        *,
        allow_replace: bool = False,
        owner: str | None = None,
        mode: str = 'STRUCTURAL_CODEC',
        is_new: bool = False,
        delta_bytes: int = 0,
        based_on_update: bool = False,
    ) -> int:
        """Publicar un miembro en payload verificando límites, reservados y reemplazo explícito."""
        fam, ident = _check_target(family, key)
        require(isinstance(body, (bytes, bytearray)), 'COMPOSER_INVALID_BODY')
        data = bytes(body)
        limit = _slot_limit(fam)
        require(len(data) <= limit and (len(data) > 0 or fam == 'scenes'), f'COMPOSER_SIZE_LIMIT {fam}/{ident:08x}')
        dest = self.payload.setdefault(fam, {})
        meta_key = (fam, ident)
        owner_name = owner or 'session'
        if ident in dest and not allow_replace:
            prev_owner = self.layer_meta.get(meta_key, {}).get('owner', 'unknown')
            raise ModConflictError('member', f'{fam}/{ident:08x}', prev_owner, owner_name)
        if is_new and self.provider is not None and hasattr(self.provider, 'list_stock_ids'):
            require(ident not in self.provider.list_stock_ids(fam), f'COMPOSER_STOCK_COLLISION {fam}/{ident:08x}')
        dest[ident] = data
        prev_meta = self.layer_meta.get(meta_key)
        owners = list(prev_meta['owners']) if prev_meta else []
        if owner_name not in owners:
            owners.append(owner_name)
        modes = list(prev_meta['modes']) if prev_meta else []
        modes.append(mode)
        if self._composition_inputs is not None and meta_key in self._composition_inputs:
            self._composition_inputs.remove(meta_key)
            if mode in ('STRUCTURAL_CODEC', 'UI_RECIPE_MERGE'):
                based_on_update = True
        self.layer_meta[meta_key] = {
            'owner': owner_name,
            'owners': owners,
            'modes': modes,
            'bytes': len(data),
            'delta_bytes': delta_bytes,
            'is_new': is_new if prev_meta is None else prev_meta['is_new'],
            'based_on_update': based_on_update,
            'sha256': api.sha(data),
        }
        return ident

    def ui_panel(self, ident: int, stock: dict, parse: Callable, serialize: Callable) -> dict:
        """Editar la receta acumulada sin contaminar las fuentes de clonación originales."""
        raw = self.get_member('templates', ident, lambda *_: serialize(stock))
        tree = parse(raw)
        require(serialize(tree) == raw, 'MENU_ROUNDTRIP')
        return tree

    def put_ui_panel(self, ident: int, body: bytes, owners: Iterable[str]) -> None:
        """Una sola receta por panel, con todos los autores de sus nodos."""
        contributors = list(dict.fromkeys(owners))
        previous = self.layer_meta.get(('templates', ident), {}).get('owners', [])
        self.put_member('templates', ident, body, owner=contributors[-1],
                        mode='UI_RECIPE_MERGE', allow_replace=True)
        meta = self.layer_meta['templates', ident]
        meta['owners'] = list(dict.fromkeys(previous + contributors))

    def add_ui_texture(self, virtual_path: str, body: bytes, owner: str, stock_ids: set[int]) -> int:
        """Una textura idéntica puede compartirse. Una imagen distinta no puede sustituirla."""
        ident = _murmur2(virtual_path.lower().encode('ascii'))
        require(ident not in stock_ids, 'FROSTUI_ID_CONFLICT')
        key = f'{ident:08x}'
        current = self.payload.get('textures-s3', {}).get(ident)
        if current is None:
            current = self.base_updates.get('textures-s3', {}).get(ident)
        if current is None:
            self.claim('ui:texture', key, owner)
            return self.register_new_member('textures-s3', virtual_path, body, owner, stock_ids=stock_ids)
        meta = self.layer_meta.get(('textures-s3', ident), {})
        previous = meta.get('owner', 'frost162' if self.has_base_update('textures-s3', ident) else 'session')
        if current != body:
            raise ModConflictError('ui:texture', key, previous, owner)
        if ('ui:texture', key) not in self.claims:
            self.claim('ui:texture', key, previous)
        if 'owners' in meta and owner not in meta['owners']:
            meta['owners'].append(owner)
        return ident

    def claim(self, domain: str, key: str, owner: str, *, allow_same_owner: bool = False) -> str:
        """Reclamar propiedad atómica de (domain, key); lanza MOD_CONFLICT en colisión."""
        dom_tok = _token(domain)
        key_tok = _token(key)
        owner_tok = _token(owner)
        slot = (dom_tok, key_tok)
        if slot in self.claims:
            prev = self.claims[slot]
            if prev == owner_tok and allow_same_owner:
                return owner_tok
            raise ModConflictError(dom_tok, key_tok, prev, owner_tok, _encoded=True)
        self.claims[slot] = owner_tok
        return owner_tok

    def claim_range(
        self,
        family: str,
        key: int | str,
        start: int,
        end: int,
        owner: str,
    ) -> tuple[int, int]:
        """Reclamar intervalo [start, end) en coordenadas base 1.6.1 detectando solapes."""
        fam, ident = _check_target(family, key)
        require(type(start) is int and type(end) is int and 0 <= start <= end, 'COMPOSER_INVALID_RANGE')
        owner_tok = _token(owner)
        ranges = self.byte_ranges.setdefault((fam, ident), [])
        for a, b, prev_owner in ranges:
            first_start, first_end, second_start, second_end = (
                (a, b, start, end) if (a, b) <= (start, end) else (start, end, a, b)
            )
            disjoint = first_start < second_start and first_end <= second_start
            if not disjoint:
                ov_start = max(start, a)
                ov_end = min(end, b)
                if ov_end < ov_start:
                    ov_start = ov_end = max(start, a)
                raise ModConflictError('bytes', f'{fam}/{ident:08x}:{ov_start}..{ov_end}',
                                       prev_owner, owner_tok, _encoded=True)
        ranges.append((start, end, owner_tok))
        return start, end

    def merge_lang(
        self,
        lang_id: int | str,
        updates: dict[bytes | str, str],
        owner: str,
        base_loader: Callable[..., bytes] | None,
        *,
        additions: Iterable[bytes | str] | None = None,
        allow_same_owner: bool = False,
        force: bool = False,
    ) -> bytes:
        """Fusión clave a clave multi-idioma en localizations/<lang_id> con round-trip verificado."""
        ident = _norm_key(lang_id)
        require(isinstance(updates, dict), 'COMPOSER_LANG_UPDATES')
        norm_updates: dict[bytes, str] = {}
        for raw_key, text in updates.items():
            if isinstance(raw_key, str):
                bkey = raw_key.encode('utf-8')
            elif isinstance(raw_key, bytes):
                bkey = raw_key
                bkey.decode('utf-8')
            else:
                raise RuntimeError('COMPOSER_LANG_KEY')
            require(bool(bkey) and len(bkey) <= 65535 and b'\0' not in bkey, 'COMPOSER_LANG_KEY')
            require(isinstance(text, str) and '\0' not in text and len(text.encode('utf-16le')) <= 131070,
                    'COMPOSER_LANG_TEXT')
            norm_updates[bkey] = text

        if not norm_updates:
            return self.get_member('localizations', ident, base_loader)

        owner_tok = _token(owner)
        protected = self.base_update_texts.get(ident, {})
        for bkey in sorted(norm_updates):
            claim_key = f'{ident:08x}:{bkey.decode("utf-8")}'
            if bkey in protected:
                if norm_updates[bkey] != protected[bkey][1]:
                    raise ModConflictError('l10n', claim_key, 'frost162', owner)
                continue
            if force:
                self.claims[(_token('l10n'), _token(claim_key))] = owner_tok
            else:
                self.claim('l10n', claim_key, owner, allow_same_owner=allow_same_owner)

        current = self.get_member('localizations', ident, base_loader)
        rows = _parse_lang(current)
        existing_keys = [k for _, k, _ in rows]
        require(len(set(existing_keys)) == len(existing_keys), 'COMPOSER_LANG_DUPLICATE_BASE')
        require(_encode_lang(rows) == current, 'COMPOSER_LANG_BASE_ROUNDTRIP')

        existing_set = set(existing_keys)
        if additions is not None:
            add_set = {k.encode('utf-8') if isinstance(k, str) else k for k in additions}
            require(norm_updates.keys() - add_set <= existing_set, 'COMPOSER_LANG_UNKNOWN_KEY')
            new_keys = add_set - existing_set
            require(new_keys <= norm_updates.keys(), 'COMPOSER_LANG_MISSING_ADDITION')
        else:
            new_keys = norm_updates.keys() - existing_set

        merged_rows = [(at, k, norm_updates.get(k, v)) for at, k, v in rows]
        if new_keys:
            merged_rows.extend((0, k, norm_updates[k]) for k in sorted(new_keys))
            merged_rows.sort(key=lambda row: row[1])

        out = _encode_lang(merged_rows)
        require(0 < len(out) <= LIMIT, 'COMPOSER_LANG_SIZE')
        reparsed = _parse_lang(out)
        require(_encode_lang(reparsed) == out, 'COMPOSER_LANG_ROUNDTRIP')
        verified = {k: v for _, k, v in reparsed}
        require(all(verified.get(k) == v for k, v in norm_updates.items()), 'COMPOSER_LANG_VERIFY')

        self.put_member(
            'localizations',
            ident,
            out,
            allow_replace=True,
            owner=owner,
            mode='LOCALIZATION_MERGE',
            based_on_update=(self.is_updated_input('localizations', ident, current)
                             or (bool(protected) and all(verified.get(k) == v for k, (_, v) in protected.items()))),
            delta_bytes=len(out) - len(current),
        )
        return out

    def merge_template_catalog(
        self,
        additions: list[tuple[str, str]],
        kinds: dict[str, int] | None,
        owner: str,
        base_loader: Callable[..., bytes] | None,
        *,
        windows: bool = False,
        folders: dict[str, str] | None = None,
    ) -> bytes:
        """Fusión acumulativa de templates/0xfdf27723 con reclamo de GUID y nombre."""
        import frostmesh
        require(isinstance(additions, (list, tuple)), 'COMPOSER_CATALOG_ADDITIONS')
        if not additions:
            return self.get_member('templates', CATALOG_ID, base_loader)

        norm_additions: list[tuple[str, str]] = []
        norm_kinds: dict[str, int] = {}
        norm_folders: dict[str, str] = {}
        if kinds:
            for g, k in kinds.items():
                require(isinstance(g, str) and bool(HEX32.fullmatch(g)) and type(k) is int,
                        'COMPOSER_CATALOG_KIND')
                norm_kinds[g.lower()] = k
        if folders:
            for g, fpath in folders.items():
                require(isinstance(g, str) and bool(HEX32.fullmatch(g))
                        and isinstance(fpath, str) and bool(fpath) and fpath.isascii() and '\0' not in fpath,
                        'COMPOSER_CATALOG_FOLDER')
                norm_folders[g.lower()] = fpath.strip('/')

        for item in additions:
            require(isinstance(item, (list, tuple)) and len(item) == 2, 'COMPOSER_CATALOG_ITEM')
            guid, name = item
            require(isinstance(guid, str) and bool(HEX32.fullmatch(guid)), 'COMPOSER_CATALOG_GUID')
            require(isinstance(name, str) and bool(name) and name.isascii() and '\0' not in name,
                    'COMPOSER_CATALOG_NAME')
            guid_low = guid.lower()
            folder_for_guid = norm_folders.get(guid_low)
            if folder_for_guid and folder_for_guid.lower() not in ('graphics', 'templates/graphics'):
                claim_name = f'{folder_for_guid.lower()}/{name.lower()}'
            else:
                claim_name = name.lower()
            self.claim('catalog:guid', guid_low, owner)
            self.claim('catalog:name', claim_name, owner)
            norm_additions.append((guid_low, name))

        current = self.get_member('templates', CATALOG_ID, base_loader)
        if norm_folders:
            updated = _merge_full_catalog(current, norm_additions, norm_kinds, folders=norm_folders)
        else:
            try:
                use_extended = bool(windows) or is_extended_catalog(current)
                updated = frostmesh.catalog(current, norm_additions, norm_kinds, windows=use_extended)
            except RuntimeError:
                updated = _merge_full_catalog(current, norm_additions, norm_kinds, folders=None)
        self.put_member(
            'templates',
            CATALOG_ID,
            updated,
            allow_replace=True,
            owner=owner,
            mode='CATALOG_MERGE',
            based_on_update=self.is_updated_input('templates', CATALOG_ID, current),
            delta_bytes=len(updated) - len(current),
        )
        return updated

    merge_catalog = merge_template_catalog

    def register_new_member(
        self,
        family: str,
        virtual_path: str,
        data: bytes | bytearray,
        owner: str,
        *,
        stock_ids: set[int] | frozenset[int] | None = None,
    ) -> int:
        """Registrar un miembro nuevo por ruta virtual verificando ausencia en stock."""
        fam = _norm_family(family)
        require(isinstance(virtual_path, str) and bool(virtual_path) and virtual_path.isascii(),
                'COMPOSER_VIRTUAL_PATH')
        ident = _murmur2(virtual_path.lower().encode('ascii'))
        if stock_ids is not None:
            require(ident not in stock_ids, f'COMPOSER_STOCK_COLLISION {fam}/{ident:08x}')
        self.claim('vfs:new_member', f'{fam}/{ident:08x}', owner)
        self.put_member(
            fam,
            ident,
            data,
            allow_replace=False,
            owner=owner,
            mode='FULL_REPLACE',
            is_new=True,
            delta_bytes=len(data),
        )
        return ident
