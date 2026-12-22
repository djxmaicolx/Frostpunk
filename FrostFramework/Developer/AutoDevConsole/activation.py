#!/usr/bin/env python3
'Shared AutoDevConsole services.'
from __future__ import annotations

from datetime import datetime
import hashlib
import html
import importlib.util
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import time
import tempfile
import uuid
import zipfile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
VERSION = 'FrostFramework-Developer-r2'
KIND = 'DEVELOPER_DEVCONSOLE'
GAME_UUID = '381A9DB7-5849-39B1-85BC-208861544E41'
SDL_UUID = 'A2FF9A95-FCC7-35A8-A5C1-AC59BA88950C'
LOG_LIMIT = 8 * 1024**3
LOG_BLOCK = 1024**2
SUPPORT_HASHES = {'InstallSupport.py': '583f9b2c99f81cb076143f98f88e0d7ef2664534a96d71a5cad3056812e14b34', 'NativeBaseline.json': '67516c4e86dd10d3411ed8da13c3daa72e46bea59f593fa5e07874f76e8f55a6', 'ReadOnlyCollector.py': '2013ce4b2a6bc44504cd6e6d7461aa3989bef0c5080a76744f868acc86f8aaf0', 'SessionSupport.py': '1e721e853bb7e1b52e245b4a9621e2dc8936f66bc81dca19dff9cac9ca9bca95', 'TerminalInput.py': '87ca51bf660be505a6d5cdd93af8bab42641653ac16b15cfccb0cf51fb5e6785', 'frostconfig.py': '868a8b858bcce2308e755153c5a4895e6b8239655ed9476246fb1d889c8c35d7'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, 'Duplicate JSON field · ' + key)
        result[key] = value
    return result


def read_json_bytes(raw):
    return json.loads(raw, object_pairs_hook=unique_fields)


def same_json_value(left, right):

    return json.dumps(left, sort_keys=True, allow_nan=False) == json.dumps(right, sort_keys=True, allow_nan=False)


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_support():
    require(sys.version_info >= (3, 9), 'Python 3.9 or later is required.')
    manifest_path = HERE / 'Manifest.json'
    require(manifest_path.is_file() and not manifest_path.is_symlink() and
            manifest_path.stat().st_size <= 256 * 1024, 'Missing or invalid manifest.')
    manifest = read_json_bytes(manifest_path.read_bytes())
    require(manifest.get('kind') == KIND and manifest.get('version') == VERSION,
            'Manifest version mismatch.')
    files = manifest.get('files')
    require(isinstance(files, dict) and 1 <= len(files) <= 64, 'Invalid inventory.')
    required = {'activation.py', 'developer.py',
                'BackendReference.json', 'Native/AutoDevConsole.m',
                'Native/Vendor/dyld-interposing.h', 'Native/Vendor/APPLE_LICENSE'}
    required.update('Support/' + name for name in SUPPORT_HASHES)
    require(required <= files.keys(), 'Required source missing from manifest.')
    for relative, expected in files.items():
        rel = Path(relative)
        require(not rel.is_absolute() and '..' not in rel.parts, 'Invalid path in manifest.')
        path = HERE / rel
        require(path.is_file() and not path.is_symlink() and path.resolve() == path,
                'Missing or linked source · ' + relative)
        require(hashlib.sha256(path.read_bytes()).hexdigest() == expected['sha256'],
                'Source changed · ' + relative)
    for name, expected in SUPPORT_HASHES.items():
        require(hashlib.sha256((HERE / 'Support' / name).read_bytes()).hexdigest() == expected,
                'Original helper changed · ' + name)
    session = load_module('ff_original_session_support', HERE / 'Support/SessionSupport.py')

    session.HERE = HERE
    reader = load_module('ff_original_readonly', HERE / 'Support/ReadOnlyCollector.py')
    codec = load_module('ff_original_config', HERE / 'Support/frostconfig.py')
    terminal = load_module('ff_original_terminal_input', HERE / 'Support/TerminalInput.py')
    baseline = read_json_bytes((HERE / 'Support/NativeBaseline.json').read_bytes())
    return session, reader, codec, terminal, baseline


def clean_environment(session):
    return {k: v for k, v in session.clean_environment().items()
            if not k.startswith(('FF_ORIGINAL_CONSOLE_', 'FF_AUTO_DEVCONSOLE_'))}


