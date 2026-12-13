#!/usr/bin/env python3
'Interactive FrostShell client for the shared FrostConsole service.'
from __future__ import annotations

import argparse
import http.client
import json
import os
from pathlib import Path
import re
import select
import stat
import subprocess
import sys
import time
import unicodedata
from urllib.parse import urlsplit
import uuid

try:
    import readline
except ImportError:
    readline = None

MAX_CODE = 65536
MAX_RESPONSE = 8 * 1024 * 1024
HELP = 'Lua code                   Run a single line of Lua\n=expression                Print the value of a Lua expression\n:begin                     Enter multiple lines. Use :end to send or :cancel to discard\n:load FILE.lua             Run a UTF-8 file up to 64 KiB\n:status                    Show shared status, identity and last result\n:logs                      Show new session events\n:watch                     Watch shared output. Ctrl+C returns to the prompt\n:panel                     Show the console over the game\n:history                   Show commands entered in this terminal\n:save FILE.lua             Save the last command to a new file\n:export FILE.json          Export the current session history\n:stop                      Stop Bridge and verify restoration\n:quit                      Exit the prompt and leave the game running\n:help                      Show this help\n\nCtrl+C stops waiting while Lua continues running. Check status before retrying.\nFrostShell and the panel accept one operation at a time.\n'


def visible(text):
    result = []
    for ch in str(text):
        if ch in '\n\t' or not unicodedata.category(ch).startswith('C'):
            result.append(ch)
        else:
            result.append('\\u%04x' % ord(ch))
    return ''.join(result)


class ConsoleClientError(RuntimeError):
    def __init__(self, message, *, unknown=False):
        super().__init__(message)
        self.unknown = unknown


class SessionEnded(Exception):
    'The observed process exited. A pending command might still complete.'


class CooperativeInput:
    'Read input on the main thread while watching for game exit.\n    '
    def __init__(self, *, should_stop, stream=None, output=None, interval=0.2):
        self.stream = sys.stdin if stream is None else stream
        self.output = sys.stdout if output is None else output
        self.fd = self.stream.fileno()
        self.encoding = self.stream.encoding or 'utf-8'
        self.should_stop = should_stop
        self.interval = interval
        self.pending = bytearray()
        self.eof = False
        self.discarding = False

    def __call__(self, prompt):
        self.output.write(prompt)
        self.output.flush()
        try:
            while True:
                if self.should_stop():
                    self.pending.clear()
                    raise SessionEnded()
                end = self.pending.find(b'\n')
                if end >= 0:
                    raw = bytes(self.pending[:end])
                    del self.pending[:end + 1]
                    too_large, self.discarding = self.discarding or len(raw) > MAX_CODE, False
                    if too_large:
                        raise ConsoleClientError('Line discarded because it exceeds 64 KiB.')
                    return raw.removesuffix(b'\r').decode(self.encoding)
                if len(self.pending) > MAX_CODE:
                    self.pending.clear()
                    self.discarding = True
                if self.eof:


                    if self.discarding:
                        self.pending.clear()
                        self.discarding = False
                        raise ConsoleClientError('Partial line discarded because it exceeds 64 KiB.')
                    if self.pending:
                        raw = bytes(self.pending)
                        self.pending.clear()
                        return raw.decode(self.encoding)
                    raise EOFError()
                ready, _, _ = select.select([self.fd], [], [], self.interval)
                if ready:
                    chunk = os.read(self.fd, 4096)
                    if chunk:
                        self.pending.extend(chunk)
                    else:
                        self.eof = True
        except KeyboardInterrupt:
            self.pending.clear()
            self.discarding = False
            raise


