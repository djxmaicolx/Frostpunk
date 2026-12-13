'Compare the original and signed x86_64 images without launching Frostpunk.'
import hashlib
import struct


def sha(data):
    return hashlib.sha256(data).hexdigest()


def parse(data):
    if len(data) < 32 or struct.unpack_from('<I', data)[0] != 0xfeedfacf:
        raise ValueError('Expected a thin little-endian 64-bit Mach-O file.')
    header = struct.unpack_from('<8I', data)
    if header[1] != 0x01000007 or header[4] > 256 or 32 + header[5] > len(data):
        raise ValueError('Invalid x86_64 header.')
    at, sections, signature, uuid, mutable = 32, {}, None, None, []
    for _ in range(header[4]):
        cmd, size = struct.unpack_from('<II', data, at)
        if size < 8 or at + size > 32 + header[5]:
            raise ValueError('Load command outside allowed range.')
        if cmd == 0x1d:
            if size != 16 or signature is not None:
                raise ValueError('Invalid LC_CODE_SIGNATURE.')
            signature = struct.unpack_from('<II', data, at + 8)
            mutable.append((at + 8, at + 16))
        elif cmd == 0x1b:
            uuid = data[at + 8:at + 24].hex()
        elif cmd == 0x19:
            name = data[at + 8:at + 24].split(b'\0')[0].decode()
            nsects = struct.unpack_from('<I', data, at + 64)[0]
            if 72 + 80 * nsects != size:
                raise ValueError('Invalid section table.')
            if name == '__LINKEDIT':
                mutable.extend([(at + 32, at + 40), (at + 48, at + 56)])
            for n in range(nsects):
                p = at + 72 + n * 80
                section = data[p:p + 16].split(b'\0')[0].decode()
                length = struct.unpack_from('<Q', data, p + 40)[0]
                offset, _, _, _, flags = struct.unpack_from('<5I', data, p + 48)
                zero = (flags & 0xff) in (1, 0xc, 0x12)
                if not zero and offset + length > len(data):
                    raise ValueError('Section outside file bounds.')
                sections[name + '/' + section] = {
                    'bytes': length, 'offset': offset, 'zero_fill': zero,
                    'sha256': None if zero else sha(data[offset:offset + length])}
        at += size
    if at != 32 + header[5] or not signature or not uuid:
        raise ValueError('Missing signature or unexpected UUID.')
    offset, length = signature
    if offset + length > len(data):
        raise ValueError('Signature outside file bounds.')
    return {'header': header, 'sections': sections, 'uuid': uuid,
            'signature_offset': offset, 'signature_size': length, 'mutable': mutable}


def compare(original, installed):
    before, after = parse(original), parse(installed)
    if before['header'] != after['header'] or before['uuid'] != after['uuid']:
        raise ValueError('Signing changed the game header or UUID.')
    if before['sections'] != after['sections']:
        raise ValueError('A game section changed. Installation rejected.')
    if before['signature_offset'] != after['signature_offset'] or before['mutable'] != after['mutable']:
        raise ValueError('Signing moved structures outside the allowed range.')
    limit = before['signature_offset']
    left, right = bytearray(original[:limit]), bytearray(installed[:limit])
    for first, last in before['mutable']:
        left[first:last] = right[first:last] = bytes(last - first)
    if left != right:
        raise ValueError('Unexpected changes outside the signature and its size fields.')
    return {'status': 'PASS', 'uuid': before['uuid'], 'sections_unchanged': before['sections'],
            'prefix_before_signature_unchanged_except_size_fields': True,
            'original_sha256': sha(original), 'installed_sha256': sha(installed),
            'original_signature_size': before['signature_size'],
            'installed_signature_size': after['signature_size'],
            'signature_offset': limit, 'allowed_header_ranges': before['mutable']}
