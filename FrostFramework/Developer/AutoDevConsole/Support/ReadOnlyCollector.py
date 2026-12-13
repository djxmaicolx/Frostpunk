#!/usr/bin/env python3
'Collect static information about the in-game console without running Frostpunk.'
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import uuid
import zipfile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
MAX_SMALL = 1024 * 1024
SDL_SYMBOLS = (
    'SDL_GetVersion', 'SDL_GetRevision', 'SDL_GetWindowWMInfo',
    'SDL_GetKeyboardFocus', 'SDL_GetMouseFocus', 'SDL_GetWindowFromID',
    'SDL_GetWindowID', 'SDL_GetWindowFlags', 'SDL_GetWindowSize',
    'SDL_GetRenderer', 'SDL_RenderGetMetalLayer', 'SDL_PollEvent',
    'SDL_PeepEvents', 'SDL_GetKeyboardState', 'SDL_GetEventFilter',
    'SDL_SetEventFilter', 'SDL_AddEventWatch', 'SDL_DelEventWatch',
    'SDL_StartTextInput', 'SDL_StopTextInput', 'SDL_IsTextInputActive',
    'SDL_GetModState', 'SDL_GetMouseState', 'SDL_GetRelativeMouseState',
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def metadata(info):
    return {'device': info.st_dev, 'inode': info.st_ino, 'bytes': info.st_size,
            'mode': stat.S_IMODE(info.st_mode), 'mtime_ns': info.st_mtime_ns,
            'ctime_ns': info.st_ctime_ns}


def contained(path, root):
    resolved = Path(path).resolve(strict=True)
    resolved.relative_to(Path(root).resolve(strict=True))
    return resolved


def require_separate_output(path, game, config):
    resolved = Path(path).resolve()
    for protected in (game.resolve(), config.parent.resolve()):
        try:
            resolved.relative_to(protected)
        except ValueError:
            continue
        raise ValueError('Extract this package outside the game and settings folders.')


def read_file(path, *, keep=False, limit=None):
    'Read a regular file and check for concurrent changes.'
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode):
            raise ValueError('Source is not a regular file.')
        if limit is not None and before.st_size > limit:
            raise ValueError('File exceeds the inspection limit.')
        digest, chunks, count = hashlib.sha256(), [], 0
        while True:
            chunk = os.read(fd, 1024 * 1024)
            if not chunk:
                break
            count += len(chunk)
            if limit is not None and count > limit:
                raise ValueError('Source grew beyond the size limit.')
            digest.update(chunk)
            if keep:
                chunks.append(chunk)
        after = os.fstat(fd)
        current = os.stat(path, follow_symlinks=False)
        stable = metadata(before) == metadata(after) == metadata(current) and count == before.st_size
        if not stable:
            raise ValueError('File changed while being read. Snapshot discarded.')
        return {'sha256': digest.hexdigest(), 'before': metadata(before),
                'after': metadata(after), 'stable_read': True}, b''.join(chunks) if keep else None
    finally:
        os.close(fd)


def write_bytes(path, data):
    with Path(path).open('xb') as f:
        f.write(data)
    Path(path).chmod(0o600)


def write_json(path, value):
    write_bytes(path, (json.dumps(value, ensure_ascii=False, indent=2) + '\n').encode())


def run_tool(command, directory, label, *, success_codes=(0,)):
    'Use static file inspection tools only.'
    env = {k: v for k, v in os.environ.items() if not k.startswith('DYLD_')}
    env.update(LC_ALL='C', LANG='C')
    record = {'command': command, 'status': 'PENDING'}
    try:
        result = subprocess.run(command, capture_output=True, timeout=30, env=env)
        record.update(returncode=result.returncode, status='OK' if result.returncode in success_codes else 'TOOL_ERROR')
        raw = result.stdout
        error = result.stderr
    except (OSError, subprocess.TimeoutExpired) as exc:
        record.update(status='TOOL_ERROR', error=str(exc))
        raw, error = b'', b''
    cap = 4 * MAX_SMALL
    record['truncated'] = len(raw) > cap or len(error) > cap
    write_bytes(directory / (label + '.stdout.txt'), raw[:cap])
    write_bytes(directory / (label + '.stderr.txt'), error[:cap])
    record['stdout_file'] = label + '.stdout.txt'
    record['stderr_file'] = label + '.stderr.txt'
    return record, raw[:cap].decode('utf-8', 'replace')