def read_service(path):
    path = Path(path).expanduser().absolute()
    if path.resolve(strict=True) != path or path.is_symlink():
        raise ConsoleClientError('Console descriptor is a symbolic link.')
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or before.st_uid != os.getuid() or before.st_mode & 0o077:
            raise ConsoleClientError('Unexpected owner or permissions on console descriptor.')
        with os.fdopen(fd, 'rb', closefd=False) as f:
            data = f.read(16385)
        after = os.fstat(fd)
        current = path.lstat()
        if len(data) > 16384 or (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) or (current.st_dev, current.st_ino) != (after.st_dev, after.st_ino):
            raise ConsoleClientError('Descriptor changed while being read.')
    finally:
        os.close(fd)
    def pairs(items):
        result = {}
        for key, value in items:
            if key in result:
                raise ConsoleClientError('Duplicate field in console descriptor.')
            result[key] = value
        return result
    value = json.loads(data.decode('utf-8'), object_pairs_hook=pairs)
    if not isinstance(value, dict) or set(value) != {'schema', 'console_id', 'endpoint', 'token', 'pid', 'process_start'} or type(value['schema']) is not int or value['schema'] != 1:
        raise ConsoleClientError('Unrecognized console descriptor.')
    if not isinstance(value['console_id'], str) or str(uuid.UUID(value['console_id'])).upper() != value['console_id'] or type(value['pid']) is not int or value['pid'] <= 0:
        raise ConsoleClientError('Invalid service identity.')
    started = value['process_start']
    if not isinstance(started, str) or not started.strip() or len(started) > 128 or any(unicodedata.category(ch).startswith('C') for ch in started):
        raise ConsoleClientError('Invalid service start time.')
    if not isinstance(value['token'], str) or re.fullmatch('[0-9a-f]{64}', value['token']) is None:
        raise ConsoleClientError('Invalid local credential.')
    if not isinstance(value['endpoint'], str):
        raise ConsoleClientError('Invalid console endpoint.')
    url = urlsplit(value['endpoint'])
    if url.scheme != 'http' or url.hostname != '127.0.0.1' or url.path or url.query or url.fragment or url.username or url.password or not url.port or url.netloc != '127.0.0.1:' + str(url.port):
        raise ConsoleClientError('FrostConsole only accepts its local IPv4 service.')
    return value


class ConsoleClient:
    def __init__(self, descriptor):
        self.descriptor = descriptor
        self.port = urlsplit(descriptor['endpoint']).port
        self.unknown = False
        self.cursor = 0

    def request(self, method, path, body=None):
        if method == 'POST' and self.unknown:
            raise ConsoleClientError('Previous submission has no HTTP response. Check :status and :logs.', unknown=True)
        connection = http.client.HTTPConnection('127.0.0.1', self.port, timeout=8)
        data = json.dumps(body, ensure_ascii=False).encode('utf-8') if body is not None else None
        headers = {'Authorization': 'Bearer ' + self.descriptor['token'], 'Connection': 'close'}
        if data is not None:
            headers['Content-Type'] = 'application/json'
        attempted = False
        try:
            attempted = method == 'POST'
            connection.request(method, path, body=data, headers=headers)
            response = connection.getresponse()
            size = response.getheader('Content-Length')
            if size is None or not size.isdigit() or int(size) > MAX_RESPONSE or response.getheader('Transfer-Encoding'):
                raise ConsoleClientError('Missing or invalid HTTP response length.')
            raw = response.read(int(size) + 1)
            if len(raw) != int(size):
                raise ConsoleClientError('Incomplete HTTP response.')
            value = json.loads(raw.decode('utf-8'))
            if not isinstance(value, dict):
                raise ConsoleClientError('Invalid JSON response.')
            if response.status not in {200, 202}:

                if 400 <= response.status <= 599:
                    attempted = False
                raise ConsoleClientError(value.get('error', 'Operation rejected.'))
            return value
        except (OSError, http.client.HTTPException, UnicodeError, ValueError, ConsoleClientError) as error:
            if attempted:
                self.unknown = True
            raise ConsoleClientError(str(error), unknown=attempted or self.unknown) from error
        finally:
            connection.close()

    def state(self, after=None):
        value = self.request('GET', '/v1/state?after=' + str(self.cursor if after is None else after))
        if value.get('console_id') != self.descriptor['console_id']:
            raise ConsoleClientError('Service identity changed.')
        return value

    def render(self, snapshot):
        if snapshot.get('gap'):
            print('[Console] Older events were dropped. The export records the gap.')
        for event in snapshot.get('events', []):
            if event['id'] <= self.cursor:
                continue
            kind = event.get('kind')
            if kind == 'output' or event.get('channel') == 'OUTPUT':
                print(visible(event.get('text', '')))
            elif kind == 'command':
                print('> ' + visible(event.get('text', '')))
            elif event.get('event') == 'ERROR':
                print('[ERROR ' + visible(event.get('phase', '')) + '] ' + visible(event.get('text', '')))
            elif kind in {'state', 'result', 'warning', 'error'}:
                print('[Consola] ' + visible(event.get('text', '')))
        self.cursor = max(self.cursor, snapshot.get('last_event', self.cursor))

    def run(self, action, code=None, *, should_stop=None):
        if action not in {'code', 'stop'}:
            raise ConsoleClientError('Invalid console action.')
        if action == 'code':
            validate_code(code)
        elif code is not None:
            raise ConsoleClientError('STOP does not accept code.')
        if should_stop is not None and should_stop():
            raise SessionEnded()
        path, body = ('/v1/execute', {'code': code}) if action == 'code' else ('/v1/stop', {})
        answer = self.request('POST', path, body)
        job = answer.get('job')
        if not isinstance(job, str):
            self.unknown = True
            raise ConsoleClientError('Operation accepted without an ID. Do not retry.', unknown=True)
        print('[Console] Operation ·', job)
        deadline = time.monotonic() + 55
        known_result = None
        def finish(result, observation_error=None):
            result = dict(result)
            status = result['status']
            if status == 3:
                self.unknown = True
            if observation_error:
                result.update(output_incomplete=True, observation_error=str(observation_error))
                prefix = 'Result confirmed' if status in {0, 1} else 'Status received'
                print('[Consola] ' + prefix + '. Output monitoring incomplete · ' + visible(observation_error))
            if status == 0:
                print('[Consola] OK' if action == 'code' else '[Console] Bridge stopped. Check the restore result.')
            elif status == 1:
                print('[Console] Lua error received.')
            elif status == 3:
                print('[Console] Unknown result. Pending request kept without replay.')
            else:
                print('[Console] Operation incomplete · ' + visible(result.get('error', '')))
            return result
        while time.monotonic() < deadline:
            try:
                snapshot = self.state()
            except ConsoleClientError as error:
                if known_result is not None:
                    return finish(known_result, error)
                self.unknown = True
                raise ConsoleClientError('Could not observe the accepted operation · ' + str(error), unknown=True) from error
            self.render(snapshot)
            result = snapshot.get('results', {}).get(job)
            if result is None:
                latest = snapshot.get('last_result')
                if latest and latest.get('job_id') == job:
                    result = latest
            if result is not None:
                if not isinstance(result, dict) or result.get('job_id') != job or type(result.get('status')) is not int or result['status'] not in {0, 1, 2, 3}:
                    self.unknown = True
                    raise ConsoleClientError('Invalid operation result. Do not retry.', unknown=True)
                known_result = result
            more = snapshot.get('last_event', 0) < snapshot.get('latest_event', 0)
            if known_result is not None and not more:
                return finish(known_result)
            if snapshot.get('closed'):
                if known_result is not None:


                    continue
                self.unknown = True
                raise ConsoleClientError('Service closed before the result arrived.', unknown=True)
            if should_stop is not None and should_stop():
                if known_result is not None:
                    return finish(known_result, 'Game closed. Output monitoring stopped.')
                self.unknown = True
                raise ConsoleClientError('Game closed before the result arrived. No retry.', unknown=True)
            if not more:
                time.sleep(0.3)
        if known_result is not None:
            return finish(known_result, 'Output monitoring timed out.')
        self.unknown = True
        raise ConsoleClientError('Timed out waiting for a result. Lua may still be running.', unknown=True)


