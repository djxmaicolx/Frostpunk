'Check actual panel visibility via helper diagnostics.'
from __future__ import annotations

import json
import math
import os
from pathlib import Path
import stat
import time

PREFIX = b'FFUI/1 '
MAX_NEW_BYTES = 1024 * 1024
MAX_LINE = 16384
BOOL_FIELDS = ('active', 'key', 'visible', 'on_active_space', 'occlusion_visible',
               'editor_focused', 'hotkey_registered', 'presentation_requested')


def _object(pairs):
    value = {}
    for key, item in pairs:
        if key in value:
            raise ValueError('Duplicate panel diagnostic field.')
        value[key] = item
    return value


def valid_record(value, *, pid, game_pid, console_id):
    if not isinstance(value, dict):
        return False
    for key, expected in (('schema', 1), ('pid', pid), ('game_pid', game_pid)):
        if type(value.get(key)) is not int or value[key] != expected:
            return False
    if value.get('console_id') != console_id or type(value.get('attempt')) is not int or value['attempt'] < 0:
        return False
    if not isinstance(value.get('event'), str) or not isinstance(value.get('reason'), str):
        return False
    if any(type(value.get(key)) is not bool for key in BOOL_FIELDS):
        return False
    if type(value.get('level')) is not int:
        return False
    frame = value.get('frame')
    if not isinstance(frame, dict) or set(frame) != {'x', 'y', 'width', 'height'}:
        return False
    values = [value.get('monotonic'), value.get('unix_time'), *frame.values()]
    try:
        if any(type(item) not in {int, float} or not math.isfinite(item) for item in values):
            return False
    except OverflowError:
        return False
    return frame['width'] >= 0 and frame['height'] >= 0 and value['monotonic'] >= 0


class PanelObserver:
    'Read only data appended to the verified file since the request.'
    def __init__(self, path):
        self.path = Path(path)
        self.identity = None
        self.offset = 0
        self.start_offset = 0
        self.pending = b''
        self.discard_line = False
        self.total = 0
        try:
            fd, info = self._open()
        except FileNotFoundError:
            return
        try:
            self.identity = (info.st_dev, info.st_ino)
            self.offset = self.start_offset = info.st_size
            if self.offset:
                os.lseek(fd, self.offset - 1, os.SEEK_SET)
                self.discard_line = os.read(fd, 1) != b'\n'
        finally:
            os.close(fd)

    def _open(self):
        fd = os.open(self.path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
            os.close(fd)
            raise RuntimeError('Invalid or unowned panel diagnostic file.')
        return fd, info

    def read_new(self):
        try:
            fd, info = self._open()
        except FileNotFoundError:
            if self.identity is not None:
                raise RuntimeError('Panel diagnostics disappeared.')
            return []
        try:
            identity = (info.st_dev, info.st_ino)
            if self.identity is not None and self.identity != identity:
                raise RuntimeError('Panel diagnostics replaced.')
            self.identity = identity
            if info.st_size < self.offset:
                raise RuntimeError('Panel diagnostics truncated.')
            if self.total + info.st_size - self.offset > MAX_NEW_BYTES:
                raise RuntimeError('Panel diagnostics exceed the observation limit.')
            os.lseek(fd, self.offset, os.SEEK_SET)
            data = os.read(fd, min(MAX_NEW_BYTES - self.total, info.st_size - self.offset))
            self.offset += len(data)
            self.total += len(data)
        finally:
            os.close(fd)
        lines = (self.pending + data).split(b'\n')
        self.pending = lines.pop()
        decoded = []
        for line in lines:
            if self.discard_line:
                self.discard_line = False
                continue
            if len(line) > MAX_LINE or not line.startswith(PREFIX):
                continue
            try:
                decoded.append(json.loads(line[len(PREFIX):].decode('utf-8'), object_pairs_hook=_object))
            except (ValueError, UnicodeError):
                continue
        if len(self.pending) > MAX_LINE:
            self.pending = b''
            self.discard_line = True
        return decoded

    def wait(self, *, pid, game_pid, console_id, timeout=2.0, alive=None):
        deadline = time.monotonic() + timeout
        attempt = 0
        latest = None
        records = []
        while True:
            for record in self.read_new():
                if not valid_record(record, pid=pid, game_pid=game_pid, console_id=console_id):
                    continue
                if record['event'] == 'PRESENT_REQUEST' and record['attempt'] > attempt:
                    attempt = record['attempt']
                    latest = None
                if attempt == 0 or record['attempt'] != attempt:
                    continue
                records.append(record)
                records = records[-32:]
                if record['event'] in {'PRESENT_OBSERVED', 'STATE_CHANGED', 'HIDE_REQUEST', 'HIDDEN', 'SHUTDOWN'}:
                    latest = record
            if time.monotonic() >= deadline or (alive is not None and not alive()):
                break
            time.sleep(min(0.05, max(0, deadline - time.monotonic())))
        visible = bool(latest and latest['event'] not in {'HIDDEN', 'SHUTDOWN'} and
                       latest['presentation_requested'] and latest['visible'] and
                       latest['on_active_space'] and latest['occlusion_visible'])
        focused = bool(visible and latest['active'] and latest['key'] and latest['editor_focused'])
        return {'observed': latest is not None, 'visible': visible, 'focused': focused,
                'last': latest, 'records': records, 'start_offset': self.start_offset,
                'end_offset': self.offset, 'scope': 'AppKit state; not a screenshot or proof of human perception'}


def append_report(path, record):
    data = (json.dumps(record, ensure_ascii=False, allow_nan=False, separators=(',', ':')) + '\n').encode('utf-8')
    if len(data) > 65536:
        raise RuntimeError('Panel report too large.')
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW, 0o600)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
            raise RuntimeError('Invalid or unowned panel report destination.')
        import fcntl
        fcntl.flock(fd, fcntl.LOCK_EX)
        view = memoryview(data)
        while view:
            amount = os.write(fd, view)
            if amount <= 0:
                raise OSError('Incomplete diagnostic write.')
            view = view[amount:]
    finally:
        os.close(fd)
