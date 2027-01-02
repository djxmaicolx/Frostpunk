"""Repack the 0.4.0 macOS release from its signed library and public recipe."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import stat
import subprocess
import zipfile


HERE = Path(__file__).resolve().parent
RELEASE = "9fe549e452c3341f3798583d57756590b7d490d6f53bb89e098532546b8979cc"
MANIFEST = "79645005c37d5448144afda2fd7c82baaca0acd844b8df48534187db8644437a"


def read(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_nlink != 1:
        raise ValueError(f"Expected a regular file for {path.name}")
    return path.read_bytes()


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def build(library, target):
    manifest = read(HERE / "mod.json")
    if digest(manifest) != MANIFEST:
        raise ValueError("Unexpected release manifest")
    spec = json.loads(manifest)
    binary = read(library)
    recipe = read(HERE / "Recipe.json")
    if digest(binary) != spec["sha256"] or digest(recipe) != spec["mapRecipe"]:
        raise ValueError("The library and recipe must match the release manifest")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", library.resolve()], check=True)
    subprocess.run(["/usr/bin/lipo", "-verify_arch", "x86_64", library.resolve()], check=True)
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as archive:
        for name, body in (("mod.json", manifest), ("mod.dylib", binary), ("Recipe.json", recipe)):
            info = zipfile.ZipInfo("FrostMapEditor/" + name, (2026, 12, 22, 3, 22, 52))
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | (0o755 if name == "mod.dylib" else 0o644)) << 16
            archive.writestr(info, body, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    data = stream.getvalue()
    if digest(data) != RELEASE:
        raise ValueError("The rebuilt archive differs from the release")
    with target.open("xb") as file:
        file.write(data)
    print(RELEASE, target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path, help="Signed mod.dylib from the macOS download")
    parser.add_argument("target", type=Path, help="New ZIP path")
    args = parser.parse_args()
    build(args.library, args.target)
