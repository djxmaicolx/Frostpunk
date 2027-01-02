"""Codifica la composición de FrostScenarioGroups/1 para el panel nativo de Windows."""
import re
import struct
import zlib


def _check(condition, field):
    if not condition:
        raise ValueError('SCENARIO_GROUPS_' + field)


def _text(value, limit, field, *, blank=False):
    _check(isinstance(value, str) and value and value.isprintable()
           and (blank or value.strip()), field)
    data = value.encode('utf-8')
    _check(len(data) <= limit, field)
    return data


def encode_groups(manifest):
    """FSG1 en little endian. Conserva el orden, los GUID binarios y los segundos."""
    _check(isinstance(manifest, dict) and manifest.get('schema') == 'FrostScenarioGroups/1', 'SCHEMA')
    groups = manifest.get('groups')
    _check(isinstance(groups, list) and 2 <= len(groups) <= 0x7fffffff, 'LIST')
    ids, guids = set(), set()
    body = bytearray()
    for index, group in enumerate(groups):
        _check(isinstance(group, dict) and {'id', 'label', 'scenarios'} <= group.keys()
               <= {'id', 'label', 'scenarios', 'titleFrames', 'emptyText'}, 'ITEM')
        name = group['id']
        _check(isinstance(name, str) and re.fullmatch('[a-z][a-z0-9_-]{0,46}', name)
               and name not in ids, 'ID')
        ids.add(name)
        label = _text(group['label'], 63, 'LABEL')
        scenarios = group['scenarios']
        _check(isinstance(scenarios, list) and len(guids) + len(scenarios) <= 0x7fffffff, 'SCENARIOS')
        if not index:
            _check(name == 'main' and not scenarios, 'MAIN')
        if index and not scenarios:
            empty = _text(group.get('emptyText'), 120, 'EMPTY')
        else:
            _check('emptyText' not in group, 'EMPTY')
            empty = b''
        frames = group.get('titleFrames', [])
        if 'titleFrames' in group:
            _check(len(scenarios) == 1 and isinstance(frames, list)
                   and 1 <= len(frames) <= 32, 'FRAMES')
        body.extend(struct.pack('<BBBBI', len(name), len(label), len(empty), len(frames), len(scenarios)))
        body.extend(name.encode('ascii') + label + empty)
        for guid in scenarios:
            _check(isinstance(guid, str) and re.fullmatch('[a-fA-F0-9]{32}', guid), 'GUID')
            raw = bytes.fromhex(guid)
            _check(any(raw) and raw not in guids, 'GUID')
            guids.add(raw)
            body.extend(raw)
        for frame in frames:
            _check(isinstance(frame, dict) and frame.keys() == {'text', 'duration'}, 'FRAMES')
            text = _text(frame['text'], 127, 'FRAMES', blank=True)
            duration = frame['duration']
            _check(type(duration) in (float, int) and 0.06 <= duration <= 60, 'FRAMES')
            body.extend(struct.pack('<Bd', len(text), duration) + text)
    _check(len(body) <= 1024 * 1024 - 16, 'SIZE')
    return struct.pack('<4sIII', b'FSG1', len(groups), len(guids), zlib.crc32(body)) + body
