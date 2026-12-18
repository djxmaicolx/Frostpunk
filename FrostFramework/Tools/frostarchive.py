#!/usr/bin/env python3




from pathlib import Path

from collections import defaultdict, Counter

from datetime import datetime

import hashlib

import struct

import json

import zlib

MASK = 0xffffffff

ENTRY = struct.Struct("<IQQQB")

MAX_SCRIPT = 8 * 1024 * 1024

def check(value, message):
    if not value:
        raise RuntimeError(message)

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

def read_catalog(log):

    catalog = defaultdict(set)

    log = Path(log)

    for raw in log.read_bytes().splitlines():

        if not raw:
            continue

        ident = murmur2(raw)

        catalog[ident].add(
            raw.decode("utf-8", errors="replace")
        )

    return {
        key: sorted(values)
        for key, values in catalog.items()
    }

def read_index(idx):

    content = idx.read_bytes()

    check(len(content) >= 11, "Invalid IDX header")

    count = struct.unpack_from("<Q", content, 3)[0]

    check(
        len(content) == 11 + count * ENTRY.size,
        "Unsupported IDX layout: " + str(idx)
    )

    dat = idx.with_suffix(".dat")

    check(dat.is_file(), "Missing DAT: " + str(dat))

    dat_size = dat.stat().st_size

    entries = defaultdict(list)

    for i in range(count):

        ident, stored, expanded, offset, flag = (
            ENTRY.unpack_from(
                content, 11 + i * ENTRY.size
            )
        )

        check(
            offset + stored <= dat_size,
            "Invalid DAT offset: " + str(idx)
        )

        entries[ident].append(
            (stored, expanded, offset, flag)
        )

    return dat, entries

def read_script(dat, entry):

    stored, expanded, offset, flag = entry

    check(
        stored <= MAX_SCRIPT and expanded <= MAX_SCRIPT,
        "Script exceeds extraction limit"
    )

    with dat.open("rb") as file:

        file.seek(offset)
        raw = file.read(stored)

    check(len(raw) == stored, "Incomplete read")

    if flag == 1:

        decoder = zlib.decompressobj(31)

        raw = decoder.decompress(
            raw, MAX_SCRIPT + 1
        )

        check(
            not decoder.unconsumed_tail,
            "Decompression limit exceeded"
        )

    elif flag != 0:

        raise RuntimeError(
            "Unknown compression flag"
        )

    check(
        len(raw) == expanded,
        "Expanded size mismatch"
    )

    return raw

def classify(data):

    if data.startswith(b"\x1bLua"):
        return "LUA BYTECODE"

    try:
        text = data.decode("utf-8")

        if "\x00" not in text:
            return "TEXT"

    except UnicodeDecodeError:
        pass

    return "UNKNOWN BINARY"

def describe(ident, catalog):

    names = catalog.get(ident, [])

    return " | ".join(names) if names else "UNKNOWN"
