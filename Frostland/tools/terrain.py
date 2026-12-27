"""Public terrain model. All coordinates refer to the unframed atlas."""

import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

W, H = 4608, 3200
DATA = Path(__file__).resolve().parents[1] / "data"
MODEL = json.loads((DATA / "model.json").read_text())
P2 = {key: np.array(p) for key, p in MODEL["landmarks"].items()}
ORIGIN = np.array([1475, 445])
CUT = np.s_[445:2685, 1475:3715]


def land_sites():
    return [p for name, p in P2.items() if name != "Frozen Whales"]


def read_surface():
    """Restore the float32 atlas. Keep precision for nearly flat drainage divides."""
    with Image.open(DATA / "elevation.png") as im:
        q = (np.array(im, dtype="f") - 16384) / 48
    with np.load(DATA / "precision.npz", allow_pickle=False) as patch:
        delta = patch["low"].astype("i8")
        delta.ravel()[patch["pixels"]] = patch["large"]
    z = (q.view("i4") + delta).astype("i4").view("f4")
    with Image.open(DATA / "land.png") as im:
        land = np.array(im) > 0
    with Image.open(DATA / "weight.png") as im:
        weight = np.array(im, dtype="f") / 255
    if (
        not np.all(np.isfinite(z))
        or z.shape != (H, W)
        or not np.array_equal(land, z > 0)
    ):
        raise ValueError("Invalid surface or coastline")
    return z, land, weight


def zones():
    with Image.open(DATA / "districts.png") as im:
        idx = np.array(im)
    return np.repeat(np.repeat(idx, 10, axis=0), 10, axis=1)


def smooth(x):
    v = np.clip(x, 0, 1)
    return v * v * (3 - 2 * v)


def resize(a, size=(W, H)):
    return np.asarray(
        Image.fromarray(a.astype("f")).resize(size, Image.Resampling.BICUBIC)
    )


def field(rng, scale, n=6, fall=0.57):
    f = np.zeros((H, W), "f")
    for j in range(n):
        step = scale / 2**j
        z = rng.standard_normal(
            (max(2, round(H / step)), max(2, round(W / step))), dtype="f"
        )
        f += resize(z) * fall**j
    return f