def build_native(reader, output, environment, sdl):
    require(sdl.is_absolute() and sdl.resolve() == sdl and sdl.is_file(),
            'Verified SDL library path must be absolute and canonical.')
    library = output / 'libFrostAutoDevConsole.dylib'
    source = HERE / 'Native/AutoDevConsole.m'
    command = ['/usr/bin/clang', '-arch', 'x86_64', '-dynamiclib', '-fobjc-arc', '-fblocks',
               '-mmacosx-version-min=10.13', '-O2', '-Wall', '-Wextra', str(source),
               str(sdl), '-framework', 'Cocoa', '-o', str(library)]
    records = []
    for label, args in [('Compile', command),
                        ('Codesign', ['/usr/bin/codesign', '--sign', '-', str(library)]),
                        ('Verify-signature', ['/usr/bin/codesign', '--verify', '--strict', str(library)])]:
        record, _ = reader.run_tool(args, output, label)
        records.append(record)
        if record['status'] != 'OK' or record['truncated']:
            reader.write_json(output / 'Build.json', {'status': 'FAILED', 'commands': records})
            raise ValueError('Build or verification stopped · ' + label + '.stderr.txt (additional output · ' + label + '.stdout.txt)')
    result = subprocess.run(['/usr/bin/file', str(library)], capture_output=True, text=True,
                            timeout=10, env=environment)
    require(result.returncode == 0 and 'Mach-O' in result.stdout and 'x86_64' in result.stdout,
            'Compiled library is not an x86_64 Mach-O file.')
    record, _ = reader.read_file(library)
    reader.write_json(output / 'Build.json', {'status': 'BUILT', 'commands': records,
                      'dylib': record, 'file': result.stdout.strip(),
                      'source_sha256': reader.sha(source.read_bytes()), 'linked_sdl_path': str(sdl),
                      'interpose_header_sha256': reader.sha(
                          (HERE / 'Native/Vendor/dyld-interposing.h').read_bytes())})
    return library


def publish_trigger(reader, path, run):
    require(path.name in {'Open.trigger', 'Close.trigger', 'Abort.trigger'}, 'Unknown signal.')
    require(str(uuid.UUID(run)).upper() == run, 'Invalid session UUID.')
    prepared = path.with_name(path.name + '.preparing')
    reader.write_bytes(prepared, (run + '\n').encode('ascii'))

    os.link(prepared, path, follow_symlinks=False)
    prepared.unlink()


def read_private_json(reader, path):
    metadata = path.lstat()
    require(stat.S_ISREG(metadata.st_mode) and metadata.st_nlink == 1 and
            metadata.st_uid == os.geteuid() and stat.S_IMODE(metadata.st_mode) == 0o600,
            'Expected a complete private native report.')
    info, raw = reader.read_file(path, keep=True, limit=reader.MAX_SMALL)
    return info, read_json_bytes(raw)


def native_identity(data, run, pid, kind):
    require(isinstance(data, dict) and type(data.get('schema')) is int and data['schema'] == 1 and
            data.get('kind') == kind and data.get('run') == run and
            type(data.get('pid')) is int and data['pid'] == pid,
            'Native report identity mismatch.')
    require(isinstance(data.get('reason'), str) and
            re.fullmatch(r'[A-Z0-9_]{1,128}', data['reason']), 'Invalid native reason.')


def hex_pointer(value):
    require(isinstance(value, str) and re.fullmatch(r'0x[0-9A-Fa-f]{1,16}', value),
            'Native pointer must use hexadecimal notation.')
    return int(value, 16)


