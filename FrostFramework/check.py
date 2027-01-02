"""Verify the public downloads and their release manifests without running Frostpunk."""
import hashlib
import json
from pathlib import Path, PurePosixPath
import plistlib
import stat
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PACKAGES = {
    "Frostland-Atlas.zip": ("Frostland/manifest.json", "Frostland/"),
    "FrostFramework-0.6-macOS.zip": ("FrostFramework/Tools/Package.json", "FrostFramework/"),
    "FrostFramework-0.6-Windows.zip": ("FrostFramework/Package.json", ""),
    "FrostEditor-0.40.0-macOS.zip": ("FrostEditor-0.40.0.app/Contents/Info.plist", "FrostEditor-0.40.0.app/Contents/"),
    "FrostEditor-0.39.0-Windows.zip": ("FrostEditor/Package.json", "FrostEditor/"),
    "FrostMapEditor-0.4.0-macOS.zip": ("FrostMapEditor/mod.json", "FrostMapEditor/"),
    "FrostMapEditor-0.1.0-Windows.zip": ("FrostMapEditor/mod.json", "FrostMapEditor/"),
    "FrostTrainer-1.4.0.zip": ("FrostTrainer/mod.json", "FrostTrainer/"),
    "FrostMultiplayer-0.17.0-alpha-macOS.zip": ("FrostMultiplayer/mod.json", "FrostMultiplayer/"),
}

sys.path[:0] = [str(HERE), str(HERE / "Developer/AppEntry"), str(ROOT / "sdk")]
import gameplay_resources as gameplay
import export as sdk
import pack_example
from source_audit import audit_source
from shared_core import audit_pair
from Behaviors.build import runtime_bundle


# The Mac download supplies generated profiles and manifests.
APP = "Developer/AppEntry/"
PACKAGED_ONLY = {
    "Console/Manifest.json", "Console/Support/L3b/Bundle.json",
    "Developer/AutoDevConsole/BackendReference.json", "Developer/AutoDevConsole/Manifest.json",
    "Tools/Package.json",
} | {APP + name for name in (
    "EndlessProfile.json", "GameplayAccelerated.json", "GameplayExtended.json",
    "GameplayProfile.json", "GameplayRange.json", "GameplayResearch.json", "Manifest.json",
    "MapProfile.json",
    "TerrainProfile.json", "TreeProfile.json",
)}


def require(condition, label):
    if not condition:
        raise ValueError(f"Check failed for {label}")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def inventory(archive):
    members = set()
    for entry in archive.infolist():
        path = PurePosixPath(entry.filename)
        require(not entry.is_dir() and entry.filename not in members and not path.is_absolute()
                and ".." not in path.parts and "\\" not in entry.filename
                and not stat.S_ISLNK(entry.external_attr >> 16), entry.filename)
        members.add(entry.filename)
    require(archive.testzip() is None, "ZIP CRC")
    return members


def check_preset(archive, prefix):
    profile = json.loads(archive.read(prefix + "Developer/AppEntry/GameplayProfile.json"))
    example = ROOT / "examples/Gameplay.json"
    merged, _ = sdk.combine([example], profile)
    require(gameplay.select(merged, profile) == ({}, []), "inactive preset")
    merged["mods"]["tent_test"]["enabled"] = True
    require(merged == json.loads(example.read_bytes()), "preset round trip")
    fields, owners = gameplay.select(merged, profile)
    field, = [value for group in fields.values() for value in group]
    require(owners == ["tent_test"] and field[2:] == (10, 5), "tent price")


def check_mac_framework(archive, members, prefix, manifest):
    source_names = {key[len(prefix):] for key in members}
    require(PACKAGED_ONLY <= source_names, "Mac profiles and manifests")
    for name in source_names - PACKAGED_ONLY:
        source = HERE / name
        key = prefix + name
        require(source.is_file() and not source.is_symlink() and source.read_bytes() == archive.read(key)
                and (source.stat().st_mode & 0o111) == (archive.getinfo(key).external_attr >> 16 & 0o111), name)
    audit_source(archive.filename)
    native = prefix + APP + "Native/Behaviors/"
    for name in ("host.c", "json.lua", "runtime.lua"):
        require(archive.read(native + name) == (ROOT / "sdk/Behaviors" / name).read_bytes(), name)
    require(digest(archive.read(manifest)) == "74f7032222b7cb6a75d3d8e8d492e454d483072eda8627edeaab114e21dc6dfb",
            "current Mac package")
    check_preset(archive, prefix)


