# Track elevation

Tracks get their hills from a landscape, not from random bumps along the road. The generator (`sim/core/src/elevation.rs`) builds a gentle terrain, lays the track over it, then shapes the road's height profile to the rules real circuits follow. The game and the AI tuner both call the same Rust code, so they drive on identical ground.

## How a profile is made

1. **Landscape.** Seven broad hills and valleys (110–320 m across, ±6–18 m) plus three long, low waves (400–900 m), seeded per track.
2. **Drape.** The track's centre line samples the landscape height.
3. **Shape.** The draped profile is smoothed, then corrected until every rule holds:
   - **Gradient:** at most 11%.
   - **Crests:** at the speed the car arrives, a crest may unload it by at most 0.35 g, so fast crests are much flatter than slow ones and the car never takes off. Speeds are estimated for the car's tyre grip (`ElevationParams::design_grip`, 1.15 by default).
   - **Dips (compressions):** at most 0.9 g of extra load. Compressions are where elevation feels best, so they are allowed to be much sharper than crests.
   - **Start/finish:** flat from 150 m before the line to 60 m after it, so the grid sits level.
4. **Choose.** 48 landscapes are tried and scored. The score rewards:
   - a 16–28 m height range;
   - several distinct rises and falls;
   - a fast compression of at least 0.45 g (the signature moment);
   - a blind crest before a braking zone;
   - braking zones that run uphill.

   It penalises too much steep road. The best one is kept.
5. **Banking.** Corners lean into the turn by up to 4.5°, more for fast corners, plus a share of the landscape's own cross slope (which can make a corner slightly off-camber). Tight corners (radius under about 40 m), like hairpins, stay flat, as on real circuits.
6. **Terrain.** A 1 m height grid covers the track and 250 m around it.
   - Within the road and kerbs it is the banked road surface. Where several stretches of road are close (the inside of a hairpin), their surfaces are blended smoothly by distance, so there are no steps; the road, line and kerb meshes are placed on this same surface, so what you see is what you drive on.
   - Next to the road it blends into the landscape.
   - Towards the edge it fades gently to the flat test ground.

   The whole landscape is solid: within 80 m of the track the collision surface uses the 1 m grid, and everywhere else 4 m blocks, which is plenty for open grass. Godot gets the same triangles for Jolt, and the native car raycasts them directly (`tests/terrain_probe.gd` checks the two agree across the track and the whole landscape; `tests/infield_drop.gd` drops a car far out in the infield).

On the current track (seed 7) this gives a 21 m range with a 0.84 g compression, crests within 0.35 g and gradients up to about 10%.

## Drawing the road over the terrain

Grass must never show through the road. Three things guarantee it:

- **Dense road mesh.** The road, line and kerb meshes have a vertex at least every metre, both across and along the track, each placed on the driving surface. Without this, a road drawn as one flat strip edge to edge sits up to 12 cm below the surface where the ground bulges (the inside of the final hairpin).
- **1 m grass near the road.** The grass is drawn on a 1 m grid within about 11 m of the centre line, matching the surface the road follows, and on a 2 m grid elsewhere. Where the two grids meet, the 1 m edge vertices are placed on the 2 m edge, so there are no cracks.
- **Sunk grass under the road.** Grass vertices that are fully covered by the road (within 3.4 m of the centre line, so every triangle that touches them stays under the asphalt) are drawn 30 cm lower.

`road_always_hides_the_terrain` in `sim/core/tests/elevation.rs` rebuilds the drawn road and grass exactly as the game does and checks every point of the road on several elevation seeds (`ROAD_SEEDS=1,2,…` to choose them; 20 seeds pass, with at least 8 mm of clearance). It also checks that no sunk grass could show beside the road.

## What uses it

- **Car physics:** the wheels raycast the terrain, so slopes, crests, compressions and banking come from the existing suspension and tyre model.
- **AI speed plan:** the racing line's speed plan accounts for gravity on slopes (less braking needed uphill, more downhill), grip lost on crests and gained in compressions, and banking.
- **Placement:** grid places, rescues and resets sit on the surface.

## Checks

`cargo test --release` in `sim/` checks the rules above on the generated track, and that the terrain matches the road surface. After changing the elevation, retune the AI with `tools/tune_track.sh`.

# Track surfaces