def read_bootstrap(reader, path, run, pid, sdl):
    info, data = read_private_json(reader, path)
    native_identity(data, run, pid, 'FROST_AUTO_DEVCONSOLE_BOOTSTRAP')
    require(isinstance(data.get('status'), str) and data['status'] in {'READY', 'BLOCKED'},
            'Unknown bootstrap state.')
    if data['status'] == 'READY':
        identity = data.get('identity')
        require(isinstance(identity, dict) and identity.get('executable_match') is True and
                identity.get('executable_uuid') == GAME_UUID and
                identity.get('architecture') == 'x86_64' and
                type(identity.get('vmaddr_slide')) is int and
                identity.get('sdl_uuid') == SDL_UUID and identity.get('sdl_match') is True and
                identity.get('sdl_path') == str(sdl), 'Incompatible bootstrap identity.')
        require(all(data.get(key) is True for key in (
                'wrapper_seen', 'forwarded', 'returned', 'console_thread_present',
                'console_thread_valid', 'main_thread', 'caller_match', 'flags_match',
                'console_mode_written_by_module', 'code_checks_passed')) and
                data.get('game_code_patched') is False and
                data.get('arguments_modified_by_module') is False and
                data.get('game_console_init_called_by_module') is False,
                'Could not verify the expected bootstrap operation.')
        expected = {'flags': 0xf231, 'argc': 1, 'console_mode_before': 0,
                    'console_mode_after': 2, 'console_mode_at_menu': 2, 'sdl_return': 0}
        require(all(type(data.get(key)) is int and data[key] == value
                    for key, value in expected.items()), 'Incompatible startup values.')
        caller = identity['vmaddr_slide'] + 0x100db163b
        require(hex_pointer(data.get('caller')) == caller and
                hex_pointer(data.get('expected_caller')) == caller,
                'SDL_Init call does not match SDLApp::Run and its ASLR offset.')
        require(hex_pointer(data.get('console_thread_before')) == 0 and
                hex_pointer(data.get('console_thread_at_menu')) != 0 and
                hex_pointer(identity.get('sdl_original')) != 0,
                'Could not verify original console initialization.')
    return {'file': info, 'status': data['status'], 'reason': data['reason'], 'native': data}


def read_native(reader, path, run, pid, operation, sdl, expected_bootstrap=None):
    info, data = read_private_json(reader, path)
    native_identity(data, run, pid, 'FROST_AUTO_DEVCONSOLE_ACTIVATION')
    require(data.get('operation') == operation, 'Native report operation mismatch.')
    status = data.get('status')
    require(isinstance(status, str) and status in {'ACTIVE', 'INACTIVE', 'BLOCKED', 'TIMEOUT'},
            'Unknown native state.')
    bootstrap = None
    if data.get('bootstrap') is not None:
        bootstrap = read_bootstrap(reader, path.parent / 'Bootstrap.json', run, pid, sdl)
        require(same_json_value(data['bootstrap'], bootstrap['native']),
                'Embedded bootstrap differs from the published record.')
        if expected_bootstrap is not None:
            require(same_json_value(data['bootstrap'], expected_bootstrap),
                    'Close event belongs to a different bootstrap.')
    if status in {'ACTIVE', 'INACTIVE'}:
        identity = data.get('identity')
        require(isinstance(identity, dict) and identity.get('executable_match') is True and
                identity.get('executable_uuid') == GAME_UUID,
                'Could not verify the expected Frostpunk image.')
        require(bootstrap is not None and bootstrap['status'] == 'READY' and
                type(identity.get('vmaddr_slide')) is int and
                identity['vmaddr_slide'] == bootstrap['native']['identity']['vmaddr_slide'],
                'Could not verify READY for the same image.')
        require(data.get('guard_checks_passed') is True and
                all(type(data.get(k)) is bool for k in ('before_active', 'after_active', 'toggle_called')) and
                all(type(data.get(k)) is int and data[k] == 2
                    for k in ('console_mode_before', 'console_mode_after')), 'Incomplete native result.')
        if operation == 'OPEN':
            require(status == 'ACTIVE' and data['before_active'] is False and
                    data['after_active'] is True and data['toggle_called'] is True,
                    'Could not verify the transition from 0 to 1.')
        else:
            require(operation == 'CLOSE' and status == 'INACTIVE' and data['after_active'] is False and
                    data['toggle_called'] == data['before_active'],
                    'Could not verify an inactive state after closing.')
    return {'file': info, 'status': status, 'reason': data['reason'],
            'native': data, 'bootstrap': bootstrap}


def wait_native(reader, output, process, operation, sdl, expected_bootstrap=None, timeout=45.0):
    path = output / ('Open.json' if operation == 'OPEN' else 'Close.json')
    deadline = time.monotonic() + timeout
    while True:
        if os.path.lexists(path):
            metadata = path.lstat()
            require(stat.S_ISREG(metadata.st_mode), 'Invalid or linked native result.')
            if metadata.st_nlink != 2:
                return read_native(reader, path, output.name, process.pid, operation,
                                   sdl, expected_bootstrap)

        require(process.poll() is None, 'Game closed before receiving the result for ' + operation + '.')
        require(time.monotonic() < deadline,
                'No result received for ' + operation + '. The request will not be retried.')
        time.sleep(0.2)


def wait_for_normal_exit(process):
    while process.poll() is None:
        time.sleep(0.25)