def validate_code(code):
    if not isinstance(code, str) or not code.strip():
        raise ConsoleClientError('Enter some Lua code.')
    if len(code.encode('utf-8')) > MAX_CODE:
        raise ConsoleClientError('Code exceeds 64 KiB in UTF-8.')


def read_script(value):
    path = Path(value).expanduser()


    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode):
            raise ConsoleClientError('Script must be a regular file.')
        if before.st_size > MAX_CODE:
            raise ConsoleClientError('File exceeds 64 KiB.')
        with os.fdopen(fd, 'rb', closefd=False) as file:
            data = file.read(MAX_CODE + 1)
        after = os.fstat(fd)
        current = path.stat()
        if len(data) > MAX_CODE or (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) or (current.st_dev, current.st_ino) != (after.st_dev, after.st_ino):
            raise ConsoleClientError('Script changed while being read.')
    finally:
        os.close(fd)
    if data.startswith(b'\xef\xbb\xbf'):
        raise ConsoleClientError('Save the script as UTF-8 without a BOM.')
    return data.decode('utf-8')


def print_status(snapshot):
    print('Status ·', visible(snapshot.get('state')))
    identity = snapshot.get('identity') or {}
    print('Identity ·', visible(json.dumps(identity, ensure_ascii=False)))
    result = snapshot.get('last_result')
    if result:
        print('Last result ·', visible(json.dumps(result, ensure_ascii=False)))


def watch(client, *, should_stop=None):
    print('[Console] Watching shared output. Ctrl+C returns to the prompt and leaves Lua running.')
    try:
        while True:
            if should_stop is not None and should_stop():
                print('\n[Console] Frostpunk closed. Monitoring stopped.')
                return
            snapshot = client.state()
            client.render(snapshot)
            if snapshot.get('closed'):
                print('[Console] Session closed. Monitoring stopped.')
                return
            time.sleep(0.5)
    except KeyboardInterrupt:
        print('\n[Console] Stopped watching. Nothing was sent.')
    except ConsoleClientError as error:
        print('[Console] Monitoring stopped · ' + visible(error))


