# Credits

## 3D models

- "Porsche GT3 RS" (https://skfb.ly/oR999) by Black Snow is licensed under Creative Commons Attribution (http://creativecommons.org/licenses/by/4.0/). Converted for the game (rescaled to the real car's dimensions, split into animated parts, materials merged and meshes reduced): `game/cars/gt3rs/hd/gt3rs_hd.glb`.

## Environment

All environment assets below are CC0 (public domain) from Poly Haven (https://polyhaven.com/license) and ambientCG (https://docs.ambientcg.com/license/). The downloads live in the git-ignored `art/env/source/` (`tools/env/fetch_env_assets.sh` fetches them again); the game-ready high-resolution set is built into the git-ignored `game/env/hd/` by `tools/env/` and small fallbacks are committed in `game/env/sky/` and `game/env/surfaces/`. Sizes are the downloaded files.

Skies (Poly Haven, by Greg Zaal and Jarod Guest):
- Kloofendal 48d Partly Cloudy (Pure Sky), https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky, 16K HDR, https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/16k%2B/kloofendal_48d_partly_cloudy_puresky_16k.hdr, 262,444,413 bytes. Sunny afternoon preset.
- Qwantani Sunset (Pure Sky), https://polyhaven.com/a/qwantani_sunset_puresky, 16K HDR, https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/16k%2B/qwantani_sunset_puresky_16k.hdr, 205,647,060 bytes. Golden hour preset.
- Kloppenheim 02 (Pure Sky), https://polyhaven.com/a/kloppenheim_02_puresky, 16K HDR, https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/16k%2B/kloppenheim_02_puresky_16k.hdr, 296,041,508 bytes. Night preset.

Surfaces (Poly Haven, colour, OpenGL normal, AO/roughness/metal and displacement JPGs from https://dl.polyhaven.org/file/ph-assets/Textures/jpg/<resolution>/<id>/):
- Asphalt Track by Dimitrios Savva, https://polyhaven.com/a/asphalt_track, 4K: 14,847,841 + 15,267,669 + 10,594,366 + 2,996,796 bytes. Track surface.
- Asphalt Pit Lane by Dimitrios Savva, https://polyhaven.com/a/asphalt_pit_lane, 4K: 15,368,268 + 16,423,569 + 10,455,404 + 3,090,369 bytes. Repair patches and tarmac run-off.
- Grass Ground by Charlotte Baglioni, https://polyhaven.com/a/grass_ground, 2K: 3,787,330 + 5,968,024 + 3,850,286 + 2,667,246 bytes. Dry patches.
- Forest Ground 06 by Charlotte Baglioni, https://polyhaven.com/a/forest_ground_06, 2K: 3,375,916 + 5,786,341 + 4,209,470 + 1,846,804 bytes. Dirt.
- Aerial Rocks 02 by Rob Tuytel, https://polyhaven.com/a/aerial_rocks_02, 2K: 2,914,545 + 4,300,188 + 818,655 + 320,733 bytes. Rock on steep slopes.

World boundary scans (Poly Haven, 2K colour, OpenGL normal, AO/roughness/metal and displacement JPGs from the same address; `art/env/scripts/frontier_textures.py` packs them into `game/tools/frontier/`, 13 MB that only the desktop game carries):
- Cliff Side by James Ray Cock, Jenelle van Heerden and Dario Barresi, https://polyhaven.com/a/cliff_side. Canyon sandstone.
- Marble Cliff 01 by Amal Kumar, https://polyhaven.com/a/marble_cliff_01. Mountain rock and boulders.
- Dry Riverbed Rock by Amal Kumar, https://polyhaven.com/a/dry_riverbed_rock. Sea cliffs.
- Gray Rocks by Dimitrios Savva, https://polyhaven.com/a/gray_rocks. Scree and lake shingle.
- Aerial Beach 01 by Rob Tuytel, https://polyhaven.com/a/aerial_beach_01. Beach sand.
- Red Laterite Soil Stones by Amal Kumar, https://polyhaven.com/a/red_laterite_soil_stones. Canyon soil.

Shore rock scans ([CC0 models from Poly Haven](https://polyhaven.com/license), 2K glTF; `art/env/scripts/shore_rocks.py` simplifies them into `game/tools/frontier/rocks/`, 14 MB for the desktop, and `game/env/shore/`, 1.2 MB for every build):
- Boulder 01 by Rico Cilliers, https://polyhaven.com/a/boulder_01. Sea stacks, outcrops and fallen blocks.
- Coast Land Rocks 02 by Rob Tuytel and Rico Cilliers, https://polyhaven.com/a/coast_land_rocks_02. Shore boulders.
- Coast Land Rocks 03 by Rob Tuytel and Rico Cilliers, https://polyhaven.com/a/coast_land_rocks_03. Shore boulders.
- Namaqualand Boulder 03 by Jenelle van Heerden and Dario Barresi, https://polyhaven.com/a/namaqualand_boulder_03. Single blocks.

Surfaces (ambientCG, 2K JPG zips from https://ambientcg.com/get?file=<id>_2K-JPG.zip):
- Grass 004, https://ambientcg.com/view?id=Grass004, 39,900,302 bytes. Mown grass near the track.
- Grass 001, https://ambientcg.com/view?id=Grass001, 38,930,280 bytes. Longer grass further out.
- Gravel 023, https://ambientcg.com/view?id=Gravel023, 31,379,349 bytes. Gravel traps.
- Carpet 010, https://ambientcg.com/view?id=Carpet010, 39,335,202 bytes. Artificial turf behind the curbs (fibre detail, normal and roughness; the printed stripes are removed and the colour is set in the terrain shader).

Bridge and tunnel kit (ambientCG, 2K JPG zips from the same address, unpacked into `art/env/source/cc0/<id>/`; `art/env/scripts/texgen_structures.py` blends them into the `struct_*` and `structures` textures in `game/env/hd/textures/`):
- Concrete 034, https://ambientcg.com/view?id=Concrete034. Board-marked concrete of abutments, portals, girders and tunnel linings.
- Bricks 076 A, https://ambientcg.com/view?id=Bricks076A. Coursed stone of abutments, wing walls and headwalls.
- Bricks 054, https://ambientcg.com/view?id=Bricks054. Brick tunnel lining, portal and walls.
- Tiles 107, https://ambientcg.com/view?id=Tiles107. Wall tiles of the cut-and-cover tunnel.
- Metal 041 B, https://ambientcg.com/view?id=Metal041B, and Rust 009, https://ambientcg.com/view?id=Rust009. Painted steel of the plate girder bridge.

## Roadster after rain

The desktop game and experiment use these [CC0 assets from Poly Haven](https://polyhaven.com/license) in `game/tools/rain/assets/` and `game/tools/desktop/`.

- [Shudu Lake](https://polyhaven.com/a/shudu_lake) by Alex Radosnov. The upper hemisphere of the 4K HDR panorama was filtered down to 2048 × 512 and packed as `rain_fallback.res` for the storm sky.

- [Kloppenheim 01 (Pure Sky)](https://polyhaven.com/a/kloppenheim_01_puresky) by Greg Zaal and Jarod Guest, 2K HDR sky for the low sun after rain.
- [Misty Pines](https://polyhaven.com/a/misty_pines) by Greg Zaal, 2K HDR panorama for ambient lighting and reflections.
- [Fir Tree 01](https://polyhaven.com/a/fir_tree_01) by Rob Tuytel and Rico Cilliers, 1K bark and twig diffuse maps and twig alpha mask for the procedural fir trees.

## Desktop woodland

The branch and ground cover atlas in `game/tools/woodland/branches.webp` contains new renders of these [CC0 models from Poly Haven](https://polyhaven.com/license). The close-up trunks use the Fir Tree 01 bark texture listed above.

- [Tree Small 02](https://polyhaven.com/a/tree_small_02) by Rico Cilliers
- [Fir Tree 01](https://polyhaven.com/a/fir_tree_01) by Rob Tuytel and Rico Cilliers
- [Searsia Lucida](https://polyhaven.com/a/searsia_lucida) by James Ray Cock and Jenelle van Heerden
- [Fern 02](https://polyhaven.com/a/fern_02) by Rob Tuytel and Rico Cilliers
- [Shrub 03](https://polyhaven.com/a/shrub_03) by Rico Cilliers

## Fonts

Roadster Display is an original uppercase face drawn for Roadster Racing. The game, the web launch page and the controller share `game/ui/fonts/RoadsterDisplay.ttf` for the wordmark, headings, actions and tabular numerals.

The supporting fonts below are licensed under the SIL Open Font License 1.1 (https://openfontlicense.org). They are the variable TTFs from Google Fonts (https://github.com/google/fonts) and are bundled unmodified in `game/ui/fonts/`, each with its licence text (`OFL-<name>.txt`).

- Inter Tight, copyright 2022 The Inter Project Authors (https://github.com/rsms/inter-tight), from https://github.com/google/fonts/tree/main/ofl/intertight. Supporting text, names and mixed-case labels.
- JetBrains Mono, copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono), from https://github.com/google/fonts/tree/main/ofl/jetbrainsmono. Data rows, labels and hints.

The fallback for key symbols those fonts lack is a cut-down DejaVu Sans Bold 2.37 (https://dejavu-fonts.github.io), `game/ui/fonts/DejaVuSymbols.ttf`, under the licence in `LICENSE-DejaVu.txt` next to it.

The iPhone app bundles static Medium/Bold weights of JetBrains Mono and Bold/ExtraBold weights of Inter Tight in `controller/PhoneRacer/Fonts/`, with the same licence texts.

## Code

- NVIDIA FXAA 3.11 by Timothy Lottes, copyright 2014-2015 NVIDIA Corporation, under the BSD 3-Clause licence of the NVIDIA GameWorks Graphics Samples (`es3-kepler/FXAA/FXAA3_11.h`; the same text Godot Engine carries in `servers/rendering/renderer_rd/shaders/effects/tonemap.glsl`). The web version's anti-aliasing pass, `game/scripts/world/web_post.gdshader`, is a rewrite of its quality path for a Godot canvas shader and keeps the licence text.
- libdbus (https://www.freedesktop.org/wiki/Software/dbus/), copyright Red Hat, Inc. and others, used under the Academic Free License 2.1. It is compiled into the Linux game library to find the iPhone over Bluetooth.
