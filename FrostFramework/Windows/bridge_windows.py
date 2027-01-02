"""Adaptador local de FrostBridge para CPython empotrado. Sin terminal, servidor ni hilo residente."""
import html
import os
from pathlib import Path
import re
import stat
import threading
import time
import uuid

from integration import parse_json, require

MARK = '[FFWINDOWS] BOOT'
VERSION = '[FFBRIDGE] VERSION 0.1.4-l3b.1'
READY = re.compile(r'\[FFBRIDGE\] READY ([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12})')
_lock = threading.RLock()
_current = None


def bootstrap():
    # El suplemento sigue siendo reproducible. Liquid genera la identidad al abrir Bridge.
    return ('\nif type(print)=="function" then pcall(print,"' + MARK + '") end\n').encode()


def _logs(home):
    paths = [home.parent / 'ConsoleOutput.html']
    for location in ('APPDATA', 'LOCALAPPDATA'):
        path = Path(os.environ.get(location, ''))
        if path.is_absolute():
            paths.append(path / '11bitstudios' / 'Frostpunk' / 'ConsoleOutput.html')
    return tuple(dict.fromkeys(paths))


def _direct(path, directory=False):
    info = path.lstat()
    require(not getattr(info, 'st_file_attributes', 0) & 0x400 and path.resolve() == path
            and (stat.S_ISDIR(info.st_mode) if directory else stat.S_ISREG(info.st_mode) and info.st_nlink == 1),
            'BRIDGE_INDIRECT_PATH ' + path.name)
    return info


def _read(path, limit):
    before = _direct(path)
    require(before.st_size <= limit, 'BRIDGE_SIZE_LIMIT ' + path.name)
    with path.open('rb') as stream:
        require(os.path.samestat(before, os.fstat(stream.fileno())), 'BRIDGE_FILE_CHANGED')
        data = stream.read(before.st_size)
    require(len(data) == before.st_size and os.path.samestat(before, _direct(path)), 'BRIDGE_FILE_CHANGED')
    return data


def _lines(path):
    # Mismo formato de Liquid que Bridge/frostcmd. No aceptar una última línea a medio escribir.
    raw = _read(path, 16 * 1024 * 1024).decode('utf-8-sig', 'replace')
    raw = re.sub(r'<br\s*/?>', '\n', raw, flags=re.I)
    raw = re.sub(r'</?(?:html|head|body|title|meta|font|span|div|p|pre|b|i|u|strong|em|a)(?:\s+[^<>]*?)?\s*/?>',
                 '', raw, flags=re.I)
    raw = re.sub(r'(?m)^[ \t]*<!--[ \t]*\d+[ \t]+\d+[ \t]*-->', '', raw)
    return [re.sub(r'^\[f:\d+\](?:\[Day[ \t]+\d+,[ \t]*\d{1,2}:\d{2}\])?[ \t]*', '', html.unescape(s.strip()))
            for s in raw.split('\n')[:-1] if s.strip()]


def _fresh(lines, previous):
    marked = False
    version = False
    result = []
    for index, line in enumerate(lines):
        if line == MARK:
            marked = True
        if marked and line == VERSION:
            version = True
        m = READY.fullmatch(line)
        if m and version and m[1] not in previous:
            result.append((m[1], index))
    return result


def _create(path, data):
    # Solo se publica pending.flag cuando la tabla Lua ya se ha escrito por completo.
    with path.open('xb') as out:
        out.write(data)
        out.flush()
        os.fsync(out.fileno())
        return os.fstat(out.fileno())


