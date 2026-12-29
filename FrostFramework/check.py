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
    "Frostland-Atlas.zip": ("Frostland/manifest.json", "Frostland/"),
    "FrostFramework-0.6-macOS.zip": ("FrostFramework/Tools/Package.json", "FrostFramework/"),
    "FrostFramework-0.6-Windows.zip": ("FrostFramework/Package.json", ""),
    "FrostEditor-0.40.0-macOS.zip": ("FrostEditor-0.40.0.app/Contents/Info.plist", "FrostEditor-0.40.0.app/Contents/"),
    "FrostEditor-0.39.0-Windows.zip": ("FrostEditor/Package.json", "FrostEditor/"),
    "FrostMapEditor-0.4.0-macOS-Installer.zip": (
        "FrostMapEditor-0.4.0-macOS-Installer/Installer.json",
        "FrostMapEditor-0.4.0-macOS-Installer/",
    ),
    "FrostMapEditor-0.1.0-Windows.zip": ("FrostMapEditor/mod.json", "FrostMapEditor/"),
    "FrostTrainer-1.4.0.zip": ("FrostTrainer/mod.json", "FrostTrainer/"),
    "FrostMultiplayer-0.16.1-alpha-macOS.zip": ("FrostMultiplayer/mod.json", "FrostMultiplayer/"),
}

sys.path[:0] = [str(HERE / "Developer/AppEntry"), str(ROOT / "sdk")]
import gameplay_resources as gameplay
import export as sdk
import pack_example
from source_audit import audit_source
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
    # The existing map installer and editor still target the previous 0.6 release.
    installer = HERE / "Mods/FrostMapEditor/install.py"
    previous = "d9108cf1bb881042a2e36643e2f2e603353b44099ba045cb95b75b70ea5fde77"
    require(f'FRAMEWORK_SHA = "{previous}"' in installer.read_text(), "map installer compatibility")
    require(digest(archive.read(manifest)) == "d7b78843f5351feb20cc29c9f7460b0457af2e50a01765a58cb3d27fc2df4dd6",
            "current Mac package")
    check_preset(archive, prefix)


def check_mac_editor(archive, prefix):
    resources = prefix + "Resources/"
    for line in (ROOT / "FrostEditor/Build/AuditedSources.sha256").read_text().splitlines():
        checksum, name = line.split("  ", 1)
        require(digest(archive.read(prefix + name)) == checksum, name)
    # Verify the embedded SDK against the editor release it shipped with.
    # Its audited file list above includes the exporter and AppEntry readers.
    require(digest(Path(archive.filename).read_bytes()) ==
            "aa8cae4ab488b1072d46d950d7ce269ed71ec1edcc8b39a470d54ee83f61e0d0",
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
            require(info["CFBundleShortVersionString"] == "0.40.0" and info["CFBundleVersion"] == "72"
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
                            and info["core_source"] == "8f2a6f3a84aa49ffa95e5cd25878be3d0032c06a6e48bdd1f6ca5d82813cbfd3",
                            "Windows build inputs")
                    for item in ("ModAPI.h", "Runtime/city_windows.py", "Runtime/runtime.py",
                                 "Runtime/platform_windows.py", "Runtime/panel_host.py", "Runtime/panel_server.py"):
                        folder = HERE / "Windows"
                        if item.endswith("panel_server.py"):
                            folder /= "Utilities"
                        require(archive.read("FrostFramework/" + item) == (folder / Path(item).name).read_bytes(), item)
                    require(runtime_bundle("plugin") in archive.read("FrostFramework/Runtime/Behaviors.dll"),
                            "Windows behavior VM")
            elif path.name.startswith("FrostEditor-"):
                require(runtime_bundle("windows") in archive.read("FrostEditor/Runtime/BehaviorLab.exe"),
                        "Windows editor behavior VM")
            return

        ident = prefix.rstrip("/")
        if ident == "FrostTrainer":
            require(members == {prefix + item for item in ("mod.json", "mod.dll", "mod.dylib")}, ident)
            source = json.loads((HERE / "Mods" / ident / "mod.json").read_bytes())
            require(path.name == f"{ident}-{source['version']}.zip" and source["id"] == ident, ident)
            mac = archive.read(prefix + "mod.dylib")
            win = archive.read(prefix + "mod.dll")
            pe = int.from_bytes(win[60:64], "little")
            require(mac[:8] == bytes.fromhex("cffaedfe07000001") and win.startswith(b"MZ")
                    and win[pe:pe + 6] == bytes.fromhex("504500006486")
                    and b"FrostCreateModV1" in win, "Trainer x86_64 libraries")
            windows = dict(game_uuid="031dbfe529256b7bf532aa11bfaf8ef75ef0618aa0492a970e532566342ba19d",
                           sha256=digest(win))
            require(info == dict(source, sha256=digest(mac), windows=windows), "Trainer metadata and hashes")
            return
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
    for example in pack_example.EXAMPLES:
        pack_example.build(example, check_source=True)
    print(f"Verified {len(PACKAGES)} downloads, source files, manifests, the tent preset "
          f"and {len(pack_example.EXAMPLES)} example bundles.")


if __name__ == "__main__":
    main()