def rebuild_core(seed):
    """Model the central surface independently of the stored atlas."""
    reg = zones()
    mask = reg > 0
    ext = ndi.distance_transform_edt(~mask).astype("f")
    alpha = smooth(1 - ext / 94)
    rng = np.random.default_rng(seed + 2203)
    h, w = reg.shape
    yy, xx = np.mgrid[:h, :w].astype("f")

    def noise(step):
        raw = rng.standard_normal(
            (max(2, round(h / step)), max(2, round(w / step))), dtype="f"
        )
        return np.asarray(Image.fromarray(raw).resize((w, h), Image.Resampling.BICUBIC))

    # Perturb sampling locations with several independent scales of noise.
    rough = noise(54) + 0.55 * noise(21) + 0.32 * noise(9) + 0.15 * noise(4)
    shift = np.array(
        [yy + rough * 8 + noise(72) * 9, xx + noise(48) * 12 + noise(18) * 5]
    )

    def warp(a):
        return ndi.map_coordinates(a, shift, order=1, mode="nearest")

    def broad(a, sigma):
        red = Image.fromarray(a.astype("f")).resize(
            (w // 8, h // 8), Image.Resampling.BILINEAR
        )
        return np.asarray(
            Image.fromarray(ndi.gaussian_filter(np.asarray(red), sigma / 8)).resize(
                (w, h), Image.Resampling.BICUBIC
            )
        )

    # Regional marker values give broad trends in relative height.
    keys = list(MODEL["districts"])
    relative = np.array([125] + [MODEL["districts"][k] for k in keys], dtype="f")
    regional = warp(broad(relative[reg], 37))
    relief = regional.copy()
    # Gaussian weights constrain the relief around each known site.
    acc = np.zeros_like(relief)
    wt = acc.copy()
    for x, y, elevation in MODEL["points"]:
        px, py = np.array([x, y]) - ORIGIN
        s = np.s_[py - 85 : py + 86, px - 85 : px + 86]
        influence = np.exp(-((xx[s] - px) ** 2 + (yy[s] - py) ** 2) / (2 * 29**2))
        acc[s] += elevation * influence
        wt[s] += influence
    relief += (acc / np.maximum(wt, 0.001) - relief) * np.minimum(0.77, wt * 0.8)
    # Narrow ridges have greater amplitude in higher regions.
    hills = (
        warp(noise(134))
        + 0.45 * noise(52)
        + 0.17 * noise(23)
        + 0.069 * noise(9)
        + 0.027 * noise(4)
    )
    ridges = np.exp(-np.abs(hills) * 2.8)
    fine = np.exp(-np.abs(noise(28) + 0.47 * noise(12) + 0.24 * noise(5)) * 3.8)
    heights = (
        relief * (0.73 + 0.66 * ridges + 0.07 * fine + 0.065 * rough)
        + 3 * rough
        + 0.8 * noise(2)
    )
    for n, radius in [("New London", 55), ("Winterhome", 40)]:
        px, py = P2[n] - ORIGIN
        dist = np.hypot(xx - px, yy - py) + rough * 3.5
        bowl = smooth((dist - radius * 0.48) / (radius * 0.5))
        heights = (
            heights * bowl
            + (20 + 2 * rough) * (1 - bowl)
            + np.exp(-(((dist - radius) / 13) ** 2)) * 68
        )
    # Maritime regions guide the coast. Their borders are gameplay boundaries.
    maritime = ["TornFloes", "FrozenSea", "LakesEdge", "FrozenBay"]
    wet = np.isin(reg, [keys.index(k) + 1 for k in maritime])
    water = warp(broad(wet, 22))
    local = (0.43 - water) * 174 + rough * 8
    # Cut a channel between the western coast and the north.
    for (x, y), (u, v), radius in [
        ((1710, 1060), (1810, 1315), 81),
        ((1810, 1315), (1960, 1430), 60),
        ((1960, 1430), (2190, 1450), 41),
        ((2190, 1450), (2455, 1518), 32),
        ((2140, 1120), (2140, 1450), 40),
        ((1730, 1010), (1630, 840), 82),
    ]:
        x, y = np.array([x, y]) - ORIGIN
        u, v = np.array([u, v]) - ORIGIN
        t = np.clip(
            ((xx - x) * (u - x) + (yy - y) * (v - y)) / ((u - x) ** 2 + (v - y) ** 2),
            0,
            1,
        )
        ds = np.hypot(xx - x - t * (u - x), yy - y - t * (v - y)) - radius + rough * 8
        local = np.minimum(local, ds)
    for name, p in P2.items():
        if name == "Frozen Whales":
            px, py = p - ORIGIN
            local = np.minimum(local, np.hypot(xx - px, yy - py) - 45 + rough * 5)
            continue
        px, py = p - ORIGIN
        radius = 48 if name in ("New London", "Winterhome", "Old Dreadnought") else 19
        local = np.maximum(local, radius - np.hypot(xx - px, yy - py) + rough * 3)
    # The outer 94 pixels are a transition. Only return the region independent of the exterior.
    coast = ndi.gaussian_filter(local, 1.35)
    z = (np.maximum(heights, 3) * (0.17 + 0.83 * smooth(coast / 136)) + 6) * smooth(
        coast / 5
    )
    z += np.minimum(coast, 0) * 0.25
    return mask, z, coast, alpha


def blend_tile(surface, tile, center, width, angle, gain, offset=32, variation=0):
    """Blend an independent height grid into a surface in place, before coastal shaping.

    center is (x,y) in pixels, width is the footprint in pixels and angle is
    clockwise in degrees. variation can be a noise array with the surface shape.
    Returns the affected slice and the local mixing weights.
    """
    if width <= 0 or tile.ndim != 2 or surface.dtype.kind != "f":
        raise ValueError("Use a positive width, a 2D tile and a floating-point surface")
    cx, cy = center
    h, w = surface.shape
    cut = np.s_[
        max(0, int(cy - width)) : max(0, min(h, int(cy + width))),
        max(0, int(cx - width)) : max(0, min(w, int(cx + width))),
    ]
    y, x = np.mgrid[cut].astype("f")
    radians = np.deg2rad(angle)
    c, s = np.cos(radians), np.sin(radians)
    inv = np.linalg.inv(width * np.array([[c, -s], [s, c]])).astype("f")
    u = inv[0, 0] * (x - cx) + inv[0, 1] * (y - cy) + 0.5
    v = inv[1, 0] * (x - cx) + inv[1, 1] * (y - cy) + 0.5
    height = ndi.map_coordinates(
        tile.astype("f"),
        [v * tile.shape[0], u * tile.shape[1]],
        order=1,
        mode="nearest",
    )
    radius = ((u - 0.5) ** 4 + (v - 0.5) ** 4) ** 0.25
    jitter = variation[cut] if np.ndim(variation) else variation
    weight = smooth((0.491 - radius + 0.01 * jitter) / 0.145)
    surface[cut] = surface[cut] * (1 - weight) + weight * (
        np.maximum(0, height) * gain + offset
    )
    return cut, weight