class _Bridge:
    def __init__(self, home, token, pid):
        self.home, self.token, self.pid = Path(home), token, pid
        self.directory = self.home / 'Bridge'
        self.previous = set()
        self.logs = _logs(self.home)
        self.identity = self.session = self.pending = None
        self.connected = self.stopped = False
        self.owner = None
        self.slots = set()
        for path in self.logs:
            try:
                self.previous.update(m[1] for line in _lines(path) if (m := READY.fullmatch(line)))
            except (OSError, RuntimeError):
                continue

    def inspect(self):
        require(os.getpid() == self.pid, 'BRIDGE_PID_CHANGED')
        active = self.home / 'Active'
        _direct(active, True)
        receipt = parse_json(_read(active / 'Session.json', 256 * 1024))
        require(isinstance(receipt, dict) and receipt.get('schema') == 'FrostSession/2'
                and receipt.get('token') == self.token, 'BRIDGE_RUN_CHANGED')
        _direct(self.directory, True)
        found = []
        for path in self.logs:
            try:
                file = _direct(path)
                lines = _lines(path)
            except FileNotFoundError:
                continue
            for session, index in _fresh(lines, self.previous):
                found.append(((path, file.st_dev, file.st_ino, session), lines[index + 1:]))
        if not found and self.identity is None:
            return None
        require(len(found) == 1, 'BRIDGE_SESSION_AMBIGUOUS')
        identity, lines = found[0]
        require(self.identity is None or self.identity == identity, 'BRIDGE_SESSION_CHANGED')
        self.identity, self.session = identity, identity[-1]
        if not self.pending and '[FFBRIDGE] STOPPED ' + self.session in lines:
            self.stopped = True
        return lines

    def submit(self, action, code=None):
        require(not self.pending and not self.stopped, 'BRIDGE_BUSY_OR_STOPPED')
        lines = self.inspect()
        require(lines is not None and not self.stopped, 'BRIDGE_NOT_READY')
        challenge = None
        if action == 'probe':
            challenge = '[FFWINDOWS] PROBE ' + uuid.uuid4().hex.upper()
            code = ('assert(FFCore.ready and FFBridgeV01.active and FFBridgeV01.session=="'
                    + self.session + '" and FFBridgeV01.hook==LuaGameDelegate.OnTick)\nprint("'
                    + challenge + '")')
        else:
            require(self.connected, 'BRIDGE_PROBE_REQUIRED')
        if action == 'stop':
            field = 'action = "stop"'
        else:
            require(isinstance(code, str) and 0 < len(code.encode('utf-8')) <= 65536, 'BRIDGE_CODE_SIZE')
            field = 'code = "' + ''.join('\\%03d' % v for v in code.encode('utf-8')) + '"'
        rid = str(uuid.uuid4()).upper()
        data = ('FFBridgeV01Request = {\n    session = "' + self.session + '",\n    id = "'
                + rid + '",\n    ' + field + '\n}\n').encode('ascii')
        request = self.directory / 'request.lua'
        flag = self.directory / 'pending.flag'
        require(not os.path.lexists(flag) and not os.path.lexists(request), 'BRIDGE_PENDING_RETAINED')
        owned = [(request, data, _create(request, data))]
        signal = (self.session + ' ' + rid + '\n').encode('ascii')
        try:
            owned.append((flag, signal, _create(flag, signal)))
        except OSError:
            self.retire(owned)
            raise
        self.pending = (rid, action, len(lines), challenge, owned, time.monotonic())
        return rid

    def retire(self, owned):
        _direct(self.directory, True)
        for path, data, original in owned:
            require(os.path.samestat(original, _direct(path)) and _read(path, len(data)) == data,
                    'BRIDGE_REQUEST_CHANGED')
        for path, _, original in reversed(owned):
            require(os.path.samestat(original, _direct(path)), 'BRIDGE_REQUEST_CHANGED')
            path.unlink()

    def poll(self):
        require(self.pending, 'BRIDGE_IDLE')
        rid, action, start, challenge, owned, sent = self.pending
        lines = self.inspect()[start:]
        key = self.session + ' ' + rid
        begin = '[FFBRIDGE] BEGIN ' + key
        ack = '[FFBRIDGE] ACK ' + key
        failure = '[FFBRIDGE] ERROR ' + key
        stopped = '[FFBRIDGE] STOPPED ' + self.session
        starts = [i for i, line in enumerate(lines) if line == begin]
        ends = [i for i, line in enumerate(lines) if line in (ack, failure) or line.startswith(failure + ' ')]
        require(len(starts) <= 1 and len(ends) <= 1, 'BRIDGE_DUPLICATE_REPLY')
        waiting = dict(id=rid, status='timeout' if time.monotonic() - sent >= 20 else 'pending')
        if not ends:
            return waiting
        end = ends[0]
        require(starts and starts[0] < end, 'BRIDGE_MISSING_BEGIN')
        output = lines[starts[0] + 1:end]
        success = lines[end] == ack
        if success and action == 'stop' and stopped not in lines[end + 1:]:
            return waiting
        if action == 'probe':
            success = success and output.count(challenge) == 1
            self.connected = success
        if action == 'stop' and success:
            self.stopped, self.connected = True, False
        self.retire(owned)
        self.pending = None
        error = 'BRIDGE_PROBE_FAILED' if lines[end] == ack else lines[end]
        return dict(id=rid, status='ack' if success else 'error', session=self.session,
                    output='\n'.join(output)[:65536], error='' if success else error[:2048])