def check_mac_editor(archive, prefix):
    resources = prefix + "Resources/"
    audited = (ROOT / "FrostEditor/Build/AuditedSources.sha256").read_text().splitlines()
    require(len(archive.infolist()) == 282 and len({line.split("  ", 1)[1] for line in audited}) == len(audited) == 229,
            "editor build 99 inventory and audited resources")
    for line in audited:
        checksum, name = line.split("  ", 1)
        require(digest(archive.read(prefix + name)) == checksum, name)
    # Verify the embedded SDK against the editor release it shipped with.
    # Its audited file list above includes the exporter and AppEntry readers.
    require(digest(Path(archive.filename).read_bytes()) ==
            "836e67b182121b90ae9b897a0b278bd8f85ecfe79714e7c5b6fbfac7e79346e0",
            "released editor and SDK")
    catalog = ROOT / "FrostEditor/packages/frost-blocks-core"
    for template in [catalog / "catalog.json", *catalog.glob("ff_*.json")]:
        require(archive.read(resources + "BlocksSDK/Catalog/" + template.name) == template.read_bytes(),
                template.name)
    require(len(json.loads(archive.read(resources + "Systems.json"))) == 149, "editor systems")


def check_package(path, manifest, prefix):
    with zipfile.ZipFile(path) as archive:
        members = inventory(archive)
        if manifest.endswith("Info.plist"):
            info = plistlib.loads(archive.read(manifest))
            require(info["CFBundleShortVersionString"] == "0.40.0" and info["CFBundleVersion"] == "99"
                    and info["CFBundleExecutable"] == "FrostEditor", path.name)
            require(all(name.startswith(prefix) for name in members), "Mac editor bundle")
            for name in ("MacOS/FrostEditor", "MacOS/Thumbnails", "Resources/BehaviorLab"):
                key = prefix + name
                require(archive.read(key).startswith(bytes.fromhex("cffaedfe"))
                        and archive.getinfo(key).external_attr >> 16 & 0o111, key)
            require(prefix + "_CodeSignature/CodeResources" in members, "Mac editor signature inventory")
            check_mac_editor(archive, prefix)
            return

        info = json.loads(archive.read(manifest))
        if manifest.endswith("mod.json"):
            check_extra(path, archive, members, prefix, info)
            return

        if "files" in info:
            expected = {prefix + name for name in info["files"]}
            require(members == expected | {manifest}, path.name)
            for name, record in info["files"].items():
                key = prefix + name
                data = archive.read(key)
                if path.name == "Frostland-Atlas.zip":
                    require(data == (ROOT / key).read_bytes()
                            and archive.getinfo(key).external_attr >> 16 == 0o100644, key)
                if isinstance(record, str):
                    require(digest(data) == record, key)
                else:
                    require(digest(data) == record["sha256"] and len(data) == record["bytes"]
                            and archive.getinfo(key).external_attr >> 16 & 0o777 == record["mode"], key)
            if path.name.startswith("FrostFramework-"):
                is_mac = path.name.endswith("-macOS.zip")
                require((info["release"], info["build"]) == ("0.6", 14), path.name)
                require(not any("/Repository/" in key for key in members), "local startup files")
                if is_mac:
                    check_mac_framework(archive, members, prefix, manifest)
                else:
                    require(info["core_build"] == 14 and info["panel_api"] == 1
                            and info["core_source"] == "068a962ba162dee115e1f4cffacfe66cf480c9a595586283bdc8af0bd2bb4978",
                            "Windows build inputs")
                    for item in ("ModAPI.h", "Runtime/city_windows.py", "Runtime/runtime.py",
                                 "Runtime/bridge_windows.py", "Runtime/selector_windows.py",
                                 "Runtime/Steam20303936.json", "Runtime/BuildingWindows.json",
                                 "Runtime/platform_windows.py", "Runtime/panel_host.py", "Runtime/panel_server.py"):
                        folder = HERE / "Windows"
                        if item.endswith("panel_server.py"):
                            folder /= "Utilities"
                        require(archive.read("FrostFramework/" + item) == (folder / Path(item).name).read_bytes(), item)
                    require(archive.read("dinput8.ini") == (HERE / "Windows/dinput8.ini").read_bytes(),
                            "Windows loader settings")
                    require(archive.read("FrostFramework/LEEME.txt") ==
                            (HERE / "Windows/LEEME.txt").read_bytes().replace(b"@RELEASE@", b"0.6"),
                            "Windows release notes")
                    require(runtime_bundle("plugin") in archive.read("FrostFramework/Runtime/Behaviors.dll"),
                            "Windows behavior VM")
            elif path.name.startswith("FrostEditor-"):
                require(runtime_bundle("windows") in archive.read("FrostEditor/Runtime/BehaviorLab.exe"),
                        "Windows editor behavior VM")
            return

        raise ValueError(f"Unknown package format for {path.name}")


