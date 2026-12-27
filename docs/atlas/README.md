# Frostland in the browser

[Explore the atlas](https://djxmaicolx.github.io/Frostpunk/atlas/) · [Open in Spanish](https://djxmaicolx.github.io/Frostpunk/atlas/?lang=es) · [Inspect the Old Dreadnought](https://djxmaicolx.github.io/Frostpunk/atlas/?place=old-dreadnought&close=1)

Find a city, scout resources and compare 86 locations from *Frostpunk* and *Frostpunk 2*. The map contains campaign spoilers.

1. Search for **New London** or cell **24522**. Select **Start here**. To start anywhere else, choose **Set pin** and tap the terrain.
2. Find **Old Dreadnought**. The card shows 32 cells to the left and six up on the unrotated map. The straight line measures separation. It ignores hazards, slopes and travel time. The gold trails come from one campaign.
3. Choose **Explore in 3D**. Drag to move and pinch or scroll to zoom. Right-drag to rotate and tilt, or tap **Rotate**. Switch between **Surroundings**, **Center** and **Close-up**. The compass resets the orientation. **Fast** lighting favors small screens. **Realistic** adds local shadows.
4. Use **Share** to copy a link with the view, language, filters, climate, selected place and starting point. [Try the example](https://djxmaicolx.github.io/Frostpunk/atlas/?from=new-london&place=old-dreadnought).

**Layers** filters the map by game or type. Search covers all entries, including hidden ones. Use **Show entire atlas** for the distant sites. The map has a 2D fallback for devices without WebGL 2. The public atlas works without a GitHub account, game installation or Blender.

## Local scenario files

The [scenario picker](https://djxmaicolx.github.io/Frostpunk/atlas/?scenes=1) offers seven public destinations. If you have compatible standalone GLB exports of the six scenarios, you can also load them on your own device. You need WebGL 2 and a browser with bitmap decoding.

1. Select **Scenarios** or the matching icon beside **Set pin**, then **Choose GLB files**. You can select multiple exports.
2. Open one of the marked destinations. Only the closest active scene is decoded. Compare it with the reconstruction using **Public view** and **Local view**. In New London, **Hide homes** removes the illustrative inhabited district.
3. **Clear local files** drops the selections. Reloading the page, including changing language, also clears them. Shared links always open the public version. The viewer does not upload the selected files or store them in the URL or browser storage.

| Destination | Compatible scenario export |
| --- | --- |
| New London | A New Home.glb |
| Winterhome | The Fall of Winterhome.glb |
| Outpost 11 | On the Edge.glb |
| The Arks | The Arks.glb |
| The Refugees | The Refugees.glb |
| Site 113 | The Last Autumn.glb |

The Spanish scenario names also work. The reader checks the structure, root, transforms, embedded images and 512 × 512 ground of each supported export. Renaming an unrelated model will not convert it. The optional **Old Dreadnought.glb** input accepts the matching static ship assembly. The project does not include the six game exports.

## Where the detail comes from

The public ship carries 1,480 author-made components from the Blender model in its travel pose. The web edition replaces ten template-derived parts with new geometry. The model uses nine materials and 164,736 triangles. It loads only near the ship.

The regional terrain, ice, piers, paths, pipes and lamps use the atlas project's own work. The web edition reuses 799 placements across 81 layouts, including the inhabited district in New London. The viewer builds illustrative buildings and figures at these positions. Public local scenes remain interpretations. The interactive web renderer approximates Blender lighting.

The [regional atlas](../../Frostland/METHOD.md) uses 4,608 × 3,200 map units. One campaign cell spans ten units. The 76 FP2 locations use the campaign layout. The 10 FP1 entries are proposed placements, including alternative sites. The viewer has no access to saves or live game positions.

## Implementation

- `data/places.json` holds bilingual notes, locations and 17 trails. Coordinates start at the upper left and increase rightward and downward.
- Three 3,456 × 2,400 WebP maps load one climate at a time. `height.bin` contains 769 × 535 unsigned 16-bit little-endian heights in row order over a 0–110 visual range. `ridges.bin` contains seven 129 × 129 height fields sampled every 1.5 units. `terrain.js` lists the destinations in storage order and stitches each optional local ground to 2,044 boundary edges.
- `data/districts.json` indexes batches in `structures.bin` and stores placement types, offsets, rotations and widths. The batches and 12 sectors in `crags/` contain quantized project geometry. `models.js` decodes their vertices, triangle indices and surface palettes.
- `world.js` handles cameras, lighting and gestures. `detail.js` switches nearby geometry and releases distant resources. `local-scenes.js` reads embedded buffers in memory and groups repeated meshes into instances. `motion.js` reduces ground detail during motion and restores the full surface at rest. Rendering runs on demand.

To preview a checkout, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs` from the repository root and visit `http://127.0.0.1:8000/atlas/`. GitHub Pages serves the same static files from `main` under `/docs`.

Unofficial fan work by [djxmaicolx](https://github.com/djxmaicolx). *Frostpunk* and *Frostpunk 2* are by 11 bit studios. This viewer includes [Three.js r180](https://github.com/mrdoob/three.js/tree/r180) under its [MIT license](vendor/three-LICENSE.txt).
