"""Build and install FrostMapEditor 0.4.0 from a local Steam macOS game."""
import argparse
from contextlib import ExitStack
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import zipfile
import zlib

HERE = Path(__file__).resolve().parent
MOD = "FrostMapEditor"
FRAMEWORK_SHA = "d9108cf1bb881042a2e36643e2f2e603353b44099ba045cb95b75b70ea5fde77"
PATCH_SHA = "d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab"
DEFAULT_GAME = Path.home() / "Library/Application Support/Steam/steamapps/common/Frostpunk"


def fingerprint(data):
    return hashlib.sha256(data).hexdigest()


def check_framework(game):
    fw = game / "FrostFramework"
    manifest = fw / "Tools/Package.json"
    if not manifest.is_file() or manifest.is_symlink():
        raise ValueError("Install the public FrostFramework 0.6 macOS package first.")
    raw = manifest.read_bytes()
    if fingerprint(raw) != FRAMEWORK_SHA:
        raise ValueError("Install the public FrostFramework 0.6 macOS package first.")
    # Verify the pinned framework files before importing its Python modules.
    files = json.loads(raw)["files"]
    commands = {"Bridge/frostcmd", "Bridge/frostctl", "Bridge/frostshell"}
    for name, record in files.items():
        path = fw / name
        info = path.stat()
        if path.resolve() != path or not stat.S_ISREG(info.st_mode) or info.st_size != record["bytes"]:
            raise ValueError(f"Unexpected FrostFramework file: {name}")
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        mode = 0o755 if name in commands else record["mode"]
        if digest != record["sha256"] or stat.S_IMODE(info.st_mode) != mode:
            raise ValueError(f"FrostFramework file changed: {name}")
    sys.path[:0] = [str(fw / "Developer/AppEntry"), str(fw / "Tools")]
    import integration as api
    api.verify_native(fw / "Developer/AppEntry")
    return fw


def load_patch(fw):
    import frostupdates

    manifests = frostupdates.manifests(fw)
    if len(manifests) != 1 or manifests[0][0]["id"] != "frost162" or manifests[0][1] != PATCH_SHA:
        raise ValueError("Install Frost162 1.0.0 as the only update in FrostFramework/updates.")
    print("Verifying Frost162 update files…", flush=True)
    return frostupdates.load(fw)


def scene_files(fw, layer, payload):
    import frostupdates
    import gameplay_resources as gp
    import integration as api

    # Frost162 composes in place. Keep its resources out of the editor archive.
    draft = {family: members.copy() for family, members in payload.items()}
    merged, info = frostupdates.compose(layer, (draft, {}))
    api.require(not info["updatePriority"], "Frost162 conflicts with the generated editor resources.")
    scenes = merged["scenes"]
    files, backups = gp.slots(fw, {"scenes": scenes})
    api.require(not backups, "The scene supplement slot is already occupied.")
    data, index = (files["scenes_001." + ext] for ext in ("dat", "idx"))
    rows = list(gp.ENTRY.iter_unpack(index[11:]))
    api.require(index[:3] == gp.HEADER and int.from_bytes(index[3:11], "little") == len(rows) == len(scenes),
                "Invalid generated scene index.")
    seen = set()
    for key, size, expanded, offset, flag in rows:
        api.require(key not in seen and flag == 1 and len(scenes[key]) == expanded
                    and zlib.decompress(data[offset:offset + size], 31) == scenes[key],
                    "Generated scene does not match the scene index.")
        seen.add(key)
    return files


def build(fw, work):
    import integration as api
    import mods
    import native
    import preview

    layer = load_patch(fw)
    print("Generating scenes, textures, and thumbnails from Steam…", flush=True)
    payload, report = preview.compile_editor(fw, None, work)
    files = scene_files(fw, layer, payload)
    folder = work / MOD
    local = folder / "Local"
    local.mkdir(mode=0o700, parents=True)
    (work / "Story").rename(local / "Story")
    session = local / "Session.zip"
    with zipfile.ZipFile(session, "x", compression=zipfile.ZIP_DEFLATED, compresslevel=3) as archive:
        for family, members in sorted(payload.items()):
            for key, raw in sorted(members.items()):
                archive.writestr(f"{family}/{key:08x}", raw)
        archive.writestr("Models.json", json.dumps(report["models"]))
    with zipfile.ZipFile(session) as archive:
        members = archive.infolist()
        api.require(session.stat().st_size <= 160 * 1024**2 and len(members) <= 256
                    and sum(member.file_size for member in members) <= 512 * 1024**2
                    and all(member.file_size <= 96 * 1024**2 for member in members),
                    "The generated cache exceeds the FrostFramework limits.")
        api.require(archive.testzip() is None, "Generated resource archive is corrupt.")
    print("Compiling and signing the macOS module…", flush=True)
    report["bank"]["path"] = f"Mods/{MOD}/Local/Story/textures-s3.dat"
    out = native.compile_module(work, report, files, "My maps")
    spec, _, _ = mods.package(out, native.UUID)
    (out / "mod.dylib").rename(folder / "mod.dylib")
    spec.update(name="FrostMapEditor", description="In-game map editor for FrostFramework 0.6 and Frost162 1.0.0",
                mapEditor=api.file_record(session)["sha256"],
                localFiles={name: api.file_record(local / name)["sha256"]
                            for name in ("Story/textures-s3.dat", "Story/textures-s3.idx")},
                sceneFiles={name: api.sha(raw) for name, raw in files.items()})
    (folder / "mod.json").write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n")
    validate(folder)
    return folder


