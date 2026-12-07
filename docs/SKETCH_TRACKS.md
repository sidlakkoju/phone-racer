# Drawn tracks (prototype)

The player draws a rough loop; the game turns it into a drivable circuit with elevation, kerbs, run-off, furniture, a racing line and a tuned AI. Where the drawing crosses itself, one road goes over the other on a bridge or through a tunnel, chosen at random per crossing.

This is a feasibility prototype on `claude/sketch-track`. The track pipeline was already driven entirely by control points, so most of the work is turning a drawing into good control points and teaching the ground, physics and AI about two roads at one place.

## Verdict

Feasible. Everything except the structure models and the phone UI works end to end in the prototype:

| Step | Result on the test drawings | Time |
| --- | --- | --- |
| Clean the drawing into a circuit | 6 synthetic strokes (oval, figure eight, shallow eight, trefoil with 3 crossings, scribble with a pen loop and touching hairpin arms, unclosed stroke) meet the rules below; the tightest corner comes out at 15–16 m against the 18 m target | 1–60 ms |
| Elevation with grade separation | every crossing 6.8 m road to road; grade ≤ 11%, crests ≤ 0.35 g, compressions ≤ 0.9 g still hold | 1–2.5 s |
| Ground, deck and wheels | a ray from above lands on the deck, from under it on the lower road (both within 1 cm) | part of the build |
| Racing line (GDScript solver) | builds as on the built-in track | < 1 s |
| AI tuning (`racer_tune`, 22 threads) | figure eight: 30 of 30 verification laps clean, levels calibrated | 200 s |
| AI in the game | untuned: 66.6, 76.3, 68.2 s laps, 6 offs, 5 spins, 2 resets. Tuned: 53.97, 53.50, 53.50 s, clean. A 6-car Alien race: 0 contacts, 0 resets, 0 wall hits | |

## Cleaning a drawing (`sim/core/src/sketch.rs`)

`clean_sketch(stroke, params)` takes points in any units (screen pixels) and returns control points for `Track::new`, centred on x = 0 and starting at z = 0. In order:

1. Close the loop, scale it to the target length (default 2.4 km; the built-in circuit is 1.55 km) and resample every 5 m.
2. Cut out loops shorter than 260 m: a pen wobble, not a crossing.
3. Smooth away hand jitter (Gaussian, σ about 17 m).
4. Find the stretch that best makes a start/finish straight (300 m, or down to 165 m if the drawing has nothing straighter) and lay it straight. It stays away from crossings. If nothing is close to straight, the drawing is kept as drawn, and the circuit has no pit lane.
5. Relax the shape, at most 800 iterations:
   - smooth locally where a corner is tighter than 18 m radius;
   - push apart parts of the track that come within 37.8 m (two road widths, kerbs, verges and room for barriers) without crossing;
   - twist both roads at a crossing shallower than 40° until it is at least 40°, so the structure's span stays reasonable;
   - restore the length every 10 iterations.
6. Start the lap so the line sits on the straight, then resample control points every 16 m.

`audit` measures the result. `examples/sketch_report.rs` writes an SVG of each test drawing and its elevation profile; `tests/sketch.rs` checks the rules and the crossings.

## Crossings

`find_crossings` finds where the sampled track crosses itself. Each crossing gets a structure, bridge or tunnel at random (seeded). The elevation then decides which road goes over.

**One physical model for both.** The road on top always runs on a deck: the triangles in `Track::deck`, which `Track::ground_ray` raycasts alongside the terrain (the nearer hit wins) and which `collision_faces` gives to Jolt. The terrain ignores the over road along the deck span (`Terrain::build` takes a skip mask), so the ground follows the road underneath. A bridge and a tunnel differ only in their walls and looks. This keeps the terrain a heightfield and keeps the wheels, the AI tuner and the game on one surface model.

**Elevation (`separate` in `elevation.rs`).** For every candidate landscape, after the normal shaping:

- The road whose landscape is higher goes over, so the earthworks stay small.
- The over road gets a Gaussian hump and the under road a dip. Each is wide enough for the crest, compression and gradient rules at the speed the car arrives, and the depth is split so both need about the same length.
- The rules are then re-enforced by local smoothing only. The global rescale `shape_profile` uses would flatten the separation away.
- This repeats until both roads clear by `CLEARANCE` (6.5 m: 5.2 m headroom under a 1.3 m deck). Candidates are scored with a penalty for earthworks and any missing clearance.
- The level start/finish zone gives way within 140 m of a crossing.