def console_output_path():

    return Path.home() / 'Library/Application Support/11bitstudios/Frostpunk/ConsoleOutput.html'


def parse_log(raw):

    raw = re.sub(r"<br\s*/?>", "\n", raw, flags=re.I)
    raw = re.sub(
        r"</?(?:html|head|body|title|meta|font|span|div|p|pre|b|i|u|strong|em|a)(?:\s+[^<>]*?)?\s*/?>",
        "",
        raw,
        flags=re.I
    )

    raw = re.sub(
        r"(?m)^[ \t]*<!--[ \t]*\d+[ \t]+\d+[ \t]*-->",
        "",
        raw
    )
    raw = html.unescape(raw)

    return [
        re.sub(
            r"^\[f:\d+\](?:\[Day[ \t]+\d+,[ \t]*\d{1,2}:\d{2}\])?[ \t]*",
            "",
            line.strip()
        )
        for line in raw.splitlines()
    ]



LOG_MARKERS = ('FROST', 'Current', '&') + tuple(
    word[:i] + '<' for word in ('FROST', 'Current') for i in range(1, len(word)))


def scan_console_block(summary, block):
    if summary['error']:
        return
    try:
        text = block.decode('utf-8', errors='strict')
    except UnicodeError:
        summary['error'] = 'HTML_NOT_STRICT_UTF8'
        return
    token = summary['token']
    if not any(marker in text for marker in LOG_MARKERS):
        return
    for raw in text.split('\n'):
        if not any(marker in raw for marker in LOG_MARKERS):
            continue
        for line in parse_log(raw):
            if line == token:
                summary['matches'] += 1
            elif token in line:
                summary['echoes'] += 1
            if line.startswith('Current time: ') and len(summary['headers']) < 2:
                summary['headers'].append(line.removeprefix('Current time: ')[:64])


def capture_console_output(reader, output, phase, source):
    require(phase in {'Before', 'After'}, 'Unknown HTML capture phase.')
    result = {'source': str(source), 'phase': phase, 'source_modified_by_controller': False}
    existed = os.path.lexists(source)
    try:
        fd = os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        require(not existed, 'ConsoleOutput.html disappeared during capture.')
        result['status'] = 'ABSENT'
        return result, None
    target = output / ('ConsoleOutput.' + phase + '.html')
    summary = dict(token='FROST DEVELOPER ' + output.name.split('-')[0],
                   matches=0, echoes=0, headers=[], error=None)
    with os.fdopen(fd, 'rb') as stream:
        initial = os.fstat(fd)
        require(stat.S_ISREG(initial.st_mode), 'Source is not a regular file.')
        before = reader.metadata(initial)
        size = initial.st_size
        space = os.statvfs(output)
        if size > LOG_LIMIT or size + 256 * 1024**2 > space.f_bavail * space.f_frsize:
            result.update(status='SKIPPED_SIZE' if size > LOG_LIMIT else 'SKIPPED_SPACE',
                          bytes=size, limit=LOG_LIMIT)
            return result, None
        digest = hashlib.sha256()
        count, tail = 0, b''

        with tempfile.NamedTemporaryFile(dir=output) as temp:
            while True:
                block = stream.read(LOG_BLOCK)
                if not block:
                    break
                count += len(block)
                require(count <= size, 'Source grew during capture.')
                digest.update(block)
                temp.write(block)
                if not summary['error']:
                    complete, sep, tail = (tail + block).rpartition(b'\n')
                    if len(tail) > LOG_BLOCK:
                        summary['error'] = 'HTML_LINE_TOO_LONG'
                    elif sep:
                        scan_console_block(summary, complete)
            if tail:
                scan_console_block(summary, tail)
            temp.flush()
            after = reader.metadata(os.fstat(fd))
            require(count == size and before == after == reader.metadata(source.lstat()),
                    'File changed while being read. Snapshot discarded.')
            os.link(temp.name, target)
    info = dict(sha256=digest.hexdigest(), before=before, after=after, stable_read=True)
    result.update(status='CAPTURED', evidence_file=target.name, file=info)
    return result, summary