def load_commands(text):
    'Read text fields from otool output.'
    result = []
    for block in re.split(r'^Load command \d+\s*$', text, flags=re.MULTILINE)[1:]:
        kind = re.search(r'^\s*cmd\s+(LC_[A-Z0-9_]+)\s*$', block, re.MULTILINE)
        if not kind:
            continue
        item = {'command': kind.group(1)}
        path = re.search(r'^\s*(?:name|path)\s+(.+?)\s+\(offset\s+\d+\)\s*$', block, re.MULTILINE)
        if path:
            item['path'] = path.group(1)
        ident = re.search(r'^\s*uuid\s+([A-Fa-f0-9-]+)\s*$', block, re.MULTILINE)
        if ident:
            item['uuid'] = ident.group(1)
        if item['command'] in {'LC_RPATH', 'LC_LOAD_DYLIB', 'LC_LOAD_WEAK_DYLIB', 'LC_REEXPORT_DYLIB', 'LC_ID_DYLIB', 'LC_UUID'}:
            result.append(item)
    return result


def resolve_sdl(commands, executable, app):
    dependencies = [r['path'] for r in commands if r['command'] in
                    {'LC_LOAD_DYLIB', 'LC_LOAD_WEAK_DYLIB', 'LC_REEXPORT_DYLIB'} and
                    'path' in r and 'SDL2.framework/' in r['path']]
    if len(dependencies) != 1:
        raise ValueError('Expected exactly one declared SDL2.framework dependency.')
    declared = dependencies[0]
    def expand(path):
        for token in ('@executable_path', '@loader_path'):
            if path == token or path.startswith(token + '/'):
                return executable.parent / path[len(token):].lstrip('/')
        if path.startswith('/'):
            return Path(path)
        return None
    candidates = []
    if declared.startswith('@rpath/'):
        for row in commands:
            if row['command'] == 'LC_RPATH' and 'path' in row:
                base = expand(row['path'])
                if base is not None:
                    candidates.append(base / declared[len('@rpath/'):])
    else:
        candidate = expand(declared)
        if candidate is not None:
            candidates.append(candidate)
    matches = {}
    for candidate in candidates:
        if candidate.is_file():
            actual = contained(candidate, app)
            matches[str(actual)] = str(candidate)
    if len(matches) != 1:
        raise ValueError('Could not uniquely resolve SDL inside Frostpunk.app.')
    canonical = next(iter(matches))
    return Path(canonical), {'declared': declared, 'resolved_from': matches[canonical],
                            'canonical': canonical,
                            'scope': 'static dependency resolution from executable LC_RPATH; not loaded-process identity'}


def config_comparison(before, current, codec):
    old, new = codec.decode_config(before), codec.decode_config(current)
    result = {'header_length_magic_crc': 'PASS', 'bytes_equal': before == current,
              'baseline_payload_bytes': len(old), 'current_payload_bytes': len(new),
              'payload_sha256': sha(new), 'fields_other_than_repository': 'UNINTERPRETED'}
    offset = codec.REPOSITORY_OFFSET
    ends = [data.find(b'\0', offset) for data in (old, new)]
    if old[:offset] == new[:offset] and min(ends) >= offset:
        try:
            a, b = [data[offset:end].decode('utf-8') for data, end in zip((old, new), ends)]
            result['repository'] = {'baseline': a, 'current': b, 'equal': a == b,
                                    'scope': 'historical layout, equal prefix and NUL-terminated UTF-8 field'}
        except UnicodeError:
            result['repository'] = {'status': 'PENDING', 'reason': 'Field is not valid UTF-8.'}
    else:
        result['repository'] = {'status': 'PENDING', 'reason': 'Historical prefix/layout does not match.'}
    spans, start = [], None
    for i in range(max(len(old), len(new))):
        changed = i >= len(old) or i >= len(new) or old[i] != new[i]
        if changed and start is None:
            start = i
        if start is not None and (not changed or i == max(len(old), len(new)) - 1):
            stop = i if not changed else i + 1
            spans.append({'payload_offset_start': start, 'payload_offset_end_exclusive': stop})
            start = None
    result['changed_payload_ranges'] = spans[:64]
    result['range_count'] = len(spans)
    result['ranges_truncated'] = len(spans) > 64
    return result


