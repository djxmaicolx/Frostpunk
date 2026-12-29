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


# These single-file examples carry their package path and stable ID here.
SAMPLES = {
    "BeaconResearch": "Technologies/BeaconResearch.frosttree.json",
    "CoalDelivery": "Events/CoalDelivery.frosttree.json",
    "CoalReserve": "Maps/CoalReserve.frostdesign.json",
    "ColdMorning": "Maps/ColdMorning.frostdesign.json",
    "CompactMenu": "Menu/CompactMenu.frostmenu.json",
    "DeliveryChoice": "Events/DeliveryChoice.frosttree.json",
    "EarlyShift": "Maps/EarlyShift.frostdesign.json",
    "ExtraWorkers": "Maps/ExtraWorkers.frostdesign.json",
    "MenuLabels": "Menu/MenuLabels.frostmenu.json",
    "MenuPosition": "Menu/MenuPosition.frostmenu.json",
    "MorningDelivery": "Events/MorningDelivery.frosttree.json",
    "MoveStockpile": "Maps/MoveStockpile.frostmap.json",
    "PublicWorks": "Technologies/PublicWorks.frosttree.json",
    "ReadySawmill": "Maps/ReadySawmill.frostdesign.json",
    "RoadJunction": "Maps/RoadJunction.frostdesign.json",
    "SawmillResearch": "Technologies/SawmillResearch.frosttree.json",
    "SettingsLabel": "Menu/SettingsLabel.frostmenu.json",
    "SmallMenu": "Menu/SmallMenu.frostmenu.json",
    "SoupCooldown": "Laws/SoupCooldown.frosttree.json",
    "SoupTitle": "Laws/SoupTitle.frosttree.json",
    "SpacedMenu": "Menu/SpacedMenu.frostmenu.json",
    "TimberCrates": "Maps/TimberCrates.frostdesign.json",
}
EXAMPLES.update(SAMPLES)


def build_sample(example):
    key = SAMPLES[example]
    source = mods.api.safe_path(ROOT / "examples/data", Path(key).name)
    data, _ = mods.api.read_verified(source, max_bytes=131072)
    mods.api.parse_json(data)
    manifest = dict(id="demo_" + example.lower(), name=example, version="1.0.0",
                    type="bundle", gameVersion="1.6.1", framework=">=0.6", dependencies=[])
    return pack_files(manifest, {key: data})


def build(example, *, check_source=False):
    """Package one known example, computing the digest from the current source."""
    if example in SAMPLES:
        return build_sample(example)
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
    return pack_files(manifest, {key: data})


def pack_files(manifest, files):
    """Build a reproducible data ZIP and check it with the public reader."""
    manifest = dict(manifest, content={key: mods.api.sha(data) for key, data in files.items()})
    header = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode()
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as archive:
        for name, payload in [("mod.json", header), *sorted(files.items())]:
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
