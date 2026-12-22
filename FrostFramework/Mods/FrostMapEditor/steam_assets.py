"""Use the FrostEditor readers in a separate process from AppEntry."""
from contextlib import closing, redirect_stdout
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys

HERE = Path(__file__).resolve().parent
READERS = HERE.parents[2] / "FrostEditor/Readers"


def run(framework, index, operation, request):
    app = framework.parent / "Frostpunk.app"
    return subprocess.check_output(
        [sys.executable, "-IB", __file__, str(app), str(index), operation],
        input=json.dumps(request).encode(), timeout=900,
    )


def house_parts(request):
    import campaigns
    import frost
    from entities import Codec
    from scene_profile import schema

    codec = Codec(schema())
    with closing(frost.db_open()) as db:
        db.row_factory = sqlite3.Row
        refs = {row["key"]: row for row in campaigns.spatial.graphics.inventory(db)}
        paths = {row["name"]: row for row in refs.values() if row["name"]}
        result = []
        for guid in request["houses"]:
            ref = refs[guid]
            frost.require(ref["sha"] == request["hashes"][ref["id"]], "EDITOR_HOUSE_PROFILE")
            result.append([[mesh["key"], [round(value, 6) for axis in transform for value in axis]]
                           for mesh, transform in campaigns.parts(ref, paths, codec)])
    return json.dumps(result).encode()


def main(app, index, operation):
    sys.path[:0] = [str(READERS), str(HERE)]
    os.environ.update(FROSTPUNK_APP=str(app), FROST_INDEX=str(index))
    if operation == "index":
        import frost
        with redirect_stdout(sys.stderr):
            frost.build_index(Path(index))
        return
    request = json.load(sys.stdin)
    if operation == "house":
        output = house_parts(request)
    elif operation == "icons":
        from native_icons import originals
        output = originals(request)
    else:
        raise ValueError(f"Unknown Steam reader operation: {operation}")
    sys.stdout.buffer.write(output)


if __name__ == "__main__":
    main(*sys.argv[1:])
