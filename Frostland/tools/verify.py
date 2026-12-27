"""Check the model and compare decoded pixels with the reference edition."""

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from terrain import CUT, DATA, P2, H, W, blend_tile, read_surface, rebuild_core


def check(ok, label):
    if not ok:
        raise ValueError(label)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, nargs="?", default=DATA.parent / "build")
    parser.add_argument(
        "--variant", action="store_true", help="Allow differences in pixel hashes"
    )
    args = parser.parse_args()
    root = args.folder
    info = json.loads((root / "layers.json").read_text())
    reference = json.loads((DATA / "checks.json").read_text())
    paths = [key for key in reference if key.startswith("layers/")]
    check(len(paths) == 57 and info["layers"] == paths, "Layer inventory")
    for path, digest in reference.items():
        with Image.open(root / path) as im:
            check(im.size == (W, H), path)
            if args.variant:
                im.load()
            else:
                check(
                    hashlib.sha256(im.tobytes()).hexdigest() == digest,
                    f"Pixel mismatch in {path}",
                )

    def layer(i):
        with Image.open(root / paths[i - 1]) as im:
            return np.array(im)

    demo = np.zeros((80, 80), "f")
    blend_tile(demo, np.ones((16, 16), "f"), (40, 40), 32, 15, 50)
    check(demo[40, 40] == 82 and demo[5, 5] == 0, "Tile resampling and falloff")
    z, land, weight = read_surface()
    mask, core, _, _ = rebuild_core(113)
    check(mask.sum() == 17586 * 100, "Campaign area")
    check(not weight[CUT][mask].any(), "Outer relief in core")
    inside = ndi.binary_erosion(mask, iterations=8)
    check(np.max(np.abs(core[inside] - z[CUT][inside])) < 0.001, "Central relief")
    for name in ("New London", "Winterhome", "Old Dreadnought"):
        x, y = P2[name]
        check(land[y, x], name)
    check(np.array_equal(land, layer(2) > 0), "Land")
    ocean = layer(3)
    check(np.array_equal(ocean, (~land) * 255), "Sea")
    check(np.array_equal(ocean, layer(47)), "Full pack")
    check(
        np.max(np.abs(layer(42).astype(int) + layer(43) - ocean)) <= 1,
        "Ice and open water",
    )
    check(
        abs(layer(42)[~land].mean() / 255 - info["sea_ice"]) < 1 / 255, "Ice fraction"
    )
    coverage = sum((layer(i) > 0).astype("i2") for i in range(25, 37))
    check(np.array_equal(coverage, land), "Land classes must partition the land")
    check(np.array_equal(layer(55)[CUT] > 0, mask), "Footprint")
    print(
        "Verified 5 maps and 57 layers.",
        "Variant checks only." if args.variant else "All reference pixels match.",
    )


if __name__ == "__main__":
    main()