def collect(game, config, output, baseline, codec, *, game_closed_at_start=None):
    require_separate_output(output, game, config)
    app = game / 'Frostpunk.app'
    if game.resolve() != game or not game.is_dir() or app.is_symlink() or not app.is_dir():
        raise ValueError('Original game folder unavailable at this path.')
    report = {'schema': 1, 'kind': 'INGAME_STATIC_READONLY',
              'captured_at_utc': datetime.now(timezone.utc).isoformat(),
              'reference_run': baseline['evidence_run'], 'game': str(game),
              'processes_launched': 'inspection tools only; no Frostpunk, helper or dylib loading',
              'game_writes': False, 'framework_writes': False, 'config_writes': False,
              'current_is_immediate_postimage_of_reference_run': False,
              'game_closed_at_collection_start': game_closed_at_start,
              'protected_files': {}, 'tools': {}, 'errors': []}
    for relative, expected in baseline['protected'].items():
        print('Checking integrity ·', relative, flush=True)
        try:
            path = contained(app / relative, app)
            value, _ = read_file(path)
            value.update(expected_sha256=expected, matches_reference=value['sha256'] == expected)
            report['protected_files'][relative] = value
        except (OSError, ValueError) as exc:
            report['protected_files'][relative] = {'error': str(exc), 'matches_reference': None}
    try:
        if config.is_symlink():
            raise ValueError('config.bin is a symbolic link. Link ignored.')
        value, raw = read_file(config, keep=True, limit=MAX_SMALL)
        value.update(path=str(config), baseline_sha256=baseline['config_before'],
                     matches_before_reference_run=value['sha256'] == baseline['config_before'])
        write_bytes(output / 'Config.current.bin', raw)
        before = (HERE / 'Support' / baseline['config_baseline_file']).read_bytes()
        if sha(before) != baseline['config_before']:
            raise ValueError('Original file differs from the reference.')
        report['config'] = value
        try:
            report['config']['comparison'] = config_comparison(before, raw, codec)
        except ValueError as exc:
            report['config']['comparison'] = {'status': 'PENDING', 'error': str(exc)}
    except (OSError, ValueError) as exc:
        report['config'] = {'error': str(exc)}
    try:
        exe = contained(app / 'Contents/MacOS/Frostpunk', app)
        command, text = run_tool(['/usr/bin/otool', '-arch', 'x86_64', '-l', str(exe)], output, 'Game-load-commands')
        report['tools']['game_load_commands'] = command
        if command['status'] != 'OK' or command['truncated']:
            raise ValueError('Executable has no complete load commands.')
        records = load_commands(text)
        binary, identity = resolve_sdl(records, exe, app)
        identity['file'], _ = read_file(binary)
        report['game_load_commands'] = records
        report['sdl'] = identity
        for label, args in [('SDL-file', ['/usr/bin/file', str(binary)]),
                            ('SDL-load-commands', ['/usr/bin/otool', '-arch', 'x86_64', '-l', str(binary)]),
                            ('SDL-defined-externals', ['/usr/bin/nm', '-arch', 'x86_64', '-gU', str(binary)])]:
            result, text = run_tool(args, output, label)
            report['tools'][label] = result
            if result['status'] != 'OK' or result['truncated']:
                continue
            if label == 'SDL-load-commands':
                report['sdl']['load_commands'] = load_commands(text)
            elif label == 'SDL-defined-externals':
                symbols = {line.split()[-1] for line in text.splitlines() if line.split()}
                report['sdl']['requested_symbols_present_in_defined_externals'] = {
                    name: '_' + name in symbols for name in SDL_SYMBOLS}
                report['sdl']['symbol_scope'] = 'nm -gU for x86_64; an absent name is not proof of no runtime implementation; no ABI inferred.'
        framework = next((p for p in binary.parents if p.name.endswith('.framework')), None)
        if framework is not None:
            for candidate in (binary.parent / 'Resources/Info.plist', framework / 'Resources/Info.plist'):
                if not candidate.is_file():
                    continue
                actual = contained(candidate, app)
                info, raw = read_file(actual, keep=True, limit=MAX_SMALL)
                values = plistlib.loads(raw)
                if not isinstance(values, dict):
                    raise ValueError('Framework Info.plist must contain a dictionary.')
                keys = ('CFBundleIdentifier', 'CFBundleVersion', 'CFBundleShortVersionString', 'MinimumOSVersion')
                report['sdl']['bundle_metadata'] = {'path': str(actual), **info,
                    'values': {key: values[key] for key in keys if key in values},
                    'scope': 'bundle metadata is not proof of source commit or complete ABI'}
                break
        after, _ = read_file(binary)
        identity['file_after_inspection'] = after
        identity['inspection_consistent'] = (
            identity['file']['sha256'] == after['sha256'] and
            identity['file']['before'] == after['after'])
        if not identity['inspection_consistent']:
            identity['symbol_scope'] = 'UNTRUSTED: SDL changed during inspection; raw tool outputs are retained only for diagnosis.'
            identity.pop('requested_symbols_present_in_defined_externals', None)
            raise ValueError('SDL changed during inspection. Its symbols could not be tied to the original file.')
    except (OSError, ValueError, StopIteration, plistlib.InvalidFileException) as exc:
        report['errors'].append({'area': 'SDL_IDENTITY', 'error': str(exc)})
    report['pending'] = ['Live NSApp/NSWindow/NSView/CAMetalLayer topology and lifetime',
                         'Actual input route, text entry and isolation from gameplay',
                         'In-game console implementation and all mode/resolution acceptance tests']
    write_json(output / 'Report.json', report)
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path)
    args = parser.parse_args(argv)
    if sys.platform != 'darwin' or os.geteuid() == 0:
        raise ValueError('Run this check on macOS with your usual account, without sudo.')
    baseline = json.loads((HERE / 'Support/Baseline.json').read_text())
    module = HERE / 'Support/frostconfig.py'
    if sha(module.read_bytes()) != baseline['config_codec_sha256']:
        raise ValueError('The frostconfig reader differs from the recorded source.')
    spec = importlib.util.spec_from_file_location('frostconfig_readonly', module)
    codec = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(codec)
    game = (args.game or Path(baseline['game_path'])).expanduser().absolute()
    config = Path.home() / 'Library/Application Support/11bitstudios/Frostpunk/config.bin'
    parent = HERE / 'Evidence'
    require_separate_output(parent, game, config)
    if parent.is_symlink():
        raise ValueError('Output directory cannot be a symbolic link.')
    parent.mkdir(exist_ok=True, mode=0o700)
    output = parent / str(uuid.uuid4()).upper()
    output.mkdir(mode=0o700)
    print('Static inspection. Evidence will be written next to this tool.', flush=True)
    process, text = run_tool(['/usr/bin/pgrep', '-x', 'Frostpunk'], output, 'Game-process-check', success_codes=(0, 1))
    process['game_closed_at_check'] = process.get('returncode') == 1
    write_json(output / 'Process-check.json', process)
    if process.get('returncode') != 1:
        raise ValueError('Quit Frostpunk before collecting settings. If verification failed, check Game-process-check.')
    collect(game, config, output, baseline, codec, game_closed_at_start=True)
    archive = output.with_name(output.name + '-InGame-ReadOnly.zip')
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED) as z:
        for path in sorted(output.iterdir()):
            if path.is_file():
                z.write(path, output.name + '/' + path.name)
    archive.chmod(0o600)
    print('\nInspection complete. No console was started or installed.', flush=True)
    print('ZIP for sharing · ' + str(archive), flush=True)
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print('Incomplete inspection · ' + str(error), file=sys.stderr, flush=True)
        raise SystemExit(2)
