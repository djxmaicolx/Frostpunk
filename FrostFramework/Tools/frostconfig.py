#!/usr/bin/env python3

import argparse
import hashlib
import struct
from pathlib import Path

MAGIC = 0x9E4D1506
POLYNOMIAL = 0x04C11DB7
REPOSITORY_OFFSET = 6

SUPPORTED_BASE = (
    "d3a61f1f10d1152ad631ad74ccebf3805"
    "c2fdbe52efa79ec901466dcc0d78e81"
)


def liquid_crc32(data):
    crc = 0

    for byte in data:
        crc ^= byte << 24

        for _ in range(8):
            crc = (
                (crc << 1)
                ^ (
                    POLYNOMIAL
                    if crc & 0x80000000 else 0
                )
            ) & 0xFFFFFFFF

    return crc


def decode_config(data):
    if len(data) < 12:
        raise ValueError("Invalid configuration header")

    length, magic, stored_crc = struct.unpack_from(
        "<III", data
    )

    payload = data[12:]

    if length != len(payload):
        raise ValueError("Payload length mismatch")

    if magic != MAGIC:
        raise ValueError("Unsupported configuration magic")

    if liquid_crc32(payload) != stored_crc:
        raise ValueError("Invalid Liquid Engine CRC")

    return payload


def build_config(original, repository):
    payload = decode_config(original)

    digest = hashlib.sha256(original).hexdigest()

    if digest != SUPPORTED_BASE:
        raise ValueError(
            "Unsupported configuration baseline"
        )

    if payload[REPOSITORY_OFFSET] != 0:
        raise ValueError(
            "Repository path is not empty"
        )

    if not repository.startswith("/"):
        raise ValueError(
            "An absolute repository path is required"
        )

    if "\x00" in repository:
        raise ValueError("Invalid repository path")

    repository = repository.rstrip("/") + "/"
    encoded = repository.encode("utf-8")

    result = (
        payload[:REPOSITORY_OFFSET]
        + encoded
        + payload[REPOSITORY_OFFSET:]
    )

    output = (
        struct.pack(
            "<III",
            len(result),
            MAGIC,
            liquid_crc32(result)
        )
        + result
    )

    decoded = decode_config(output)

    restored = (
        decoded[:REPOSITORY_OFFSET]
        + decoded[
            REPOSITORY_OFFSET + len(encoded):
        ]
    )

    if restored != payload:
        raise ValueError(
            "Original payload restoration failed"
        )

    return output


def main():
    parser = argparse.ArgumentParser(
        description="FrostConfig v0.1.0"
    )

    parser.add_argument("original", type=Path)
    parser.add_argument("repository")
    parser.add_argument("output", type=Path)

    args = parser.parse_args()

    try:
        original = args.original.read_bytes()

        result = build_config(
            original,
            args.repository
        )


        with args.output.open("xb") as file:
            file.write(result)

        print("FrostConfig v0.1.0")
        print("Repository:", args.repository)
        print("Original size:", len(original))
        print("Generated size:", len(result))
        print("CRC:", hex(liquid_crc32(result[12:])))
        print("SHA256:", hashlib.sha256(result).hexdigest())
        print("Output:", args.output)
        print("CONFIG GENERATION: PASSED")

    except (OSError, ValueError) as exc:
        parser.exit(2, f"ERROR: {exc}\n")


if __name__ == "__main__":
    main()