Every surface the wheels can touch is decided in one place, `Track::surface_at` in `sim/core/src/track.rs`, from the lateral offset to the nearest centre-line point. The game (`RaceTrack.surface_kind` calls it through `NativeTrack.surface_kind_at`), the native car and the AI tuner all use it.

| Surface | Where | Grip | Cues |
| --- | --- | --- | --- |
| Road | within 6.5 m of the centre line, tarmac run-off, the pit lane and its entry and exit, and anywhere outside the landscape | 1.0 | road noise |
| Curb | 6.5 to 7.9 m on corners (`curbed`) | 0.92 | curb rumble and haptics at the ridge rate |
| Grass | everything else on the landscape, including the artificial turf strips behind the curbs | 0.62 | grass rumble |
| Gravel | gravel traps on the outside of the fast corners | 0.5, plus a drag of 0.45 of the wheel load against the sliding direction | gravel crunch, a rough irregular haptic buzz |

**Run-off zones.** Corners are found from the curvature (more than 1/400 per metre, turning more than 15°). Corners whose tightest radius is at least 25 m are fast: their outside gets a gravel trap from 1.5 m behind the curb (grass in between, drawn as astroturf) out to 18 m, from 16 m before the corner to 50 m after it. The slower corners (the hairpins) get 10 m of tarmac run-off on the outside instead, painted in stripes; it drives as road. On the current track the gravel traps are the long left-hander after the start and the right-hander in the middle of the lap.

**Drawing.** The road is one mesh whose UVs are the distance along the track and the lateral offset, so the road shader (`scripts/world/road.gdshader`) paints the edge lines, the finish line, the grid boxes, repair patches and seams, and the rubber laid down along the AI racing line (darker and smoother, heavier in braking zones and corner exits), marbles off line in corners and skid marks in braking zones, all from a small per-point data texture (`TrackSurfaces.set_line`). The landscape shader (`scripts/world/terrain.gdshader`) reads a 0.5 m surface field from `Track::surface_field` (lateral offset, track position, gravel and run-off masks, built by the same rules as the physics), so the gravel and run-off it draws are exactly where the car feels them. Curbs are a separate raised mesh (up to 3.4 cm with 0.5 m ridges; the height is visual, the physics surface stays flat). Live tyre marks from every car are one batched MultiMesh of fading quads (`scripts/world/tyre_marks.gd`).

**Pit lane and paddock.** `Track::paddock` (`find_paddock` in `sim/core/src/track.rs`) looks for the straight that contains the start line (low curvature, no run-off zone). If it is long enough for a pit lane of at least 100 m it lays out, on the inside of the lap:

- the pit wall's track-facing face 2.5 m beyond the track edge (9 m from the centre line), 2.5 m deep;
- a 13.5 m pit lane behind it (11.5 to 25 m), with 30 m entry and exit tapers that join the track edge;
- the paddock behind the lane (to 49 m), where the pit building stands.

The lane runs from at most 110 m before the line to at most 50 m after it (93 m before to 50 m after on the current track). Everything between the track edge and the outer edge of the lane, tapers included, drives as road. The terrain under the paddock, and under a 37 m strip on the other side of the straight for the grandstands, is flattened to the road height (`pad_weight` in `elevation.rs`, faded out over 16 m), so the collision surface, the drawn grass and the buildings agree. The pit lane is drawn by `TrackSurfaces._build_pit_lane` with the road shader (the same asphalt, a fast-lane line and garage box lines). `pit_lane_is_paved_and_the_paddock_is_flat` in `sim/core/tests/surfaces.rs` checks it. There are no pit stops; the lane is scenery that can be driven.

**Artificial turf.** The 1.5 m strip behind the curbs is dark, desaturated blue-green artificial turf (`terrain.gdshader`): fibre detail, normal and roughness from ambientCG Carpet 010 with its printed stripes removed by `tools/env/pack_surfaces.gd`, rubber infill specks, flattened and scuffed patches where cars cut across (more in corners), dirt along the curb edge, a slight sheen and a clean seam against the natural grass. Tarmac run-off is painted in faded, worn red and white.

# Trackside furniture

`TrackFurniture` (`game/scripts/world/furniture/track_furniture.gd`) places the barriers, signs and buildings from the track geometry when `RaceTrack` is built, so a new track gets them too. The models are the phase 3 set in `game/env/hd/` (catalogue in `art/env/ASSETS.md`); `FurnitureCatalog` holds their collision boxes, tile lengths and depths.

