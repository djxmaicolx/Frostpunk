"""Verify the public downloads and their release manifests without running Frostpunk."""
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import plistlib
import stat
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PACKAGES = {
    "FrostFramework-0.6-b12-macOS.zip": ("FrostFramework/Tools/Package.json", "FrostFramework/"),
    "FrostFramework-0.6-b12-Windows.zip": ("FrostFramework/Package.json", ""),
    "FrostEditor-0.39.0-macOS.zip": ("FrostEditor-0.39.0.app/Contents/Info.plist", "FrostEditor-0.39.0.app/Contents/"),
    "FrostEditor-0.39.0-Windows.zip": ("FrostEditor/Package.json", "FrostEditor/"),
    "FrostMapEditor-0.4.0-macOS-Installer.zip": (
        "FrostMapEditor-0.4.0-macOS-Installer/Installer.json",
        "FrostMapEditor-0.4.0-macOS-Installer/",
    ),
    "FrostMapEditor-0.1.0-Windows.zip": ("FrostMapEditor/mod.json", "FrostMapEditor/"),
    "FrostTrainer-0.1.0-Windows.zip": ("FrostTrainer/mod.json", "FrostTrainer/"),
    "FrostTrainer-1.3.1-macOS.zip": ("FrostTrainer/mod.json", "FrostTrainer/"),
    "FrostMultiplayer-0.16.1-alpha-macOS.zip": ("FrostMultiplayer/mod.json", "FrostMultiplayer/"),
}

sys.path[:0] = [str(HERE / "Developer/AppEntry"), str(ROOT / "sdk")]
import gameplay_resources as gameplay
import export as sdk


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


def check_package(path, manifest, prefix):
    with zipfile.ZipFile(path) as archive:
        members = inventory(archive)
        if manifest.endswith("Info.plist"):
            info = plistlib.loads(archive.read(manifest))
            require(info["CFBundleShortVersionString"] == "0.39.0" and info["CFBundleVersion"] == "60"
                    and info["CFBundleExecutable"] == "FrostEditor", path.name)
            require(all(name.startswith(prefix) for name in members), "Mac editor bundle")
            for name in ("MacOS/FrostEditor", "MacOS/Thumbnails", "Resources/BehaviorLab"):
                key = prefix + name
                require(archive.read(key).startswith(bytes.fromhex("cffaedfe"))
                        and archive.getinfo(key).external_attr >> 16 & 0o111, key)
            require(prefix + "_CodeSignature/CodeResources" in members, "Mac editor signature inventory")
            return

        info = json.loads(archive.read(manifest))
        if manifest.endswith("Installer.json"):
            require(info["version"] == "0.4.0", "Mac map editor installer version")
            files = info["files"]
            require(members == {prefix + name for name in files} | {manifest}, path.name)
            launcher = files["Install FrostMapEditor.command"]
            require(launcher["mode"] == 0o755, "Mac map editor launcher mode")
            for name, record in files.items():
                key = prefix + name
                data = archive.read(key)
                require(len(data) == record["bytes"] and digest(data) == record["sha256"]
                        and data == (ROOT / record["source"]).read_bytes()
                        and archive.getinfo(key).external_attr >> 16 & 0o777 == record["mode"], key)
            require(all(PurePosixPath(key).suffix not in {".dat", ".idx", ".dylib", ".zip"}
                        for key in members), "source-only Mac map editor installer")
            return

        if "files" in info:
            expected = {prefix + name for name in info["files"]}
            require(members == expected | {manifest}, path.name)
            for name, record in info["files"].items():
                key = prefix + name
                data = archive.read(key)
                if isinstance(record, str):
                    require(digest(data) == record, key)
                else:
                    require(digest(data) == record["sha256"] and len(data) == record["bytes"]
                            and archive.getinfo(key).external_attr >> 16 & 0o777 == record["mode"], key)
            if path.name.startswith("FrostFramework-"):
                require((info["release"], info["build"]) == ("0.6", 12), path.name)
                require(not any("/Repository/" in key for key in members), "local startup files")
            if path.name.endswith("b12-macOS.zip"):
                for name in ("loader.lua", "Core/Content.lua", "Developer/AppEntry/gameplay_resources.py",
                             "Developer/AppEntry/frostmaps.py", "Tools/update.py"):
                    require(archive.read(prefix + name) == (HERE / name).read_bytes(), name)
                check_preset(archive, prefix)
            return

        ident = prefix.rstrip("/")
        binary = "mod.dll" if path.name.endswith("-Windows.zip") else "mod.dylib"
        require(info["id"] == ident and path.name.startswith(f"{ident}-{info['version']}-")
                and digest(archive.read(prefix + binary)) == info["sha256"], path.name)
        if binary == "mod.dll":
            helper = archive.read(prefix + "Tool.pyz")
            require(digest(helper) == info["tool_sha256"], f"{ident} helper")
            with zipfile.ZipFile(io.BytesIO(helper)) as tool:
                files = inventory(tool)
                platform = HERE / "Windows/Utilities"
                sources = {p.name: p for p in (platform / ("Map" if ident == "FrostMapEditor" else "Trainer")).iterdir()}
                sources.update({name: platform / name for name in ("__main__.py", "utility.py")})
                sources.update({name: HERE / "Mods/FrostMapEditor" / name
                                for name in ("project.py", "project_terrain.py", "structures.py")})
                for name in files:
                    require(tool.read(name) == sources[name].read_bytes(), f"{ident}/{name}")
        else:
            source = json.loads((HERE / "Mods" / ident / "mod.json").read_bytes())
            require(all(info[name] == source[name] for name in ("id", "version", "api", "game_uuid")), ident)
            if ident == "FrostTrainer":
                require(info["cityHUD"] == source["cityHUD"], "trainer HUD")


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
    print(f"Verified {len(PACKAGES)} downloads, package manifests, source checks, and the tent preset.")


if __name__ == "__main__":
    main()