def attach(home, token, pid):
    global _current
    with _lock:
        _current = _Bridge(home, token, pid)


def detach(token):
    global _current
    with _lock:
        if _current is None or _current.token != token:
            return False
        client, _current = _current, None
        if client.pending:
            try:
                client.retire(client.pending[4])
            except (OSError, RuntimeError):
                return False
        return True


def _active():
    require(_current is not None, 'BRIDGE_NO_SESSION')
    return _current


def status():
    with _lock:
        if not _current:
            return dict(status='inactive')
        client = _active()
        if client.inspect() is None:
            return dict(status='waiting')
        state = ('stopped' if client.stopped else 'pending' if client.pending
                 else 'connected' if client.connected else 'ready')
        return dict(status=state, session=client.session)


def probe():
    with _lock:
        return _active().submit('probe')


def send(code):
    with _lock:
        return _active().submit('code', code)


def stop():
    with _lock:
        return _active().submit('stop')


def poll():
    with _lock:
        return _active().poll()


def _bounded(value, limit):
    data = value.replace('\0', '\uFFFD').encode('utf-8')
    return data.decode() if len(data) <= limit else data[:limit-3].decode('utf-8', 'ignore') + '...'


def dispatch(slot, operation, session, request, code):
    """FrostBridgeV1. Una petición a la vez. Cada DLL debe demostrar su propia conexión."""
    with _lock:
        try:
            require(0 <= slot < 16 and operation in range(1, 6), 'BRIDGE_BAD_ARGUMENT')
            require((operation == 4) == bool(request) and (operation == 3) == bool(code), 'BRIDGE_BAD_ARGUMENT')
            client = _active()
            if operation == 1:
                require(not session, 'BRIDGE_BAD_ARGUMENT')
                state = status()['status']
                if state == 'connected' and slot not in client.slots:
                    state = 'ready'
                return state, client.session or '', '', '', ''
            require(session and session == client.session, 'BRIDGE_SESSION_CHANGED')
            if operation == 4:
                require(client.pending and client.owner == slot and client.pending[0] == request,
                        'BRIDGE_REQUEST_MISMATCH')
                action = client.pending[1]
                result = client.poll()
                if not client.pending:
                    client.owner = None
                    if action == 'probe' and client.connected:
                        client.slots.add(slot)
                    if not client.connected:
                        client.slots.clear()
                return (result['status'], session, request, _bounded(result.get('output', ''), 65536),
                        _bounded(result.get('error', ''), 2048))
            if operation != 2:
                require(slot in client.slots, 'BRIDGE_PROBE_REQUIRED')
            action = {2: 'probe', 3: 'code', 5: 'stop'}[operation]
            rid = client.submit(action, code)
            client.owner = slot
            if operation == 2:
                client.slots.discard(slot)
            return 'pending', session, rid, '', ''
        except RuntimeError as error:
            reason = str(error).split(' ', 1)[0]
            return 'refused', '', '', '', reason if reason.startswith('BRIDGE_') else 'BRIDGE_UNAVAILABLE'
        except (OSError, ValueError):
            return 'refused', '', '', '', 'BRIDGE_UNAVAILABLE'
