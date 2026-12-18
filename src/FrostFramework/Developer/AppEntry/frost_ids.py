MASK = 0xffffffff

def murmur2(data, seed=0):

    m = 0x5bd1e995
    h = (seed ^ len(data)) & MASK

    offset = 0

    while len(data) - offset >= 4:

        k = int.from_bytes(
            data[offset:offset+4], "little"
        )

        k = (k * m) & MASK
        k ^= k >> 24
        k = (k * m) & MASK

        h = ((h * m) & MASK) ^ k

        offset += 4

    tail = data[offset:]

    if len(tail) == 3:
        h ^= tail[2] << 16

    if len(tail) >= 2:
        h ^= tail[1] << 8

    if tail:
        h ^= tail[0]
        h = (h * m) & MASK

    h ^= h >> 13
    h = (h * m) & MASK
    h ^= h >> 15

    return h & MASK