def run_shell(client, *, read_line=None, should_stop=None, panel_action=None):
    read_line = input if read_line is None else read_line
    should_stop = (lambda: False) if should_stop is None else should_stop
    initial = client.state(after=0)
    print('\nFrostShell · FrostConsole exp3\n')
    print('Status ·', visible(initial.get('state')))
    print('Enter Lua here. Type :help for commands or :panel for the in-game panel.\n')
    client.render(initial)
    history = []
    last_code = None
    while True:
        if should_stop():
            print('\nFrostpunk closed. Saving the session report…')
            return 0
        try:
            line = read_line('frost > ')
        except SessionEnded:
            print('\nFrostpunk closed. Saving the session report…')
            return 0
        except EOFError:
            print('\nEnd of input. The game is still running.')
            return 0
        except KeyboardInterrupt:
            print('\nInput discarded. Nothing was sent.')
            continue
        except (OSError, ValueError, ConsoleClientError) as error:
            print('[FrostShell] ' + visible(error))
            if isinstance(error, OSError):
                return 2
            continue
        if not line.strip():
            continue
        awaiting_result = False
        try:
            if line in {':quit', ':exit'}:
                return 0
            if line == ':help':
                print(HELP)
                continue
            if line in {':status', ':logs'}:
                snapshot = client.state()
                client.render(snapshot)
                if line == ':status':
                    print_status(snapshot)
                continue
            if line == ':watch':
                watch(client, should_stop=should_stop)
                continue
            if line == ':panel':
                if panel_action is None:
                    raise ConsoleClientError('Press F8 in Frostpunk or click FrostConsole in the Dock.')
                panel_action()
                continue
            if line == ':history':
                for number, item in enumerate(history, 1):
                    print(str(number) + ': ' + visible(item))
                continue
            if line.startswith(':save '):
                if last_code is None:
                    raise ConsoleClientError('No command to save yet.')
                with Path(line[6:].strip()).expanduser().open('x', encoding='utf-8') as f:
                    f.write(last_code)
                print('Script saved.')
                continue
            if line.startswith(':export '):
                value = client.request('GET', '/v1/export')
                with Path(line[8:].strip()).expanduser().open('x', encoding='utf-8') as f:
                    json.dump(value, f, ensure_ascii=False, indent=2)
                    f.write('\n')
                print('Session snapshot saved with commands and output.')
                continue
            if line == ':stop':
                awaiting_result = True
                client.run('stop', should_stop=should_stop)
                continue
            if line == ':begin':
                print('Lua block. Type :end to send or :cancel to discard.')
                lines = []
                size = 0
                while True:
                    row = read_line('... > ')
                    if row == ':cancel':
                        lines = []
                        break
                    if row == ':end':
                        break
                    size += len(row.encode('utf-8')) + (1 if lines else 0)
                    if size > MAX_CODE:
                        raise ConsoleClientError('Block discarded because it exceeds 64 KiB.')
                    lines.append(row)
                code = '\n'.join(lines)
                if not code.strip():
                    continue
            elif line.startswith(':load '):
                code = read_script(line[6:].strip())
            elif line.startswith(':'):
                raise ConsoleClientError('Unknown console command. Type :help.')
            else:
                code = line
            validate_code(code)
            last_code = code
            history.append(code)
            history = history[-100:]
            awaiting_result = True
            client.run('code', code, should_stop=should_stop)
        except SessionEnded:
            print('\nFrostpunk closed. Unsent input discarded.')
            return 0
        except EOFError:
            print('\nEnd of input. Unsent block discarded. The game is still running.')
            return 0
        except KeyboardInterrupt:
            if awaiting_result:
                print('\nWait interrupted. Lua may still be running. Check :status and :logs before sending another command.')
                client.unknown = True
            else:
                print('\nInput discarded. Nothing was sent.')
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
            if getattr(error, 'unknown', False):
                client.unknown = True
            print('[FrostShell] ' + visible(error))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1] / 'Runtime/Console/active.json')
    args = parser.parse_args(argv)
    client = ConsoleClient(read_service(args.service))
    framework = Path(__file__).resolve().parents[1]
    def panel_action():
        result = subprocess.run([sys.executable, str(framework / 'Console/controller.py'),
                                 'panel', '--game', str(framework.parent)], check=False)
        if result.returncode:
            raise ConsoleClientError('Could not show the panel. Keep the previous message.')
    return run_shell(client, panel_action=panel_action)


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, ConsoleClientError) as error:
        print('[FrostShell] ' + visible(error), file=sys.stderr)
        print('Native console unavailable. Start Frostpunk.app and wait for FrostShell.', file=sys.stderr)
        raise SystemExit(2)
