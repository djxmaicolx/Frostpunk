'Numeric gameplay presets. Requires the session lock and a closed game.'
import json
import os
from pathlib import Path
import re
import struct
import tempfile
import zlib

import integration as api

HEADER = b'\x00\x02\x01'
ENTRY = struct.Struct('<IQQQB')
SESSION = 'Runtime/GameplaySession'
PLAN = 'Mods/Gameplay.json'
LIMIT = 8 * 1024 * 1024
require = api.require


def select(plan, profile):
    require(isinstance(plan, dict) and set(plan) == {'schema','profile','mods'}
            and plan['schema'] == 'FrostGameplay/1' and plan['profile'] == api.identity(profile),
            'GAMEPLAY_PROFILE_MISMATCH')
    mods = plan['mods']
    require(isinstance(mods, dict) and len(mods) <= 64, 'GAMEPLAY_INVALID_MODS')
    selected, owners = {}, {}
    for owner, spec in mods.items():
        require(re.fullmatch('[a-z][a-z0-9_]{0,63}', owner) and isinstance(spec, dict)
                and set(spec) == {'enabled','changes'} and type(spec['enabled']) is bool
                and isinstance(spec['changes'], dict), 'GAMEPLAY_INVALID_MOD')
        if not spec['enabled']:
            continue
        require(spec['changes'], 'GAMEPLAY_EMPTY_MOD')
        for field, value in spec['changes'].items():
            require(field in profile['fields'], 'GAMEPLAY_UNKNOWN_FIELD')
            if field in owners:
                raise ValueError('GAMEPLAY_CONFLICT '+owners[field]+' '+owner+' '+field)
            key, offset, fmt, base = profile['fields'][field]
            require(type(value) in (int,float) and 0 < value <= 16777215, 'GAMEPLAY_RANGE')
            if fmt == '<i':
                require(int(value) == value, 'GAMEPLAY_INTEGER')
                value = int(value)
            else:
                require(fmt == '<f' and value >= 2**-126, 'GAMEPLAY_FLOAT')
            selected.setdefault(key, []).append((offset,fmt,base,value))
            owners[field] = owner
    return selected, sorted(set(owners.values()))


def members(framework, profile, selected):
    'Read the verified edition directly without an F4 runtime dependency.'
    repo = api.safe_path(framework, 'Repository')
    resources = framework.parent/'Frostpunk.app/Contents/Resources'
    result = {}
    for family in ('common','templates'):
        keys = {int(k,16): k for k in selected if profile['members'][k][0] == family}
        if not keys:
            continue
        idx, dat = (resources/(family+ext) for ext in ('.idx','.dat'))
        require(dat.resolve(strict=True) == dat and (repo/dat.name).resolve(strict=True) == dat,
                'GAMEPLAY_INVALID_DAT')
        index = api.read_verified(idx)[0]
        require(api.sha(index) == profile['indices'][family] and index.startswith(HEADER),
                'GAMEPLAY_INVALID_INDEX')
        local = repo/idx.name
        require((local.is_symlink() and local.resolve(strict=True) == idx) or
                (family == 'common' and not local.is_symlink() and api.read_verified(local)[0] == index),
                'GAMEPLAY_INVALID_REPOSITORY')
        payload = {}
        with dat.open('rb') as stream:
            for ident, size, expanded, offset, flag in ENTRY.iter_unpack(index[11:]):
                if ident not in keys:
                    continue
                require(ident not in payload and flag == 1 and 0 < size <= LIMIT
                        and 0 < expanded <= LIMIT, 'GAMEPLAY_INVALID_MEMBER')
                key = keys[ident]
                stream.seek(offset)
                raw = stream.read(size)
                require(len(raw) == size and api.sha(raw) == profile['members'][key][2],
                        'GAMEPLAY_CHANGED_STREAM')

                codec = zlib.decompressobj(31)
                raw = codec.decompress(raw, expanded+1)
                require(not codec.unused_data and not codec.unconsumed_tail, 'GAMEPLAY_INVALID_GZIP')
                require(len(raw) == expanded and api.sha(raw) == profile['members'][key][1],
                        'GAMEPLAY_CHANGED_BASE')
                body = bytearray(raw)
                for pos, fmt, before, after in selected[key]:
                    require(struct.unpack_from(fmt,body,pos)[0] == before, 'GAMEPLAY_INVALID_BASE_VALUE')
                    struct.pack_into(fmt,body,pos,after)
                payload[ident] = bytes(body)
        require(payload.keys() == keys.keys(), 'GAMEPLAY_MISSING_MEMBER')
        result[family] = payload
    return result


