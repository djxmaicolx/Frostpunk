"""Check public source against the published macOS packages without starting the game."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE / "Developer/AppEntry"))
import gameplay_resources as gameplay
import mods
import menu_templates

sys.path.insert(0, str(ROOT / "sdk"))
import export as sdk


def require(ok, key):
    if not ok:
        raise ValueError(f"Check failed for {key}")


def main():
    packages = ROOT / "downloads"
    require(not (ROOT / "src").exists() and not (ROOT / "stable").exists(), "unexpected parallel source tree")
    sums = {}
    for line in (packages / "SHA256SUMS").read_text().splitlines():
        digest, name = line.split("  ", 1)
        require(name not in sums, "duplicate checksum")
        sums[name] = digest
    require(len(sums) == 4 and set(sums) == {p.name for p in packages.glob("*.zip")}, "one ZIP per project")
    for target in ("FrostFramework", "FrostTrainer", "FrostTrace", "FrostMultiplayer"):
        path, = packages.glob(target + "-*.zip")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == sums[path.name], path.name)
        with zipfile.ZipFile(path) as archive:
            if target == "FrostFramework":
                package = json.loads(archive.read("FrostFramework/Tools/Package.json"))
                require(path.name == f"FrostFramework-{package['release']}-macOS.zip", "release label")
                files = package["files"]
                members = {f"FrostFramework/{name}" for name in files}
                members.add("FrostFramework/Tools/Package.json")
                require(len(archive.infolist()) == len(members) and set(archive.namelist()) == members,
                        "package inventory")
                for name, record in files.items():
                    require(not name.startswith("Repository/"), "startup files must be created locally")
                    key = "FrostFramework/" + name
                    data = archive.read(key)
                    require(hashlib.sha256(data).hexdigest() == record["sha256"]
                            and len(data) == record["bytes"]
                            and archive.getinfo(key).external_attr >> 16 & 0o777 == record["mode"], key)
                for name in ("loader.lua", "Core/Content.lua", "Developer/AppEntry/gameplay_resources.py",
                             "Developer/AppEntry/frostmaps.py", "Developer/AppEntry/frosttrees.py",
                             "Tools/frostinstall.py"):
                    require((HERE / name).is_file(), name)
                for src in HERE.rglob("*"):
                    rel = src.relative_to(HERE)
                    if (not src.is_file() or rel.parts[0] == "Mods" or "__pycache__" in rel.parts
                            or rel.as_posix() in {"README.md", "check.py"} or src.name.startswith(".")):
                        continue
                    key = src.relative_to(ROOT).as_posix()
                    require(key in archive.namelist() and archive.read(key) == src.read_bytes(), key)
                app = "FrostFramework/Developer/AppEntry/"
                profile = json.loads(archive.read(app + "GameplayProfile.json"))
                uuid = json.loads(archive.read(app + "DeveloperR2.json"))["baseline"]["game_uuid"]
                example = ROOT / "examples/Gameplay.json"
                plan = json.loads(example.read_bytes())
                merged, _ = sdk.combine([example], profile)
                require(not merged["mods"]["tent_test"]["enabled"], "merge must reset activation")
                require(gameplay.select(merged, profile) == ({}, []), "inactive preset")
                merged["mods"]["tent_test"]["enabled"] = True
                require(merged == plan, "preset round trip")
                fields, owners = gameplay.select(plan, profile)
                field, = [v for group in fields.values() for v in group]
                require(owners == ["tent_test"] and field[2:] == (10, 5), "tent price")
                plan["mods"]["other"] = plan["mods"]["tent_test"]
                try:
                    gameplay.select(plan, profile)
                except ValueError as exc:
                    if not str(exc).startswith("GAMEPLAY_CONFLICT"):
                        raise
                else:
                    raise ValueError("Expected conflicting owners")
                continue
            folder = HERE / "Mods" / target
            source = json.loads((folder / "mod.json").read_bytes())
            spec = json.loads(archive.read(target + "/mod.json"))
            mods.validate(source, uuid)
            for key in ("id", "version", "api", "game_uuid"):
                require(source[key] == spec[key], key)
            library = archive.read(target + "/mod.dylib")
            require(hashlib.sha256(library).hexdigest() == spec["sha256"], target)
            if target == "FrostTrace":
                for name in ("collector.py", "Trace.json"):
                    require(archive.read(target + "/" + name) == (folder / name).read_bytes(), name)
            elif target == "FrostTrainer":
                menu_templates.frost_ui.validate_hud(source["cityHUD"])
                require(spec["cityHUD"] == source["cityHUD"], "trainer HUD")
            elif target == "FrostMultiplayer":
                menu_templates.validate(spec["mainMenu"])
                lua = (folder / "Lobby.lua").read_bytes().partition(b"\n")[2]
                require(lua in library, "lobby source")
    print("Source, package hashes, mod identities, UI, preset round trip, tent cost and conflict checks passed.")


if __name__ == "__main__":
    main()
