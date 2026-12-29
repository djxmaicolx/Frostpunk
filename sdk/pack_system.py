"""Package a FrostConfig/1 setting for Steam macOS 1.6.1 and FrostFramework 0.6."""
import argparse
import base64
import json
from pathlib import Path
import struct
import sys

from pack_example import ROOT, pack_files

import frostconfig

sys.path.insert(0, str(ROOT / "FrostEditor"))
import system_recipes

CATALOG = ROOT / "FrostEditor/Build/Systems.json"
FORMATS = {"bool": "?", "byte": "B", "ushort": "H", "int": "i", "float": "f"}


def catalog():
    rows = json.loads(CATALOG.read_bytes())
    return {row["id"]: row for row in rows}


def example(row, owner):
    """Use the published example and its hashes without reading game files."""
    family, resource = row["targetFamily"], row["resourceId"]
    fmt = "<" + FORMATS[row["kind"]]
    value = row["example"]
    data = struct.pack(fmt, value if row["kind"] == "float" else int(value))
    target = dict(baseSha256=row["baseSha256"], afterSha256=row["afterSha256"],
                  edits=[[row["offset"], len(data), data.hex()]])
    doc = dict(schema="FrostConfig/1", id=owner, targetFamily=family, resourceId=resource,
               resourcePath=row["resourcePath"], targets={"1.6.1": target})
    key = f"Config/{family}_{resource}.frostconfig.json"
    return {key: json.dumps(doc, sort_keys=True, separators=(",", ":")).encode()}


def build(system, *, value=None, framework=None):
    """Build an example offline or validate a custom value against local archives."""
    rows = catalog()
    if system not in rows:
        raise ValueError(f"Unknown system {system}. Use --list to see the available IDs.")
    if (value is None) != (framework is None):
        raise ValueError("Provide --value and --framework together for a custom setting.")
    owner = "system_" + system
    if value is None:
        files = example(rows[system], owner)
    else:
        encoded = system_recipes.compile_files(framework.resolve(), CATALOG, owner,
                                               {system: value}, frostconfig)
        files = {key: base64.b64decode(raw, validate=True) for key, raw in encoded.items()}
    for key, raw in files.items():
        frostconfig.validate_document(json.loads(raw), owner, key)
    manifest = dict(id=owner, name=f"System {system}", version="1.0.0", type="bundle",
                    gameVersion="1.6.1", framework=">=0.6", dependencies=[])
    return pack_files(manifest, files)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true", help="List IDs, fields and example values")
    parser.add_argument("system", nargs="?", help="Three-digit ID from --list, such as 002")
    parser.add_argument("output", nargs="?", type=Path, help="New ZIP outside the game")
    parser.add_argument("--value", type=float, help="Custom numeric value")
    parser.add_argument("--framework", type=Path, help="Installed FrostFramework directory for --value")
    args = parser.parse_args()
    if args.list:
        if args.system or args.output or args.value is not None or args.framework:
            parser.error("Use --list on its own.")
        for row in catalog().values():
            print(f"{row['id']}  {row['field']}  {row['before']:g} -> {row['example']:g}")
        return
    if not args.system or not args.output or args.output.suffix.lower() != ".zip":
        parser.error("Choose a system ID and a new .zip file.")
    try:
        raw = build(args.system, value=args.value, framework=args.framework)
        with args.output.open("xb") as output:
            output.write(raw)
    except (OSError, RuntimeError, ValueError, KeyError, TypeError, OverflowError, struct.error) as error:
        parser.error(str(error))
    print("Created", args.output)
    if args.system == "139":
        print("System 139 changes the building limit. Check for other mods that edit the same field.")


if __name__ == "__main__":
    main()
