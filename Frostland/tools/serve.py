"""Optional read-only local viewer. The atlas also works from disk."""

import json
from pathlib import Path

from flask import Flask, abort, send_file

ROOT = Path(__file__).resolve().parents[1]
app = Flask(__name__, static_folder=None)
files = {"index.html", "data/network.png", "data/labels.png", "data/boundaries.png"}
for name in json.loads((ROOT / "data/checks.json").read_text()):
    files.add("build/" + name)
    if "/" not in name:
        files.add("maps/" + name)
        files.add("maps/" + name.replace(".png", ".jpg"))


@app.get("/")
@app.get("/<path:name>")
def view(name="index.html"):
    if name not in files:
        abort(404)
    path = (ROOT / name).resolve()
    if not path.is_relative_to(ROOT) or not path.is_file():
        abort(404)
    return send_file(path)


if __name__ == "__main__":
    app.run(host="localhost", port=5050, debug=False)
