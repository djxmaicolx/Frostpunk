'Change only Repository after checking the format, CRC and previous value.'
import struct
import frostconfig as codec

PREFIX = bytes.fromhex('00c800000000')


def repository(data):
    payload = codec.decode_config(data)
    if not payload.startswith(PREFIX):
        raise ValueError('Unrecognized config.bin format. File unchanged.')
    value, end, rest = payload[len(PREFIX):].partition(b'\0')
    if not end or len(rest)<32 or len(value)>4096:
        raise ValueError('Invalid Repository field.')
    return value.decode('utf-8'), rest


def replace(data, expected, target):
    value, rest = repository(data)
    if value != expected:
        raise ValueError('Another installation uses Repository. Settings preserved.')
    if target and (not target.startswith('/') or not target.endswith('/') or '\0' in target):
        raise ValueError('Invalid Repository path.')
    payload = PREFIX + target.encode('utf-8') + b'\0' + rest
    result = struct.pack('<III',len(payload),codec.MAGIC,codec.liquid_crc32(payload))+payload
    if repository(result)!=(target,rest):
        raise ValueError('Could not verify the Repository change.')
    return result
