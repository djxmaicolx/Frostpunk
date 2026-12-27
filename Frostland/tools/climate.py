"""Regional land cover, surface shading and two stages of sea ice."""

import heapq

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
from terrain import MODEL, field, land_sites, smooth

PALETTE = {
    "Ocean": "#123349",
    "Conifer forest": "#245644",
    "Open woodland": "#63824b",
    "Subarctic grassland": "#adb367",
    "Shrub tundra": "#b18a54",
    "Alpine tundra": "#868468",
    "Peatland and marsh": "#548779",
    "Rock and scree": "#625c57",
    "Permanent snow": "#e9f4fd",
    "Mountain glaciers": "#91c9dc",
    "Lakes": "#3883a6",
    "Rivers": "#76c5cf",
    "Beaches and gravel": "#e3c991",
}
LAYERS = [
    "Elevation",
    "Land",
    "Ocean",
    "OuterWeight",
    "EstimatedRelief",
    "Hillshade",
    "Slope",
    "Aspect",
    "Ridges",
    "Valleys",
    "AmbientOcclusion",
    "Normals",
    "Shore",
    "Shelf",
    "Depth",
    "InlandDistance",
    "Cliffs",
    "Drainage",
    "Streams",
    "Freshwater",
    "Heat",
    "Moisture",
    "Canopy",
    "SnowPersistence",
    "Forest",
    "OpenWoodland",
    "Grassland",
    "Tundra",
    "AlpineTundra",
    "Wetlands",
    "Rock",
    "PermanentSnow",
    "Glaciers",
    "Lakes",
    "Rivers",
    "Beaches",
    "AlbedoBefore",
    "RoughnessBefore",
    "Snow",
    "ExposedRock",
    "SnowDrift",
    "SeaIce",
    "OpenWater",
    "IceFront",
    "IceCracks",
    "FrozenFreshwater",
    "PackIce",
    "Fractures",
    "Thickness",
    "CompactedSnow",
    "AlbedoSnow",
    "RoughnessSnow",
    "AlbedoFrozen",
    "RoughnessFrozen",
    "CampaignFootprint",
    "Transition",
    "Trails",
]


def color(code):
    return tuple(bytes.fromhex(code[1:]))


def unit(x):
    return np.clip(x, 0, 1)


def byte(x):
    return np.rint(unit(x) * 255).astype("uint8")


def scale(a, shape):
    return np.asarray(
        Image.fromarray(a.astype("f")).resize(shape[::-1], Image.Resampling.BICUBIC)
    )


def warp(a, x, y):
    b = np.empty_like(x)
    for j in range(0, len(b), 256):
        r = slice(j, j + 256)
        u = (np.arange(b.shape[1], dtype="f")[None, :] + x[r] + 0.5) * (
            a.shape[1] / b.shape[1]
        ) - 0.5
        v = (np.arange(j, min(j + 256, len(b)), dtype="f")[:, None] + y[r] + 0.5) * (
            a.shape[0] / len(b)
        ) - 0.5
        b[r] = ndi.map_coordinates(a, [v, u], order=1, mode="nearest")
    return b


