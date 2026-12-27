"""Build one of the source examples into a data ZIP for FrostFramework 0.6."""
import argparse
import io
import json
from pathlib import Path
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "FrostFramework/Developer/AppEntry"))
import mods

EXAMPLES = {
    "BuildingBalance": "Gameplay/Gameplay.json",
    "InsulatedFrames": "Technologies/custom_tech.frosttree.json",
    "MenuLayout": "Menu/main_menu.frostmenu.json",
    "ResourceRoads": "Maps/resources_roads.frostdesign.json",
    "ThermalCharter": "Laws/hope_law.frosttree.json",
}


def build(example, *, check_source=False):
    """Read only the declared JSON pair. Recompute the digest in the ZIP."""
    folder = ROOT / "examples" / example
    key = EXAMPLES[example]
    manifest, _ = mods.manifest(folder)
    if set(manifest["content"]) != {key} or not mods.ID.fullmatch(manifest["id"]):
        raise ValueError(f"Unexpected example manifest in {example}")
    source = mods.api.safe_path(folder, key)
    data, record = mods.api.read_verified(source, max_bytes=131072)
    mods.api.parse_json(data)
    if check_source and manifest["content"][key] != record["sha256"]:
        raise ValueError(f"Stale content hash in {example}")
    manifest["content"][key] = record["sha256"]
    header = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode()
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as archive:
        for name, payload in (("mod.json", header), (key, data)):
            member = zipfile.ZipInfo(manifest["id"] + "/" + name)
            member.create_system = 3
            member.external_attr = 0o100644 << 16
            archive.writestr(member, payload, compress_type=zipfile.ZIP_DEFLATED)
    raw = stream.getvalue()
    mods.read_archive(raw)
    return raw


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("example", choices=sorted(EXAMPLES))
    parser.add_argument("output", type=Path, help="New .zip file outside the game")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".zip":
        parser.error("Choose a .zip output file")
    try:
        raw = build(args.example)
        with args.output.open("xb") as output:
            output.write(raw)
    except (OSError, RuntimeError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))
    print("Created", args.output)


if __name__ == "__main__":
    main()