def validate(folder):
    import integration as api
    import mods
    import native

    spec, _, _ = mods.package(folder, native.UUID)
    api.require(spec["id"] == MOD and spec["version"] == native.VERSION, "Unexpected FrostMapEditor version.")
    local = api.safe_path(folder, "Local")
    for name, expected in {"Session.zip": spec["mapEditor"], **spec["localFiles"]}.items():
        api.require(api.file_record(api.safe_path(local, name))["sha256"] == expected,
                    f"Generated local resource changed: {name}")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", folder / "mod.dylib"],
                   check=True, timeout=15)


def verify_admission(fw, output):
    import editor_resources
    import gameplay_resources as gp
    import integration as api
    import mods
    import native

    output.mkdir(mode=0o700)
    menus, packages = [], []
    plan = mods.prepare(fw, output, native.Writer, native.UUID, menus, packages)
    reasons = [item["reason"] for item in plan["skipped"] if item["id"] == MOD]
    api.require(any(item["id"] == MOD for item in plan["load"]) and
                sum(item.get("prefix") == "FFME" for item in menus) == 1,
                "FrostFramework did not admit FrostMapEditor. " + " ".join(reasons))
    layer = load_patch(fw)
    (compiled, _), _ = editor_resources.compose(fw, plan, layer, gp.compile_content(fw, packages), PATCH_SHA)
    files, _ = gp.slots(fw, {"scenes": compiled["scenes"]})
    spec, _ = mods.manifest(fw / "Mods" / MOD)
    api.require({name: api.sha(raw) for name, raw in files.items()} == spec["sceneFiles"],
                "AUTO produced different scenes from the installer.")


def publish(fw, work, folder, replace):
    import integration as api
    import mods

    target = api.safe_path(fw, "Mods/" + MOD)
    api.require(all(name.casefold() != MOD.casefold() for name in mods.enabled(target.parent)),
                "Remove the FrostMapEditor pin in Mods/Enabled.json before installing.")
    backup = None
    if target.exists():
        api.require(replace, "FrostMapEditor is installed. Pass --replace to keep a disabled backup.")
        backup = target.with_name(work.name.lstrip(".") + ".disabled")
        api.require(not os.path.lexists(backup), "Backup path is occupied.")
        target.rename(backup)
    moved = False
    try:
        folder.rename(target)
        moved = True
        verify_admission(fw, work / "Check")
    except BaseException:
        if moved:
            target.rename(folder)
        if backup is not None:
            backup.rename(target)
        raise
    print(f"Installed and verified {target}")
    if backup is not None:
        print(f"Previous installation: {backup}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, default=DEFAULT_GAME,
                        help="Path to Frostpunk.app or its Steam game directory")
    parser.add_argument("--output", type=Path,
                        help="Generate the mod in this existing directory without installing it")
    parser.add_argument("--replace", action="store_true", help="Back up an existing installation")
    args = parser.parse_args()
    if args.output and args.replace:
        parser.error("--replace is only for installation")
    if sys.platform != "darwin" or sys.version_info < (3, 12) or os.geteuid() == 0:
        parser.error("Use macOS and Python 3.12 or later without sudo.")
    game = args.game.expanduser().resolve()
    if game.name == "Frostpunk.app":
        game = game.parent
    if not (game / "Frostpunk.app/Contents/Resources").is_dir():
        parser.error("Run again with --game and the Steam Frostpunk.app path.")

    fw = check_framework(game)
    import gameplay_resources as gp
    import integration as api
    import manage
    import update

    if args.output:
        parent = args.output.resolve()
        dest = parent / MOD
        api.require(parent.is_dir() and not os.path.lexists(dest), "Choose an output without a FrostMapEditor folder.")
        with tempfile.TemporaryDirectory(dir=parent, prefix=".FrostMapEditor-") as work:
            folder = build(fw, Path(work))
            api.require(not os.path.lexists(dest), "Output path is already occupied.")
            folder.rename(dest)
        print(f"Generated and verified {dest}")
        return

    ctx = api.load_installed(fw / "Developer/AppEntry")
    pk = api.safe_path(fw, "Mods/" + MOD)
    api.require(not pk.exists() or args.replace, "Pass --replace to keep a disabled backup of the existing mod.")
    mode = api.read_json(ctx.runtime / "StartMode.json")
    api.require(mode.get("mode") == "AUTO", "Select AUTO mode in FrostFramework.")
    update.closed()
    with ExitStack() as locks:
        for name in ("Runtime/Developer/AutoDevConsole/session.lock", api.RUNTIME + "/install.lock",
                     api.RUNTIME + "/launch.lock", "Bridge/.frostcmd.lock"):
            locks.enter_context(manage.lock(api.safe_path(fw, name)))
        update.closed()
        api.require(not os.path.lexists(fw / gp.SESSION) and not os.path.lexists(ctx.runtime / "Pending.txt"),
                    "Finish or recover the existing Frostpunk session first.")
        with tempfile.TemporaryDirectory(dir=pk.parent, prefix=".FrostMapEditor-") as work:
            folder = build(fw, Path(work))
            update.closed()
            publish(fw, Path(work), folder, args.replace)
    print("Start Frostpunk through Steam and select Map Editor (Editor de mapas).")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as error:
        raise SystemExit(f"FrostMapEditor: {error}")
