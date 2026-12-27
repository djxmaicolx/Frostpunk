# Frostland in the browser

[Explore the atlas](https://djxmaicolx.github.io/Frostpunk/atlas/) · [Open in Spanish](https://djxmaicolx.github.io/Frostpunk/atlas/?lang=es) · [Inspect the Old Dreadnought](https://djxmaicolx.github.io/Frostpunk/atlas/?place=old-dreadnought&close=1)

Find a city, scout resources and compare 86 locations from *Frostpunk* and *Frostpunk 2*. The map contains campaign spoilers.

1. Search for **New London** or cell **24522**. Select **Start here**. To start anywhere else, choose **Set pin** and tap the terrain.
2. Find **Old Dreadnought**. The card shows 32 cells to the left and six up on the unrotated map. The straight line measures separation. It ignores hazards, slopes and travel time. The gold trails come from one campaign.
3. Choose **Explore in 3D**. Drag to move and pinch or scroll to zoom. Right-drag to rotate and tilt, or tap **Rotate**. Switch between **Surroundings**, **Center** and **Close-up**. The compass resets the orientation. **Fast** lighting favors small screens. **Realistic** adds local shadows.
4. Use **Share** to copy a link with the view, language, filters, climate, selected place and starting point. [Try the example](https://djxmaicolx.github.io/Frostpunk/atlas/?from=new-london&place=old-dreadnought).

**Layers** filters the map by game or type. Search covers all entries, including hidden ones. Use **Show entire atlas** for the distant sites. The map has a 2D fallback for devices without WebGL 2. The public atlas works without a GitHub account, game installation or Blender.

## 3D scenarios

Open **Scenarios** or the matching icon beside **Set pin**. Select a destination. Its 3D model loads automatically as you approach, leaving the rest of the atlas available while it loads.

- The six scenario exports use lossless gzip compression. Each download is 9.2–16.3 MB. Opening the regional map requires none of these files. Changing destinations cancels pending downloads and frees the previous scenario's decoded geometry and textures.
- The six scenarios open with their starting buildings, streets and resources. New London starts with its generator and stockpiles. Winterhome keeps the tents, bunkhouses and ruins already present at the start. The Old Dreadnought appears on its own.
- **Light terrain** reduces the ground triangle count while keeping the same buildings. **Full terrain** restores the original ground. Full detail needs WebGL 2, bitmap decoding and gzip decompression streams. If loading fails, use **Retry**.
- Under **Optional local models**, you can replace any scene in the current tab with a compatible file. **Clear local files** or a page reload restores the built-in models. Your selections are never uploaded, saved in the URL or included with shared links.

| Destination | Compatible scenario export |
| --- | --- |
| New London | A New Home.glb |
| Winterhome | The Fall of Winterhome.glb |
| Outpost 11 | On the Edge.glb |
| The Arks | The Arks.glb |
| The Refugees | The Refugees.glb |
| Site 113 | The Last Autumn.glb |

The Spanish scenario names also work. The reader checks the structure, root, transforms, embedded images and 512 × 512 ground of each supported export. Renaming an unrelated model will not convert it. The optional **Old Dreadnought.glb** input accepts the matching static ship assembly. FrostResearch F7 generated the six GLBs from Frostpunk scenario data. They include 319 meshes and 162 embedded images. The scenario geometry and textures include assets from Frostpunk by 11 bit studios.

## Where the detail comes from

The [Old Dreadnought](data/dreadnought.glb) uses the complete static Blender export in its travel pose, including the ten template-derived parts. The GLB contains 556,007 triangles and nine PBR materials. The ship uses material colors without separate texture images. The 14.9 MB file loads only near the ship.

The regional terrain and ice use the atlas project's own work. At a distance and while a model loads, markers identify locations on the terrain. The remaining 79 locations keep their markers and notes. All buildings in a scenario come from that scenario's GLB. The interactive web renderer approximates Blender lighting.

The [regional atlas](../../Frostland/METHOD.md) uses 4,608 × 3,200 map units. One campaign cell spans ten units. The 76 FP2 locations use the campaign layout. The 10 FP1 entries are proposed placements, including alternative sites. The viewer has no access to saves or live game positions.

## Implementation

- `data/places.json` holds bilingual notes, locations and 17 trails. Coordinates start at the upper left and increase rightward and downward.
- Three 3,456 × 2,400 WebP maps load one climate at a time. `height.bin` contains 769 × 535 unsigned 16-bit little-endian heights in row order over a 0–110 visual range. `ridges.bin` contains seven 129 × 129 height fields sampled every 1.5 units. `terrain.js` lists the destinations in storage order and stitches each scenario ground to 2,044 boundary edges.
- `models.js` decodes the Old Dreadnought and the 12 sectors of regional rock and ice in `data/crags/`.
- `scenes.js` streams the active compressed file from `data/scenes/` and bounds decompression by the expected size. The `*.glb.gz` files expand to their original GLBs.
- `world.js` handles cameras, lighting and gestures. `detail.js` switches nearby geometry and releases distant resources. `local-scenes.js` reads embedded buffers in memory and groups repeated meshes into instances. `motion.js` reduces ground detail during motion and restores the full surface at rest. Rendering runs on demand.

To preview a checkout, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs` from the repository root and visit `http://127.0.0.1:8000/atlas/`. GitHub Pages serves the same static files from `main` under `/docs`.

Unofficial fan work by [djxmaicolx](https://github.com/djxmaicolx). *Frostpunk* and *Frostpunk 2* are by 11 bit studios. This viewer includes [Three.js r180](https://github.com/mrdoob/three.js/tree/r180) under its [MIT license](vendor/three-LICENSE.txt).