def pack(payload):
    data = bytearray()
    index = bytearray(HEADER + struct.pack('<Q', len(payload)))
    for ident, body in sorted(payload.items()):
        codec = zlib.compressobj(9,zlib.DEFLATED,31)
        compressed = codec.compress(body)+codec.flush()
        index.extend(ENTRY.pack(ident,len(compressed),len(body),len(data),1))
        data.extend(compressed)
    require(len(data) <= LIMIT, 'GAMEPLAY_SIZE_LIMIT')
    return bytes(data), bytes(index)


def compose(payload, previous):
    'Preserve HUD and bootstrap blocks and sort the index by hash.'
    extra, index = pack(payload)
    if not previous:
        return extra, index
    data, original = previous
    require(original.startswith(HEADER) and len(original) >= 11 and
            len(original) == 11 + ENTRY.size * int.from_bytes(original[3:11], 'little'),
            'GAMEPLAY_INVALID_OVERLAY')
    rows = list(ENTRY.iter_unpack(original[11:]))
    ids = {row[0] for row in rows}
    require(rows and len(ids) == len(rows) and all(0 < size <= len(data)-offset
            for _, size, _, offset, _ in rows), 'GAMEPLAY_INVALID_OVERLAY')
    require(ids.isdisjoint(payload), 'GAMEPLAY_MEMBER_CONFLICT')
    require(len(data)+len(extra) <= LIMIT, 'GAMEPLAY_SIZE_LIMIT')
    rows.extend((key, size, expanded, offset+len(data), flag)
                for key, size, expanded, offset, flag in ENTRY.iter_unpack(index[11:]))
    return (data+extra, HEADER + struct.pack('<Q', len(rows)) +
            b''.join(ENTRY.pack(*row) for row in sorted(rows)))


def identity(path, digest):
    info = path.lstat()
    return [info.st_dev, info.st_ino, info.st_mode, digest]


def slots(framework, payloads):

    repo = api.safe_path(framework, 'Repository')
    files, originals = {}, {}
    for family, payload in payloads.items():
        require(family in ('templates','common') and payload and
                not any(repo.glob(family+'_00[23].*')), 'GAMEPLAY_PRIORITY_CONFLICT')
        paths = [repo/(family+'_001.'+ext) for ext in ('dat','idx')]
        pair = []
        if family == 'common' or any(os.path.lexists(p) for p in paths):
            if family == 'common':
                package = api.read_json(framework/'Tools/Package.json')
                hashes = [package['files']['Repository/'+p.name]['sha256'] for p in paths]
            else:
                journal = api.read_json(api.safe_path(framework,'Runtime/MenuResources.json'),0o600)
                require(journal['schema'] in (1,2) and len(journal['pairs']) == 1, 'GAMEPLAY_PENDING_MENU')
                hashes = journal['pairs'][0][:2]
            require(len(hashes)==2, 'GAMEPLAY_INVALID_OVERLAY')
            for path, digest in zip(paths, hashes):
                blob, record = api.read_verified(path,max_bytes=LIMIT)
                require(record['sha256']==digest, 'GAMEPLAY_SLOT_CHANGED')
                originals[path.name] = identity(path, digest)
                pair.append(blob)
        files.update((p.name, blob) for p, blob in zip(paths, compose(payload, pair)))
    return files, originals


def check_original(path, expected, links=1):
    require(path.is_file() and not path.is_symlink() and path.stat().st_nlink==links
            and path.stat().st_size <= LIMIT and identity(path,api.sha(path.read_bytes()))==expected,
            'GAMEPLAY_ORIGINAL_CHANGED')


