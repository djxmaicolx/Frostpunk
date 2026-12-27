# From campaign positions to an ice-covered landscape

[Atlas and downloads](README.md) · [Terrain model](tools/terrain.py) · [Water, vegetation and ice](tools/climate.py) · [Tests](tools/verify.py)

## One pixel, three seasons

Start at New London, column 2,570 and row 1,620. The reference elevation PNG stores **17,223** there. Subtract the sea-level code of 16,384 and divide by 48. The result is about **17.48** in the atlas's relative height units. Sixty pixels to the right the same calculation gives **63.90**. Those samples describe the low center and the higher rim of the reconstructed basin. There is no conversion to meters.

The pre-Frost classification puts the future city center in wetland. Why? Its moisture layer reads 203 out of 255, its local slope rounds to zero and the height is below 180. The wetland rule overrides the earlier forest candidate even though the canopy suitability layer is high. The snowfall pass then gives the same pixel snow cover of 220 out of 255. This is a prediction of the chosen rules. The games do not establish that New London once stood on a marsh.

## Why the center follows Frostpunk 2

A single alignment of both games failed a simple distance test. Divide the New London–Tesla City distance by the New London–Winterhome distance. In the earlier comparison the ratios were about 1.04 and 0.53 respectively for the first and second games. Rotation, reflection and uniform scaling all preserve that ratio. Forcing the landmarks to fit would distort at least one layout.

I used the chapter 5 campaign as the central reference. Five of eight inspected saves had the same campaign layout. They could represent moments in a single playthrough. The comparison checks consistency over time and cannot establish how common the layout is across campaigns.

* Two blocked regions were excluded from a 224 × 224 grid. The remaining 35 territories cover 17,586 distinct cells. The gameplay boundary alone says nothing about where the sea begins.
* Game +Y points right and +X points up in this projection. Each cell occupies 10 × 10 pixels. The atlas origin is the upper left. New London is at (2570, 1620), Winterhome at (2940, 1560) and the Old Dreadnought at (2250, 1560).
* All 75 tracked sites were within half a cell per axis of their assigned centers. The model uses cell centers. Eighteen recorded path sequences reduced to 17 distinct routes. They document travel infrastructure at one point in play.
* The mask in layer 55 excludes first-game relief throughout the playable center. A 94-pixel falloff blends the surroundings outside it. Layers 04 and 05 describe mixing weights. Neither is a probability of accuracy.

## Building the elevation surface

**Outer region.** I reviewed 14 first-game scenes and placed seven peripheral patches, including The Arks, The Refugees and Site 113. Each had a proposed center, width, rotation and vertical gain. For each atlas pixel I inverted the placement matrix to find its local texture coordinates, sampled the local 4,096 × 4,096 height grid with bilinear interpolation and faded the edges into a multiscale ridge field. [The reusable tile sampler](tools/terrain.py) accepts independent arrays. Its output can be tested with a synthetic tile, as in [verify.py](tools/verify.py).

The approach to Site 113 in *The Last Autumn* needs navigable water. I used the connected low area of the green landscape and continued it into an inlet. Maritime locations and the route toward the Old Dreadnought also constrain where water is plausible. The precise bay shapes and distances between scenarios remain design choices.

**Campaign region.** The third coordinates of territory and site markers guide broad relief. They may include presentation offsets. [model.json](data/model.json) stores normalized parameters, and [districts.png](data/districts.png) indexes the territories in the order of the district keys, starting at one. Zero is outside the campaign. The terrain code smooths the regional values, perturbs the sampling grid and adds Gaussian influence around each tracked site. A site can contribute at most 77% of this local interpolation.

Successively finer random fields shape ridges. Explicit depressions and raised rims model New London and Winterhome. Maritime districts guide a separate water field. The model cuts channels and keeps selected landmarks above water. These choices explain why relief can look convincing even where the evidence is sparse.

**Reproduction boundary.** The default build restores the merged surface from [elevation.png](data/elevation.png) and numeric rounding residuals in `precision.npz`. The latter stores differences between float32 bit patterns in the decoded grid and the original composite. Small changes on nearly level ground can redirect drainage. The 8-bit outer mask also needs 18 half-step cases to reproduce its independently rounded complement. The kit contains processed inputs and leaves the original scenes and saves out. It cannot repeat the initial collection from the games.

The verifier separately recalculates the central model with seed 113 and checks the interior at least eight pixels inside the mask to a tolerance of 0.001 relative units. With `--core-seed`, the builder recalculates the relief and fades it into the stored surface over 45 pixels inside the edge. That experiment preserves the published land mask.

## Drainage, forests and the Great Frost

1. **Surface geometry.** NumPy estimates horizontal and vertical derivatives of a smoothed elevation field. Their direction and magnitude drive normals, slope and shaded relief. SciPy distance transforms measure proximity to shore. Offshore depth is a visual approximation.
2. **Water.** A Priority-Flood traversal starts at the coast and grid edges on a 1,152 × 800 grid. A minimum heap visits eight-connected neighbors and raises enclosed depressions just enough to drain. The code counts contributing cells in reverse order. Large accumulations become streams. Sufficiently deep, connected depressions become lake candidates. Local adjustments keep lakes clear of selected settlements.
3. **Land cover.** The lower edge of the image is warmer by design. Each additional 100 relative elevation units reduces the heat index by 0.115 before clipping. Coastal proximity, runoff and hollows raise moisture. Ordered rules assign 12 land and inland water classes plus ocean. The viewer legend uses the exact palette in `layers.json`.
4. **Snow and ice.** Steep slopes retain less snow. Two displaced Voronoi patterns with nominal spacing of 111 and 37 pixels break the ice into floes. SciPy's `cKDTree` finds the two nearest sites. Near a cell edge their distances nearly match, producing a fracture. The snowfall map has mean ice coverage of **52.48% over ocean pixels** for seed 113. The frozen map covers the entire ocean and keeps visible surface fractures. Neither value measures historical likelihood.

These are computational cartography techniques applied to a fictional landscape. The temperature, moisture, flow and ice values are relative design fields without observed weather, measured discharge or a calibrated glacier model.

## Layer guide

| Numbers | Contents |
|---|---|
| 01–05 | 16-bit elevation, land, ocean and terrain contributions |
| 06–12 | Hillshade, slope, aspect, ridges, valleys, ambient occlusion and normals |
| 13–17 | Shore, shelf, relative depth, inland distance and cliffs |
| 18–24 | Drainage, streams, freshwater, heat, moisture, canopy and snow persistence |
| 25–36 | Twelve mutually exclusive classes covering all land, including inland water |
| 37–38 | Pre-Frost base color and roughness |
| 39–46 | Snow, rock exposure, drift, sea ice, open water, front, cracks and frozen freshwater |
| 47–50 | Pack ice, fractures, relative thickness and compacted snow |
| 51–54 | Base color and roughness for snowfall and full freeze |
| 55–57 | Campaign footprint, transition and trails |

The three transparent overlays in `data/` add names, boundaries and routes. They share the same origin and dimensions as the five public maps. For future 3D work, import layer 01 as linear height data and keep the shaded maps separate from the base color.