def assess_console_output(before, previous, after, current, launch_local, collected_local, token):
    'Associate HTML output only with verified commands.'
    result = {'status': 'UNATTRIBUTED', 'fresh': False, 'exact_output_line_observed': False,
              'expected_output': token, 'command_echo_is_execution_proof': False, 'reasons': []}
    if after.get('status') != 'CAPTURED':
        result.update(status=after.get('status', 'UNAVAILABLE'))
        result['reasons'].append('NO_POST_EXIT_HTML')
        return result
    if before.get('status') not in ('CAPTURED', 'ABSENT'):
        result['reasons'].append('PRE_LAUNCH_HTML_UNAVAILABLE')
        return result
    for item in (current, previous) if before['status'] == 'CAPTURED' else (current,):
        if not item or item['token'] != token or item['error']:
            result['reasons'].append((item and item['error']) or 'INVALID_HTML_SUMMARY')
            return result
    matches = current['matches']
    previous_matches = previous['matches'] if previous else 0
    result.update(exact_output_line_count=matches, previous_exact_output_line_count=previous_matches,
                  command_echo_line_count=current['echoes'])
    if not launch_local or not collected_local:
        result['reasons'].append('NO_LAUNCH_INTERVAL')
        return result
    launch = datetime.fromisoformat(launch_local).replace(microsecond=0)
    collected = datetime.fromisoformat(collected_local)
    headers = current['headers']
    if len(headers) != 1:
        result['reasons'].append('MISSING_OR_AMBIGUOUS_START_HEADER')
    else:
        try:
            started = datetime.strptime(headers[0], '%d/%m/%Y %H:%M:%S').replace(tzinfo=launch.tzinfo)
            result['log_started_local'] = started.isoformat()
            if not 0 <= (started - launch).total_seconds() <= 120 or started > collected:
                result['reasons'].append('START_HEADER_OUTSIDE_LAUNCH_WINDOW')
        except ValueError:
            result['reasons'].append('INVALID_START_HEADER')
    mtime = after['file']['after']['mtime_ns'] / 1_000_000_000
    if not launch.timestamp() <= mtime <= collected.timestamp():
        result['reasons'].append('MTIME_OUTSIDE_SESSION')
    if before.get('status') == 'CAPTURED' and before['file']['sha256'] == after['file']['sha256']:
        result['reasons'].append('UNCHANGED_PREVIOUS_HTML')
    if previous_matches:
        result['reasons'].append('TOKEN_ALREADY_PRESENT_BEFORE_LAUNCH')
    if not result['reasons']:
        result.update(fresh=True, exact_output_line_observed=matches > 0,
                      status='FRESH_EXACT_OUTPUT_OBSERVED' if matches else 'FRESH_NO_EXACT_OUTPUT')
    return result


def make_archive(reader, output):
    archive = output.with_name(output.name + '-Developer-Session.zip')
    selected, skipped = {}, []
    for path in sorted(output.iterdir()):
        if path.suffix == '.dylib':
            continue
        require(path.is_file() and not path.is_symlink(), 'Unexpected or linked evidence.')
        if path.stat().st_size > 16 * reader.MAX_SMALL:
            skipped.append({'name': path.name, 'bytes': path.stat().st_size,
                            'reason': 'over archive budget; retained locally'})
            continue
        try:
            info, raw = reader.read_file(path, keep=True, limit=16 * reader.MAX_SMALL)
        except (OSError, ValueError) as error:
            if path.name == 'Result.json':
                raise
            skipped.append({'name': path.name, 'reason': 'unstable or unavailable; retained locally',
                            'error': str(error)})
            continue
        selected[path.name] = (raw, info['sha256'])
    reader.write_json(output / 'Archive-scope.json', {
        'omitted': skipped,
        'compiled_dylib': ('retained locally; build status and identity in Build.json'
                           if (output / 'libFrostAutoDevConsole.dylib').is_file()
                           else 'not present; check Build.json for build status'),
        'files_sha256': {name: digest for name, (_, digest) in selected.items()}})
    path = output / 'Archive-scope.json'
    selected[path.name] = (path.read_bytes(), reader.sha(path.read_bytes()))
    with zipfile.ZipFile(archive, 'x', compression=zipfile.ZIP_DEFLATED) as z:
        for name, (raw, _) in sorted(selected.items()):
            item = zipfile.ZipInfo(output.name + '/' + name)
            item.create_system = 3
            item.external_attr = (stat.S_IFREG | 0o600) << 16
            item.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(item, raw)
    archive.chmod(0o600)
    with zipfile.ZipFile(archive) as z:
        require(z.testzip() is None, 'Invalid ZIP CRC.')
        for name, (_, digest) in selected.items():
            require(reader.sha(z.read(output.name + '/' + name)) == digest, 'Archived bytes differ.')
    return archive
