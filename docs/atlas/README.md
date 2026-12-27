# Frostland in the browser

[Explore the atlas](https://djxmaicolx.github.io/Frostpunk/atlas/) · [Open in Spanish](https://djxmaicolx.github.io/Frostpunk/atlas/?lang=es) · [See the terrain method](../../Frostland/METHOD.md)

Find a city, scout resources and compare 86 locations from *Frostpunk* and *Frostpunk 2*. The map contains campaign spoilers.

1. Search for **New London** or cell **24522**. Select **Start here**. To start anywhere else, choose **Set pin** and tap the terrain.
2. Find **Old Dreadnought**. The card shows 32 cells to the left and six up on the unrotated map. The straight line measures separation. It ignores hazards, slopes and travel time. The gold trails come from one campaign.
3. Choose **Explore in 3D** at one of seven modelled sites. Drag to move and pinch or scroll to zoom. Right-drag to rotate and tilt, or tap **Rotate** in the close-up view. The compass resets the orientation.
4. Use **Share** to copy a link with the view, language, filters, climate, selected place and starting point. [Try the example](https://djxmaicolx.github.io/Frostpunk/atlas/?from=new-london&place=old-dreadnought).

**Layers** filters the map by game or type. Search covers all entries, including hidden ones. Use **Show entire atlas** for the distant sites. The map has a 2D fallback for devices without WebGL 2. The browser does not need a GitHub account, a game installation or Blender.

## Scope and data

The coordinates use the [regional atlas](../../Frostland/) grid of 4,608 × 3,200 units. One campaign cell spans ten units. The 76 FP2 locations use the campaign layout. The 10 FP1 entries are proposed placements, including alternative sites. The illustrated terrain, weather and buildings are interpretations. The viewer has no access to saves or live game positions.

- `data/places.json` holds bilingual notes, locations and 17 trails. Coordinates start at the upper left and increase rightward and downward.
- The three WebP maps share a 3,456 × 2,400 grid. The browser requests one climate at a time. `height.bin` contains 769 × 535 unsigned 16-bit little-endian heights in row order. The renderer maps the range to 0–110 units for visual relief.
- `settlements.js` builds original architectural sketches for New London, Winterhome, the Old Dreadnought, Outpost 11, the Arks, the Refugees and Site 113. The web edition does not distribute game models or textures.
- `world.js` handles terrain, cameras and gestures. `atlas.js` handles search, layers, links and measurements. Both views use the same positions and render on demand.

To preview a checkout, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs` from the repository root and visit `http://127.0.0.1:8000/atlas/`. GitHub Pages serves the same static files from `main` under `/docs`.

Unofficial fan work by [djxmaicolx](https://github.com/djxmaicolx). *Frostpunk* and *Frostpunk 2* are by 11 bit studios. This viewer includes [Three.js r180](https://github.com/mrdoob/three.js/tree/r180) under its [MIT license](vendor/three-LICENSE.txt).
