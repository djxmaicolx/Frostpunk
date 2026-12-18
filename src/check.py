"""Check public source against the published macOS packages without starting the game."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE / "FrostFramework/Developer/AppEntry"))
import gameplay_resources as gameplay
import mods
import menu_templates


def require(ok, key):
    if not ok:
        raise ValueError(f"Check failed for {key}")


def main():
    packages = ROOT / "downloads"
    sums = {}
    for line in (packages / "SHA256SUMS").read_text().splitlines():
        digest, name = line.split("  ", 1)
        sums[name] = digest
    for target in ("FrostFramework", "FrostTrainer", "FrostTrace", "FrostMultiplayer"):
        path, = packages.glob(target + "-*.zip")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == sums[path.name], path.name)
        with zipfile.ZipFile(path) as archive:
            if target == "FrostFramework":
                for src in (HERE / target).rglob("*"):
                    if src.suffix in {".lua", ".py"}:
                        require(archive.read(src.relative_to(HERE).as_posix()) == src.read_bytes(), src.name)
                app = "FrostFramework/Developer/AppEntry/"
                profile = json.loads(archive.read(app + "GameplayProfile.json"))
                uuid = json.loads(archive.read(app + "DeveloperR2.json"))["baseline"]["game_uuid"]
                plan = json.loads((ROOT / "examples/Gameplay.json").read_bytes())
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
    print("Source, package hashes, mod identities, UI, tent cost and conflict checks passed.")


if __name__ == "__main__":
    main()