def inspect_session(framework, complete):
    stage = api.safe_path(framework, SESSION)
    repo = api.safe_path(framework, 'Repository')
    doc = api.read_json(stage/'files.json',0o600)
    require(isinstance(doc,dict), 'GAMEPLAY_INVALID_JOURNAL')

    legacy = 'schema' not in doc
    if legacy:
        files, originals = doc, {}
    else:
        require(doc.get('schema')==2 and isinstance(doc.get('files'),dict)
                and isinstance(doc.get('originals'),dict), 'GAMEPLAY_INVALID_JOURNAL')
        files, originals = doc['files'], doc['originals']
    names = set(files)
    allowed = r'(common_002|templates_00[12])\.(dat|idx)' if legacy else r'(common|templates)_001\.(dat|idx)'
    def paired(keys):
        return all(Path(n).with_suffix(ext).name in keys for n in keys for ext in ('.idx','.dat'))
    require(len(names) in (2,4) and all(re.fullmatch(allowed,n) for n in names)
            and paired(names) and originals.keys() <= names and paired(originals),
            'GAMEPLAY_INVALID_PATH')
    actual = {p.name for p in stage.iterdir()}
    require(names|{'files.json'} <= actual <= names|{'files.json'}|{'old-'+n for n in originals},
            'GAMEPLAY_UNKNOWN_FILES')
    linked = []
    for name,digest in files.items():
        src, dst = api.safe_path(stage,name), api.safe_path(repo,name)
        present = os.path.lexists(dst)
        active = present and dst.samefile(src)
        require((not complete or active) and src.is_file() and src.stat().st_size <= LIMIT
                and src.stat().st_nlink == 1+int(active) and api.sha(src.read_bytes())==digest,
                'GAMEPLAY_OWNERSHIP_CONFLICT')
        restored = present and not active
        if name in originals:
            old = api.safe_path(stage,'old-'+name)
            if os.path.lexists(old):
                check_original(old, originals[name], 1+int(restored))
                require(not restored or dst.samefile(old), 'GAMEPLAY_OCCUPIED')
            else:
                require(restored, 'GAMEPLAY_ORIGINAL_MISSING')
                check_original(dst, originals[name])
        else:
            require(not restored, 'GAMEPLAY_OCCUPIED')
        if active:
            linked.append(dst)
    return linked, originals


def verify_links(framework, complete):
    return inspect_session(framework,complete)[0]


def recover(framework):
    stage = api.safe_path(framework, SESSION)
    if not os.path.lexists(stage):
        return False
    repo = api.safe_path(framework, 'Repository')
    linked, originals = inspect_session(framework, False)
    for path in sorted(linked,key=lambda p:p.suffix,reverse=True):
        require(not path.is_symlink() and path.samefile(stage/path.name), 'GAMEPLAY_CHANGED')
        path.unlink()

    for name in sorted(originals,key=lambda n:Path(n).suffix):
        old, dst = stage/('old-'+name), repo/name
        if os.path.lexists(old):
            if not os.path.lexists(dst):
                os.link(old,dst)
            require(not dst.is_symlink() and dst.samefile(old), 'GAMEPLAY_OCCUPIED')
            check_original(old, originals[name], 2)
            old.unlink()
        check_original(dst, originals[name])
    with tempfile.TemporaryDirectory(dir=stage.parent) as tmp:
        stage.rename(Path(tmp)/'retired')
    return True


def publish(framework, files, originals):
    stage = api.safe_path(framework, SESSION)
    repo = api.safe_path(framework, 'Repository')
    require(not os.path.lexists(stage), 'GAMEPLAY_RECOVERY_REQUIRED')
    with tempfile.TemporaryDirectory(dir=stage.parent) as tmp:
        folder = Path(tmp)/'stage'
        folder.mkdir(mode=0o700)
        journal = dict(schema=2,files={n:api.sha(b) for n,b in files.items()},originals=originals)
        for name, blob in {**files,'files.json':json.dumps(journal).encode()}.items():
            with (folder/name).open('xb') as stream:
                os.fchmod(stream.fileno(),0o600)
                stream.write(blob)
                stream.flush()
                os.fsync(stream.fileno())
        folder.rename(stage)
    try:
        inspect_session(framework,False)
        for name in sorted(originals,key=lambda n:Path(n).suffix,reverse=True):
            check_original(repo/name, originals[name])
            (repo/name).rename(stage/('old-'+name))
        for name in sorted(files,key=lambda n:Path(n).suffix):
            os.link(stage/name,repo/name)
        verify_links(framework, True)
    except (OSError,ValueError,RuntimeError):
        recover(framework)
        raise


def prepare(framework, menu_status):
    if not os.path.lexists(framework/PLAN):
        return None
    path = api.safe_path(framework, PLAN)
    try:
        plan = api.parse_json(api.read_verified(path,max_bytes=131072)[0])
        profile = api.read_json(Path(__file__).with_name('GameplayProfile.json'))
        selected, mods = select(plan, profile)
        if not selected:
            return None
        require(menu_status != 'BLOCKED', 'GAMEPLAY_MENU_BLOCKED')
        files, originals = slots(framework, members(framework, profile, selected))
        publish(framework, files, originals)
        return dict(mods=mods, fields=sum(map(len,selected.values())), files=sorted(files),
                    plan_sha256=api.identity(plan), merged=sorted(originals))
    except (KeyError,TypeError,RecursionError,struct.error,zlib.error) as error:
        raise ValueError('GAMEPLAY_INVALID_DATA') from error