def check_extra(path, archive, members, prefix, info):
    """Check native releases against the public sources and the selected platform ABI."""
    ident = prefix.rstrip("/")
    source = HERE / "Mods" / ident
    windows = path.name.endswith("-Windows.zip")
    mac_uuid = "381A9DB7-5849-39B1-85BC-208861544E41"
    win_uuid = "031dbfe529256b7bf532aa11bfaf8ef75ef0618aa0492a970e532566342ba19d"
    require(ident in {"FrostMapEditor", "FrostMultiplayer", "FrostTrainer"}
            and info["id"] == ident and info["api"] == 1
            and info["game_uuid"] == (win_uuid if windows else mac_uuid), path.name)
    files = {"mod.json"}
    if not windows:
        files.add("mod.dylib")
        mac = archive.read(prefix + "mod.dylib")
        require(mac[:8] == bytes.fromhex("cffaedfe07000001") and b"FrostCreateModV1" in mac
                and digest(mac) == info["sha256"], ident + " Mac x86_64")
        spec = json.loads((source / "mod.json").read_bytes())
        spec["sha256"] = digest(mac)
    if windows or ident == "FrostTrainer":
        files.add("mod.dll")
        win = archive.read(prefix + "mod.dll")
        pe = int.from_bytes(win[60:64], "little")
        require(win.startswith(b"MZ") and win[pe:pe + 6] == bytes.fromhex("504500006486")
                and b"FrostCreateModV1" in win, ident + " Windows x64")
    if ident == "FrostTrainer":
        require(not windows and path.name == "FrostTrainer-1.4.0.zip" and info["version"] == "1.4.0", ident)
        spec["windows"] = dict(game_uuid=win_uuid, sha256=digest(win))
    elif ident == "FrostMultiplayer":
        require(not windows and info["version"] == "0.17.0" and info["framework"] == ">=0.6", ident)
        require((source / "Lobby.lua").read_bytes() + b"\0" in mac, "Multiplayer lobby script")
        images = info["mainMenu"]["frostUI"]["pages"]["HOME"]
        targets = spec["mainMenu"]["frostUI"]["pages"]["HOME"]
        require(len(images) == len(targets) == 2, "Multiplayer artwork")
        for image, target in zip(images, targets):
            start = image["offset"]
            pixels = mac[start:start + 512 * 512 * 4]
            require(start >= 0 and len(pixels) == 512 * 512 * 4, "Multiplayer image bounds")
            target.update(offset=start, sha256=digest(pixels))
    elif windows:
        panel = HERE / "Windows/Utilities/Map"
        tag = b'  <script defer src="terrain.js"></script>\n'
        html = (panel / "index.html").read_bytes()
        require(html.count(tag) == 1, "Map panel script")
        assets = {
            "index.html": html.replace(tag, b""),
            "tool.py": (panel / "tool.py").read_bytes(),
            "style.css": (panel / "style.css").read_bytes(),
            "panel.js": (panel / "terrain.js").read_bytes() + b"\n" + (panel / "panel.js").read_bytes(),
        }
        files.update(assets)
        spec = dict(id=ident, version="0.1.0", type="native", api=1, game_uuid=win_uuid,
                    sha256=digest(win), panel={name: digest(raw) for name, raw in assets.items()})
        for name, data in assets.items():
            require(archive.read(prefix + name) == data, "Windows map panel " + name)
    else:
        files.add("Recipe.json")
        recipe = archive.read(prefix + "Recipe.json")
        require(info["version"] == "0.4.0" and recipe == (source / "Recipe.json").read_bytes()
                and json.loads(recipe)["schema"] == 1 and digest(recipe) == info["mapRecipe"],
                "Mac map editor recipe")
    require(info == spec and members == {prefix + name for name in files}, path.name)
    for name in files:
        mode = 0o755 if ident == "FrostMapEditor" and name == "mod.dylib" else 0o644
        require(archive.getinfo(prefix + name).external_attr >> 16 == stat.S_IFREG | mode, name)


def main():
    directory = ROOT / "downloads"
    entries = [line.split("  ", 1) for line in (directory / "SHA256SUMS").read_text().splitlines()]
    sums = {name: checksum for checksum, name in entries}
    require(len(entries) == len(sums) and set(PACKAGES) == set(sums)
            == {path.name for path in directory.glob("*.zip")}, "download inventory")
    for name, (manifest, prefix) in PACKAGES.items():
        path = directory / name
        require(digest(path.read_bytes()) == sums[name], name)
        check_package(path, manifest, prefix)
    mac = "FrostFramework-0.6-macOS.zip"
    win = "FrostFramework-0.6-Windows.zip"
    require(sums[mac] == "068a962ba162dee115e1f4cffacfe66cf480c9a595586283bdc8af0bd2bb4978"
            and sums[win] == "a2fd870209061c6ed6a77755fa7ecdb44df624f11a88cd979a2b3772522c9647",
            "framework build 14 source pair")
    audit_pair(directory / mac, directory / win)
    for example in pack_example.EXAMPLES:
        pack_example.build(example, check_source=True)
    print(f"Verified {len(PACKAGES)} downloads, source files, manifests, the tent preset "
          f"and {len(pack_example.EXAMPLES)} example bundles.")


if __name__ == "__main__":
    main()
