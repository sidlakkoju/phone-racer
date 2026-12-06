# Roadster model source

Blender source for the Roadster (Rocket trim) that ships as `game/cars/roadster/roadster.glb`.

The car is **built by the scripts in `scripts/`, not edited by hand**. `roadster.blend` holds the last build plus the studio lights and reference cameras. Any hand edit to a mesh is lost on the next rebuild, so change the script that makes the part.

## Rebuild and export

Needs Blender 5.3. From this folder:

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b roadster.blend --python-expr "
import sys, os, bpy
sys.path.insert(0, os.path.join(os.path.dirname(bpy.data.filepath), 'scripts'))
import rd_tools
rd_tools.rebuild()
print(len(bpy.data.collections['car'].objects), 'objects')
"
```

That rebuilds in memory and saves nothing. A good build has 93 objects and about 157,000 triangles.

In a live Blender session with `roadster.blend` open, run the same three setup lines once, then `rd_tools.install()` to get these as plain names:

| Call | What it does |
| --- | --- |
| `rebuild()` | Reloads every script and rebuilds the `car` collection |
| `shots(names, tag)` | Renders the named views to `renders/wip/<tag>_<name>.jpg` |
| `wb(names, tag)` | Same views in the Workbench solid look |
| `pose(door=1, wing=1, ...)` | Opens moving parts, 0 to 1. Keys: `door`, `trunk`, `wing`, `flap_front`, `headlight`, `bargeboard`, `all` |
| `trim(rocket=True)` | Shows the cabin tank (Rocket) or the second seat |
| `view(name, loc, tgt, lens, res)` | Saves a camera view to `scripts/views.json` |
| `export()` | Writes the GLB into `game/cars/roadster/` and saves the blend |

Paths are relative to this folder, so a git worktree exports into its own `game/` folder.

## Where things are made

| Script | Makes |
| --- | --- |
| `rd_lines.py` | Feature lines of the body, station by station. Start here for any shape change |
| `rd_body2.py` | Body panels between those lines, shut lines, panel thickness, shading normals |
| `rd_ends.py` | Nose, headlights, side repeaters, wing, wing arms, hinges for every moving part |
| `rd_rear.py` | Tail, diffuser, rear lights, fans, rear thrusters |
| `rd_under.py` | Floor, skirts, battery pack, drive unit |
| `rd_wheels.py` | Wheels, tyres, brakes |
| `rd_cabin.py` | Seats, dash, yoke, screen, door cards |
| `rd_interior.py` | Down and yaw thrusters, tanks, plumbing |
| `rd_details.py` | Shared helpers: thruster bells, cut-outs |
| `rd_common.py`, `rd_mats.py` | Materials. `rd_mats.py` holds the tuned values |
| `rd_preview.py`, `rd_tools.py` | Studio, cameras, renders, the helpers above |
| `rd_cam.py`, `fit/`, `blueprint/` | Camera calibration against reference photos |
| `rd_body.py`, `rd_split.py` | Earlier body and panel-split code, still imported by `run_all.py` |

Axes in Blender: +Y forward, Z up, origin on the ground at the centreline.

## What the game depends on

The game finds parts by node name and reads their custom properties, so keep these stable. Tell whoever owns the game code after any export that changes them.

- Wheels `wheel_fl/fr/rl/rr`, origins at the wheel centres. Discs `disc_*` and calipers `caliper_*` are separate.
- Hinge empties with `open_axis` (local axis) and `open_deg` (full travel): `door_hinge_l/r`, `trunk_hinge`, `flap_front_hinge`, `headlight_hinge_l/r`, `wing_pivot` (also `raise_m`), `wing_arm_hinge_l/r` and `bargeboard_hinge_l/r` (both have `deploys_with`).
- `skirt_*` with `deploy_m`, `fan_1..4` with `spin_axis_blender`, `thruster_*` with `exhaust_axis_godot`.
- Trims: `copv_cabin` has `trim = "rocket"`, `seat_r` has `trim = "thrust"`. Only one shows at a time.
- Driver eye point: (-0.42, -0.47, 1.02).

## The bar

Set by the project owner:

- Photoreal and accurate to the real car. Proportions come from reference photos, never from eyeballing.
- It must read as solid. Feature lines are straight runs between a few hard corners. A crease is either crisp or fully smooth. Panels have gaps and thickness. Judge this in Blender's solid viewport as well as in lit renders.
- The roofline in side view is one arch. It was tried as three straight runs and rejected.
- Shape first, then details, then materials.
- Compare a render with a photo from the same angle before showing anything. A separate reviewer scoring renders against photos is useful, but a reviewer's finding alone is not a reason to reshape a part the owner has not complained about.
- If a part is rejected twice, stop and build it alone as a study model with your reading of each face written down.

## Not in git

`reference/` (photos of the real car) and `renders/` are ignored. The reference photos are other people's work and stay on the machine they were collected on. Without them you can still rebuild, render and export; you cannot run `fit/` or compare against photos until you gather your own.

## Open items

- Front fender crease is softer than the real car.
- Small slivers at the tail corners when the wing is raised.
- Side repeater lower panel has no step.
- Seats are softer than the real ones; no seat belts; headliner is partial.
- Wheel blade twist direction is unverified from the rear three-quarter.
- No LODs.

## Working on it with others

`roadster.blend` is binary and cannot be merged. Keep script changes small and on your own branch, rebuild from the merged scripts if two branches touched the car, and re-save the blend from that rebuild.