def drainage(z, land, rng, field):
    # Priority flood on a quarter-resolution grid. The parent array points downhill.
    h, w = z.shape
    a = scale(ndi.gaussian_filter(z, 1), (h // 4, w // 4)).copy()
    soil = land_sites()
    for x, y in soil:
        j, i = y // 4, x // 4
        yy, xx = np.ogrid[-9:10, -9:10]
        a[j - 9 : j + 10, i - 9 : i + 10] += 90 * np.exp(-(xx * xx + yy * yy) / 13)
    m, n = a.shape
    wet = a <= 0
    edge = wet & ndi.binary_dilation(~wet)
    edge[[0, -1], :] = True
    edge[:, [0, -1]] = True
    done = (wet | edge).ravel()
    elev = a.ravel().tolist()
    fill = elev.copy()
    queue = [(elev[i], int(i)) for i in np.flatnonzero(edge)]
    heapq.heapify(queue)
    parent = [-1] * len(done)
    order = []
    while queue:
        level, i = heapq.heappop(queue)
        y, x = divmod(i, n)
        for dy, dx in (
            (-1, 0),
            (0, 1),
            (1, 0),
            (0, -1),
            (-1, -1),
            (1, 1),
            (-1, 1),
            (1, -1),
        ):
            if not (0 <= x + dx < n and 0 <= y + dy < m):
                continue
            k = i + dx + n * dy
            if done[k]:
                continue
            done[k] = True
            fill[k] = max(level + 0.0001, elev[k])
            parent[k] = i
            order.append(k)
            heapq.heappush(queue, (fill[k], k))
    flow = [1] * len(done)
    for i in reversed(order):
        flow[parent[i]] += flow[i]
    depth = np.array(fill, dtype="f").reshape(m, n) - a
    acc = np.array(flow, dtype="f").reshape(m, n)
    del order, flow, parent, fill, elev
    dx = field(rng, 13, 4) * 1.25
    dy = field(rng, 13, 4) * 1.25
    lakes = (warp(depth, dx, dy) > 9) & land
    ids, _num = ndi.label(lakes)
    sizes = np.bincount(ids.ravel())
    for x, y in soil:
        sizes[np.unique(ids[y - 18 : y + 19, x - 18 : x + 19])] = 0
    lakes &= sizes[ids] > 130
    runoff = unit(np.log1p(acc) / 10)
    fine = warp(runoff, dx, dy) * land
    stream = np.zeros_like(fine)
    for cutoff, thick in [(340, 0.3), (1750, 0.51), (6500, 0.74)]:
        src = ndi.gaussian_filter((acc > cutoff).astype("f"), thick)
        stream = np.maximum(
            stream, unit((warp(src, dx, dy) - (0.49 - thick * 0.31)) * 5)
        )
    stream *= land & ~lakes
    return lakes, stream, fine


def floes(shape, rng, field):
    h, w = shape
    dx = field(rng, 45, 6, 0.63) * 8
    dy = field(rng, 45, 6, 0.63) * 8
    crack = np.zeros(shape, "f")
    slab = np.zeros_like(crack)
    # Two jittered Voronoi scales. Near a cell edge the closest distances agree.
    for size, amount in [(111, 1), (37, 0.38)]:
        yp, xp = np.mgrid[-size : h + size : size, -size : w + size : size]
        sites = (
            np.stack((yp, xp), -1).reshape(-1, 2)
            + rng.uniform(-0.45, 0.45, (xp.size, 2)) * size
        )
        tree = cKDTree(sites)
        tone = rng.uniform(-1, 1, len(sites)).astype("f")
        for j in range(0, h, 128):
            r = slice(j, j + 128)
            y, x = np.mgrid[j : min(j + 128, h), 0:w]
            dist, idx = tree.query(np.stack([y + dy[r], x + dx[r]], -1), k=2, workers=3)
            crack[r] = np.maximum(
                crack[r],
                amount * np.exp((dist[:, :, 0] - dist[:, :, 1]) / (size * 0.023)),
            )
            slab[r] += amount * tone[idx[:, :, 0]]
    return crack, slab


def render(out, z, land, w, seed, inputs):
    rng = np.random.default_rng(seed + 901)
    layers = []

    def save(data, kind="mask"):
        if kind == "mask":
            data = byte(data)
        key = LAYERS[len(layers)]
        path = f"layers/{len(layers) + 1:02}_{key}.png"
        Image.fromarray(data).save(out / path, compress_level=2)
        layers.append(path)

    def mapfile(name, data):
        Image.fromarray(data).save(out / (name + ".png"), compress_level=3)

    shape = z.shape
    sea = ~land
    lat = np.linspace(0, 1, len(z), dtype="f")[:, None]
    rough = field(rng, 64, 7, 0.6)
    grain = rng.standard_normal(shape, dtype="f")
    # Screen Y increases downward. Flip it when encoding tangent normals.
    gy, gx = np.gradient(ndi.gaussian_filter(z, 0.78))
    gx *= 0.23
    gy *= 0.23
    length = np.sqrt(1 + gx * gx + gy * gy)
    slope = 1 - 1 / length
    light = unit((0.74 + 0.54 * gx + 0.42 * gy) / length)
    ridge = (z - ndi.gaussian_filter(z, 5)) * 0.019
    shade = unit(
        0.76 * light
        + 0.14
        + np.clip(ridge, -0.25, 0.25)
        + 0.029 * rough
        + 0.023 * grain
    )
    save(np.clip(np.rint(16384 + z * 48), 0, 65535).astype("uint16"), "raw")
    save(land)
    save(sea)
    save(w)
    # At exact half steps both masks were independently rounded to even.
    estimated = byte(land * (1 - w))
    for index, direction in MODEL["weight_half_steps"]:
        estimated.flat[index] = round(int(estimated.flat[index]) - direction * 0.5)
    save(estimated, "raw")
    save(shade)
    save(slope * land)
    save(np.arctan2(-gx, gy) / (2 * np.pi) % 1 * land)
    save(unit(ridge * 3) * land)
    save(unit(-ridge * 3) * land)
    save(unit(0.98 + np.minimum(0, ridge) * 1.65))
    save(
        np.stack(
            [
                byte(0.5 - 0.5 * gx / length),
                byte(0.5 + 0.5 * gy / length),
                byte(0.5 + 0.5 / length),
            ],
            -1,
        ),
        "raw",
    )
    del gx, gy, length, light
    coastdist = ndi.distance_transform_edt(land).astype("f")
    depth = ndi.distance_transform_edt(sea).astype("f")
    shelf = np.exp(-depth / 74) * sea
    save(np.exp(-0.4 * (coastdist + depth - 1)))
    save(shelf)
    save(smooth(depth / 680))
    save(coastdist / 520)
    save(np.exp(-coastdist / 24) * smooth(slope * 4) * land)
    lakes, stream, runoff = drainage(z, land, rng, field)
    save(runoff)
    save(stream)
    save(np.maximum(stream, lakes))
    heat = unit(
        0.39 + 0.60 * lat - 0.00115 * z + 0.079 * field(rng, 289, 6) + 0.033 * rough
    )
    moisture = unit(
        0.37
        + 0.17 * field(rng, 170, 7)
        + 0.15 * np.exp(-coastdist / 125)
        + 0.45 * runoff
        + 0.12 * unit(-ridge * 3)
    )
    save(heat * land)
    save(moisture * land)
    forest = (
        land
        * smooth((heat - 0.46) * 6)
        * smooth((moisture - 0.21) * 5)
        * smooth((0.48 - slope) * 4)
    )
    forest *= ~lakes
    forest *= 1 - stream
    save(forest)
    snowline = smooth((0.245 - heat) * 10)
    save(land * snowline)
    # Rule order matters. Water classes take precedence over vegetation.
    bio = np.full(shape, 4, dtype="uint8")
    bio[heat > 0.46] = 3
    bio[forest > 0.14] = 2
    bio[forest > 0.55] = 1
    bio[(heat < 0.33) & (z > 165)] = 5
    bio[(moisture > 0.68) & (slope < 0.08) & (z < 180)] = 6
    bio[(slope > 0.32) | ((heat < 0.29) & (z > 250))] = 7
    bio[(snowline > 0.37) & (slope < 0.53)] = 8
    bio[(snowline > 0.79) & (slope < 0.18) & (moisture > 0.36)] = 9
    bio[(coastdist < 4) & (slope < 0.12)] = 12
    bio[lakes] = 10
    bio[stream > 0.38] = 11
    bio[sea] = 0
    palette = np.array([color(c) for c in PALETTE.values()], dtype="uint8")
    mapfile("biomes", palette[bio])
    for i in range(1, len(PALETTE)):
        save(bio == i)
    trees = ndi.gaussian_filter(grain, 0.8)
    treepattern = unit(0.53 + trees * 1.35 + 0.18 * rough)
    grain_land = field(rng, 12, 4, 0.65)
    albedo = np.empty((*shape, 3), "uint8")
    hues = np.array(
        [
            (0, 0, 0),
            (34, 72, 48),
            (78, 105, 58),
            (160, 157, 86),
            (154, 121, 71),
            (122, 118, 92),
            (65, 105, 88),
            (118, 108, 99),
            (227, 237, 240),
            (164, 205, 224),
            (38, 106, 135),
            (74, 150, 178),
            (189, 170, 135),
        ],
        "f",
    )
    detail = grain_land * 5 + grain * 3 + rough * 6 + forest * (treepattern - 0.5) * 53
    for i in range(3):
        natural = hues[bio, i] + detail
        ocean = (
            [7, 26, 45][i]
            + shelf * [17, 65, 68][i]
            + rough * [1, 3, 4][i]
            + grain * 1.35
        )
        albedo[:, :, i] = np.clip(np.where(land, natural, ocean), 0, 255)
    del trees, grain_land, detail, treepattern, runoff

    def lit(a, sh):
        b = np.empty_like(a)
        for i in range(3):
            diffuse = a[:, :, i] * (0.46 + 0.76 * sh) + [12, 19, 25][i] * (1 - sh)
            b[:, :, i] = np.clip(np.where(land, diffuse, a[:, :, i]), 0, 255)
        return b

    save(albedo, "raw")
    save(
        np.where(land, 0.84 - 0.13 * forest + 0.09 * slope, 0.13)
        * np.where(lakes | (stream > 0.38), 0.2, 1)
    )
    mapfile("before", lit(albedo, shade))
    del moisture, forest, snowline
    crack, slab = floes(shape, rng, field)
    front = field(rng, 203, 7, 0.64)
    cold = 0.62 - 0.58 * lat + 0.39 * shelf + 0.17 * front + 0.06 * rough + 0.105 * slab
    ice = smooth((cold - 0.39) / 0.17) * sea
    ice *= 1 - 0.68 * crack
    cracks = crack * sea
    if not (0.18 < ice[sea].mean() < 0.85):
        raise ValueError("Unexpected sea ice fraction")
    drift = unit(0.51 + 0.23 * rough + 0.15 * front - 0.39 * ridge)
    snow = (0.91 + 0.1 * drift - 0.12 * heat) * smooth((0.76 - slope) * 2.25) * land
    snow = np.maximum(snow, (lakes | (stream > 0.38)) * 0.96).astype("f")
    exposed = land - snow
    save(snow)
    save(exposed)
    save(drift * snow)
    save(ice)
    save(sea - ice)
    save(sea * 4 * ice * (1 - ice))
    save(cracks * ice)
    save(np.maximum(lakes, stream))
    save(sea)
    save(cracks)
    save(
        unit(
            0.69 - 0.22 * lat + 0.09 * front + 0.18 * shelf + 0.1 * slab - 0.33 * cracks
        )
        * sea
    )
    save(land * (0.96 - 0.42 * slope + 0.04 * drift))
    for full in [False, True]:
        plate = np.empty_like(albedo)
        bare = np.empty_like(plate)
        for i in range(3):
            floe = (
                [159, 192, 209][i]
                + slab * 11
                + rough * 7
                + grain * 3
                + front * 6
                - 42 * crack
            )
            pack = (
                [192, 214, 228][i]
                + slab * 7
                + rough * 5
                + grain * 3
                + front * 6
                - 50 * crack
            )
            water = albedo[:, :, i]
            ocean = pack if full else water * (1 - ice) + floe * ice
            pale = [230, 242, 248][i] + 8 * (drift - 0.5)
            cover = (0.96 - 0.42 * slope + 0.04 * drift) if full else snow
            rock = [70, 80, 89][i] + rough * 5
            surface = rock * (1 - cover) + pale * cover
            bare[:, :, i] = np.clip(np.where(land, surface, ocean), 0, 255)
            lit_snow = surface * (0.31 + 0.93 * shade) + [4, 17, 31][i] * (1 - shade)
            plate[:, :, i] = np.clip(np.where(land, lit_snow, ocean), 0, 255)
        save(bare, "raw")
        save(
            np.where(
                land,
                0.79 + 0.15 * cover,
                0.15 + 0.46 * (1 if full else ice) + cracks * 0.12,
            )
        )
        mapfile("frozen" if full else "snow", plate)
    for name in ("footprint", "transition", "trails"):
        with Image.open(inputs / (name + ".png")) as mask:
            save(np.asarray(mask), "raw")
    return {
        "seed": seed,
        "layers": layers,
        "palette": PALETTE,
        "sea_ice": float(ice[sea].mean()),
    }
