# Frostland · A regional atlas

**An unofficial reconstruction by [djxmaicolx](https://github.com/djxmaicolx)** based on *Frostpunk* and *Frostpunk 2* by 11 bit studios.

[![New London between the Old Dreadnought and Winterhome, with broken sea ice to the west](maps/atlas.jpg)](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/atlas.png)

[Full annotated map](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/atlas.png) · [Download the Python kit and offline viewer](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/Frostland-Atlas.zip) · [How the terrain was built](METHOD.md) · [Source code](tools/)

I started with my own Python terrain work, a collection of visual references and a question. Could the same valley explain the green landscape before the Great Frost, the first heavy snowfall and the route across the ice to the Old Dreadnought?

I kept one **4,608 × 3,200** grid for all five maps. Compare the bay west of New London in the first three views. The shore stays in place as water turns to broken floes and then to continuous pack ice. The fourth view shows which land cover the model assigns underneath the snow.

| Before the Great Frost | Heavy snowfall |
|---|---|
| [![Forests, alpine snow and open water](maps/before.jpg)](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/before.png) | [![Exposed rock, snow and broken sea ice](maps/snow.jpg)](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/snow.png) |
| **Full freeze** | **Biomes and water** |
| [![Continuous pack ice](maps/frozen.jpg)](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/frozen.png) | [![Thirteen land and water classes](maps/biomes.jpg)](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/Frostland/maps/biomes.png) |

### What can we trust?

The strongest evidence is the relative placement of cities in the *Frostpunk 2* campaign. With New London at the origin, the Old Dreadnought sits 32 cells left and six up. Winterhome sits 37 right and six up. I gave that layout priority across all 17,586 playable cells. The first game's seven peripheral terrain patches contribute only outside this area.

The placement of those distant patches, the coast, the relief between landmarks and the earlier ecosystems are interpretations. The three climates explore possibilities. They do not date individual events. The atlas has no official scale, geographic north or measured probability of matching a canonical continent.

### Explore the maps

1. Unzip the kit and open `Frostland/index.html` in a browser. The previews, English labels, territory outlines and trails work offline.
2. Pick the left and right maps and move **Split**. Select **Biomes** on either side for the color key. The trails show a particular campaign, even if you display them over an earlier climate.
3. For full resolution, choose **Repository PNGs** in a complete checkout or **Local build** after running the commands below. The latter also unlocks all 57 technical layers and an opacity slider.

### Reproduce the maps

The kit includes the processed terrain, numerical inputs, source, checks and JPEG previews. Full PNGs are linked above and can be rebuilt locally. The game and modding tools are unnecessary. This is a standalone atlas. Keep it outside the game directory.

Run from the extracted `Frostland` directory. The reference build used Python 3.15.1 on macOS and the versions in [requirements.txt](requirements.txt). Allow several GB of working memory and about 300 MiB of free space for each render.

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python tools/build.py
python tools/verify.py
```

Open `build/atlas.png` or switch the viewer to **Local build**. `build/layers.json` lists the layers, colors, seeds and partial sea ice measurement. The verifier checks the model and compares decoded pixels against [62 reference hashes](data/checks.json). Library or platform differences can affect rounding. Use a fresh output directory for each run.

To try a different relief and weather pattern while keeping the published shore and city locations, run

```sh
python tools/build.py --core-seed 127 --seed 118 --out experiment
python tools/verify.py experiment --variant
```

The optional Flask server serves the same local viewer. After installing `python -m pip install Flask==3.1.3`, run `python tools/serve.py` and open [the local viewer](http://localhost:5050/). The server only reads the atlas files.

### How the pictures were made

Python computes the pixels directly from height, slope, drainage, temperature, vegetation, snow and ice fields. No generative image model was used to draw the terrain or climate maps. NumPy performs the grid arithmetic, SciPy handles spatial interpolation, filtering and nearest-neighbor queries, and Pillow resizes fields and encodes the images. [Follow one elevation sample through the model](METHOD.md) or inspect [the numerical implementation](tools/climate.py).

The kit starts from the finished regional surface. It includes the central relief algorithm and a reusable outer tile sampler. The original game resources, saves and reference captures stay out of the distribution. A complete Blender scene remains future work.