**Barrier line.** For each side of each track point a minimum distance is worked out: the track edge (plus the curb where there is one) and 3 m of verge; behind the gravel (1.5 m gap + 18 m + 1.5 m) on the outside of fast corners; 1.5 m beyond the 10 m tarmac run-off on the outside of slow corners; outside the pit lane on the pit side. The preferred distance is 14 m from the centre line, or the minimum where that is larger, except along the main straight away from the pits, where the wall stands 2.5 m from the edge. That profile is widened by its own maximum over 40 m either way and then averaged over the same window, which can only move the line outward, so it ramps out smoothly before every run-off area instead of cutting into it. Each point is then checked against every other stretch of the track: a barrier may not come within that stretch's own minimum distance plus 1 m (for example inside a hairpin), nor leave the landscape. Where it would, the line is pulled in as far as the point's own minimum allows, the cut is smoothed, and if no position works the barrier has a gap there.

**What goes where.**

| Kind | Where |
| --- | --- |
| Concrete wall with catch fence | the main straight on the side away from the pits, both ends of the pit wall, and in front of the grandstands |
| Pit wall (84 m, with fence and timing stands) | in front of the pit lane, centred on it |
| Plain concrete barrier | the outer edge of the pit lane and its tapers where the pit building does not close it off |
| Tyre wall | behind the gravel on the outside of fast corners and at the end of tarmac run-off; 40% of runs are the red-and-white painted version |
| Armco | everywhere else, with start and end terminals where a run ends at a gap |

Pieces are 4 m tiles laid along the line (stretched by up to a few per cent so a run fits exactly), with the weathering variants mixed at random from a fixed seed. Each piece follows the ground: posts stay vertical and the rails follow the slope, and the piece is lowered until no corner of its footprint floats. Weed tufts are added at the foot of barriers on grass.

**Other furniture.**

- Start gantry over the start line (legs 8 m either side of the centre line), pit building behind the pit lane, two grandstands behind the wall on the other side, flag poles beside them and at the pit exit, and floodlight towers behind the buildings.
- Braking boards at 300, 200 and 100 m before every corner where the AI speed plan drops by at least 35 km/h, measured to the start of the corner (where the curvature begins), placed on the outside of the corner in front of the barrier, and only where the straight before it is long enough. On the current track that is turn 1.
- Corner numbers on the outside of each corner of the speed plan, 16 m before it starts.
- Sponsor boards in groups of three behind the barrier along straight stretches.
- Marshal posts about every 190 m, behind the barrier on the outside of the nearest corner, and further floodlights about every 240 m, alternating sides.
- No piece may stand on the road: anything whose footprint comes within 0.5 m of the track edge is dropped with a warning.

**Collision.** Barriers, the pit wall, buildings, the gantry legs, floodlights, marshal posts and flag poles get box collision from the `_col` proxies (one static body on its own layer, `Car.WALL_LAYER`, friction 0.3). The wheels only raycast the ground layer, so a car slides along a wall instead of climbing it. The boxes come from the committed catalogue, so the physics is the same with or without the high-resolution models. Boards have no collision. The native AI tuner does not simulate walls; in a race a car pinned against one is rescued by the existing stuck detection.

**Drawing.** Repeated pieces are drawn as one MultiMesh per model and 40 m cell, one per detail level, switched by visibility ranges (barriers 70/180/700 m, boards 55/140/420 m, props 90/260/1600 m, buildings 180/520/4000 m). Detail level 0 casts shadows; level 1 only for tyre walls, concrete and buildings; level 2 only for buildings and floodlights. The models use `furniture.gdshader`, which applies the baked vertex AO and a world-space grime mask; the catch fence is alpha blended (alpha to coverage loses the mesh without MSAA and alpha hash is noisy). Start lights, the marshal panels and the flags are separate instances: the five start-light columns light one by one with the race countdown (`RaceDirector.start_lights()`, shared with the HUD), marshal panels turn from green to yellow while a car is off the track within 110 m, floodlights are lit in the golden-hour preset, and the flags wave in a vertex shader driven by their wave weights. Without `game/env/hd/` the same layout is drawn as plain boxes. `FURNITURE=0` leaves the furniture out (for comparisons), `FURNITURE_HD=0` forces the boxes.
