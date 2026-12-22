"""Package the source-only FrostMapEditor installer for GitHub."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
NAME = "FrostMapEditor-0.4.0-macOS-Installer"
SOURCE_TYPES = {".c", ".h", ".inc", ".m", ".py", ".json", ".md"}
RESEARCH_ONLY = {"build_icons.py", "native_trees.py"}
PRIVATE_CONTENT = re.compile(
    rb"/Volumes/[^/\s]+/[^\s]+|/Users/[^/\s]+/|BEGIN (?:OPENSSH|RSA|EC) PRIVATE KEY|github_pat_[A-Za-z0-9_]{20,}"
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New installer ZIP path")
    args = parser.parse_args()
    output = args.output.resolve()
    files = {
        file.relative_to(ROOT).as_posix(): file
        for directory in (HERE, ROOT / "FrostEditor/Readers")
        for file in directory.glob("*")
        if file.is_file() and file.suffix in SOURCE_TYPES and not file.name.startswith("test_")
        and file.name not in RESEARCH_ONLY | {Path(__file__).name}
    }
    files["Install FrostMapEditor.command"] = HERE / "Install.command"
    files["README.md"] = HERE / "README.md"
    if output.exists():
        parser.error("Choose a new installer ZIP path.")
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        candidate = Path(work) / output.name
        manifest = {}
        with zipfile.ZipFile(candidate, "x", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
            for name, source in sorted(files.items()):
                if source.resolve() != source:
                    raise ValueError(f"Indirect installer source: {source}")
                data = source.read_bytes()
                if PRIVATE_CONTENT.search(data):
                    raise ValueError(f"Unexpected private content in {source}")
                mode = 0o755 if source.suffix == ".command" else 0o644
                item = zipfile.ZipInfo(f"{NAME}/{name}", (2026, 12, 22, 0, 0, 0))
                item.create_system = 3
                item.external_attr = (0o100000 | mode) << 16
                archive.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
                manifest[name] = {"source": source.relative_to(ROOT).as_posix(),
                                  "sha256": hashlib.sha256(data).hexdigest(),
                                  "bytes": len(data), "mode": mode}
            record = {"version": "0.4.0", "files": manifest}
            index = zipfile.ZipInfo(f"{NAME}/Installer.json", (2026, 12, 22, 0, 0, 0))
            index.create_system = 3
            index.external_attr = 0o100644 << 16
            archive.writestr(index, json.dumps(record, indent=2) + "\n", compress_type=zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(candidate) as archive:
            if archive.testzip() is not None:
                raise ValueError("Installer ZIP CRC failed.")
        os.link(candidate, output)
    print(output)


if __name__ == "__main__":
    main()