**Finding your own road.** `Track::nearest` and `RaceTrack.nearest` add a vertical penalty when a track has crossings, so a car on the bridge never snaps to the road underneath. The built-in track keeps the old 2D search.

**Drawing on the right road.** `NativeTrack.layered_heights_at` returns the first surface below a point given with a rough height. The road and kerb meshes use it, so the road on top is drawn on the deck.

**Furniture.** The barrier placer already refuses to put a barrier within another stretch's clearance, so it leaves a gap at each crossing. The structure supplies the parapets and walls there.

## What the built-in circuit keeps

Every new path is taken only when a track has crossings or was drawn. `cargo test` gives the same results as `main` (`line_parity` already fails on `main`). The garage, rewind and menu tests pass, and the elevation report for the built-in track is identical.

## Trying it

- **Desktop drawing:** `godot --path game res://scenes/sketch_pad.tscn`. Drag to draw, Enter to drive, 1/2/3 for 1.6/2.4/3.4 km.
- **From a file:** `SKETCH_TRACK=stroke.json` (a JSON array of `[x, y]`) builds that drawing in place of the circuit, in the game or any test.
- **Tuning the AI for it:** `SKETCH=stroke.json WORK=… INSTALL=0 racer_tune pipeline`, then `TRACK_TUNE=…/track_tune.tres` loads the tune in the game.

## What the prototype leaves out

- **Bridge and tunnel models.** `game/scripts/world/track_structures.gd` is a concrete-box blockout with the right clearance and collision. See the brief below.
- **Phone drawing.** Proposed: a full-screen SwiftUI `Canvas` with a `DragGesture`. The stroke goes to the game as a new `sketch` command of int16 points, chunked to stay under 1.2 KB per packet (about 280 points each) with a sequence number and a final chunk flag. Old games ignore the unknown command, and old phones never send it, so it stays compatible both ways. The game answers with the cleaned outline, so the phone can show it.
- **Menu and saving.** The sketch pad is its own scene. A real version needs a "Draw a track" entry in the front end, saved tracks (`user://tracks/<hash>.json`) in `TrackCatalog`, and a per-track AI tune cache keyed by `layout_hash()` and car, like the background tuner's cache.
- **Tuning on creation.** An untuned AI is slow and spins. The simplest product: build the track (about 3 s), let the player drive at once, run the existing background tuner (`ai_tuner.gd`, about 3 minutes, paused while racing), and offer races once it finishes. A shorter "quick" pipeline could make that about a minute.
- **Visual gaps at crossings.** The terrain cliff shows beside the bridge abutments; grass under the deck is lowered as if under a road; the terrain shader's surface field near a crossing can pick the wrong road; no lights inside tunnels; no tunnel reverb in the audio.
- **Pit lane.** Only drawings with a straight of at least 100 m get one. The figure eight's pit building was dropped as overlapping a road.

## Brief for the structure designer

What the bridge and tunnel models must fit (numbers from `track.rs`, `elevation.rs` and `track_structures.gd`):

- **Deck:** the over road's driving surface, from `Track::deck`. Half-width `DECK_HALF` = 8.9 m (6.5 m road, 1.4 m kerb, 1 m to the parapet). Banked up to 4.5° and possibly on a gentle crest. The structure sits under it; do not put anything on top of it but parapets.
- **Span:** the over road is on the deck for ±`span` track points (2 m each) around the crossing. That is about ±(13.9 / sin θ + 6) m, θ = crossing angle, 40–90°. Expect skewed spans.
- **Clearance:** road to road at least 6.5 m. The deck plus its structure must stay within 1.3 m below the over road (1.9 m for a tunnel roof).
- **Under road corridor:** keep ±13.9 m from its centre line clear for a bridge (road, kerbs, verges). Tunnel walls stand at ±9.9 m.
- **Collision:** parapets and walls as boxes on `Car.WALL_LAYER` (friction 0.3). The wheels raycast only the ground layer, so walls never act as ground.
- **Ends:** the ground falls from the embankment to the lower road at the span ends. A bridge needs abutments and wing walls there; a tunnel needs portals and retaining walls. The barrier lines stop short of the crossing; parapets should meet them.
- **Variety:** both kinds, picked at random per crossing (`Crossing::kind`); a track can have several of each.
- **Conventions:** models built in Blender from `art/env/scripts/`, `furniture.gdshader` materials, MultiMesh and visibility ranges as in [TRACKS.md](TRACKS.md), and images from the game (sunny, golden, night) in the PR.
