"""Render the published surface or experiment with a different terrain seed."""

import argparse
import json
from pathlib import Path

import numpy as np
from climate import render
from PIL import Image
from terrain import CUT, DATA, read_surface, rebuild_core


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=DATA.parent / "build")
    parser.add_argument(
        "--seed", type=int, default=113, help="Weather and land cover seed"
    )
    parser.add_argument(
        "--core-seed",
        type=int,
        help="Recompute relief inside the campaign, keeping the outer shore fixed",
    )
    args = parser.parse_args()
    out = args.out
    if out.exists() and any(out.iterdir()):
        parser.error("Choose an empty output directory with --out")
    z, land, weight = read_surface()
    if args.core_seed is not None:
        mask, relief, coast, _influence = rebuild_core(args.core_seed)
        # Keep the published coast and feather the boundary of the experiment.
        from scipy import ndimage as ndi

        blend = np.minimum(1, ndi.distance_transform_edt(mask) / 45)
        blend *= land[CUT] & (coast > 0)
        z[CUT] += blend * (relief - z[CUT])
    (out / "layers").mkdir(parents=True)
    info = render(out, z, land, weight, args.seed, DATA)
    info["core_seed"] = args.core_seed
    with (
        Image.open(out / "snow.png") as base,
        Image.open(DATA / "labels.png") as labels,
    ):
        base.paste(labels, mask=labels.getchannel("A"))
        base.save(out / "atlas.png", compress_level=3)
    (out / "layers.json").write_text(json.dumps(info, indent=2) + "\n")
    print(
        f"Rendered {len(info['layers'])} layers. Partial sea ice: {info['sea_ice']:.2%}"
    )


if __name__ == "__main__":
    main()
