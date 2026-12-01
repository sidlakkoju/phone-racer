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
| Road | within 6.5 m of the centre line, tarmac run-off, and anywhere outside the landscape | 1.0 | road noise |
| Curb | 6.5 to 7.9 m on corners (`curbed`) | 0.92 | curb rumble and haptics at the ridge rate |
| Grass | everything else on the landscape, including the astroturf strips behind the curbs | 0.62 | grass rumble |
| Gravel | gravel traps on the outside of the fast corners | 0.5, plus a drag of 0.45 of the wheel load against the sliding direction | gravel crunch, a rough irregular haptic buzz |

**Run-off zones.** Corners are found from the curvature (more than 1/400 per metre, turning more than 15°). Corners whose tightest radius is at least 25 m are fast: their outside gets a gravel trap from 1.5 m behind the curb (grass in between, drawn as astroturf) out to 18 m, from 16 m before the corner to 50 m after it. The slower corners (the hairpins) get 10 m of tarmac run-off on the outside instead, painted in stripes; it drives as road. On the current track the gravel traps are the long left-hander after the start and the right-hander in the middle of the lap.

**Drawing.** The road is one mesh whose UVs are the distance along the track and the lateral offset, so the road shader (`scripts/world/road.gdshader`) paints the edge lines, the finish line, the grid boxes, repair patches and seams, and the rubber laid down along the AI racing line (darker and smoother, heavier in braking zones and corner exits), marbles off line in corners and skid marks in braking zones, all from a small per-point data texture (`TrackSurfaces.set_line`). The landscape shader (`scripts/world/terrain.gdshader`) reads a 0.5 m surface field from `Track::surface_field` (lateral offset, track position, gravel and run-off masks, built by the same rules as the physics), so the gravel and run-off it draws are exactly where the car feels them. Curbs are a separate raised mesh (up to 3.4 cm with 0.5 m ridges; the height is visual, the physics surface stays flat). Live tyre marks from every car are one batched MultiMesh of fading quads (`scripts/world/tyre_marks.gd`).
