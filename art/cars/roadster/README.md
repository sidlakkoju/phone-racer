# Roadster model source

Blender source for the Roadster (Rocket trim) that ships as `game/cars/roadster/roadster.glb`.

The car is **built by the scripts in `scripts/`, not edited by hand**. `roadster.blend` holds the last build plus the studio lights and reference cameras. Any hand edit to a mesh is lost on the next rebuild, so change the script that makes the part.

## Rebuild and export

Needs Blender 5.3. From this folder (on macOS the binary is `/Applications/Blender.app/Contents/MacOS/Blender`):

```bash
blender -b roadster.blend --python-expr "
import sys, os, bpy
sys.path.insert(0, os.path.join(os.path.dirname(bpy.data.filepath), 'scripts'))
import rd_tools
rd_tools.rebuild()
print(len(bpy.data.collections['car'].objects), 'objects')
"
```

That rebuilds in memory and saves nothing. The current build exports 98 nodes and 335,717 triangles, including both passenger options.

The build runs in this order, and the order matters: body, wheels, nose, tail, floor and drive unit, **then** the cabin (it ray-casts the finished shell to fit its trim), then tanks and thrusters, then hinges, then the scale step.

### Scale

The scripts work in design units, in which the wheelbase is 2.8986. The last build step, `rd_scale.apply()`, scales the whole car by 2.825 / 2.8986 = 0.9746 about the ground origin, so the built and exported car has the real 2,825 mm wheelbase. Every number in a script is in design units; every number in this README, in the GLB and in the game is in metres at real scale. `rd_scale.numbers()` prints the dimensions the game's tuning needs.

In a live Blender session with `roadster.blend` open, run the same three setup lines once, then `rd_tools.install()` to get these as plain names:

| Call | What it does |
| --- | --- |
| `rebuild()` | Reloads every script except `rd_tools.py` itself and rebuilds the `car` collection |
| `shots(names, tag)` | Renders the named views to `renders/wip/<tag>_<name>.jpg` |
| `wb(names, tag)` | Same views in the Workbench solid look |
| `pose(door=1, wing=1, ...)` | Opens moving parts, 0 to 1. Keys: `door`, `trunk`, `wing`, `flap_front`, `headlight`, `bargeboard`, `skirt`, `skirt_end` (overrides the two ends), `all` (`all` leaves the skirts alone). `wing_state="open"`, `"low_drag"` or `"air_brake"` picks which wing position `wing=1` means |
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
| `rd_cabin.py` | Seats, dash, yoke, screen, door cards, and the tub: floor, tunnel, pillars, headliner, roof spine, camera housing, bulkhead, glass partition, trunk liner, and the dark surrounds of the fixed glass |
| `rd_interior.py` | Both tanks with their mounts and valves, down and yaw thrusters, plumbing |
| `rd_scale.py` | The real-scale step and the tuning numbers |
| `rd_details.py` | Shared helpers: thruster bells, cut-outs |
| `rd_common.py`, `rd_mats.py` | Materials. `rd_mats.py` holds the tuned values |
| `rd_finish.py` | Maps close-up materials and bakes contact shading before export |
| `rd_textures.py` | Generates fabric, winding, insignia and tyre maps offline |
| `rd_preview.py`, `rd_tools.py` | Studio, cameras, renders, the helpers above |
| `rd_cam.py`, `fit/`, `blueprint/` | Cameras matched to the reference photos, photo overlays and side readings. The build reads `blueprint/rail_side.json` |
| `rd_split.py` | Creates the hinge empties and parents parts to them |

Axes in Blender: +Y forward, Z up, origin on the ground at the centreline.

## What the game depends on

The game finds parts by node name and reads their custom properties, so keep these stable. Tell whoever owns the game code before any export that changes them.

- Wheels `wheel_fl/fr/rl/rr`, origins at the wheel centres. Discs `disc_*` and calipers `caliper_*` are separate.
- Trims: `copv_cabin` has `trim = "rocket"`, `seat_r` has `trim = "thrust"`. Only one shows at a time.
- **The glass objects hold only glass.** `glass`, `glass_door_l/r` and `glass_trunk` have no opaque surface, because the game hides a glass mesh in the cockpit view only when every one of its surfaces is transparent. `split_windshield()` in `rd_mats.py` turns any stray face in `glass` back into glass.
- `fan_1..4` with `spin_axis_blender`, `thruster_*` with `exhaust_axis_godot`.
- **Every nozzle is fixed.** None of `thruster_down_*`, `thruster_yaw_*` or `thruster_rear_*` carries `deploy_m`, `deploy_axis` or a hinge, and nothing should move them. See "Thrusters" below.
- The driver eye is (-0.4093, -0.4847, 0.968) in the model. After axis conversion and the model offset, the game uses (-0.4093, 0.968, 0.414).
- The `screen` mesh uses `screen_ui` only on the centre panel. Keep the name and UV layout when re-exporting.
- **Every face is drawn from one side.** The game culls back faces, so interior trim must face the cabin. See "What the driver's camera sees" below.

### Wheel profile

Each wheel has six pairs of machined spoke edges framing the white aero panels. In radial section the outer ridge stays on one plane about 7 mm inside the rim lip. The inner face descends with the panel, from a gap of about 2 mm near the lip to 53 mm near the hub. These depths are visual estimates from the oblique photographs. Keep the centre cap and logo inside the lip. Each wheel has its own contact shading so the shadows inside the wedges rotate with it.

### Cabin materials and instruments

The maps in `textures/` are checked in. To change the carbon weave, fabric, pressure vessel, insignia or tyre artwork, run `uv run scripts/rd_textures.py` from this folder before the Blender rebuild. The generator uses the game fonts. Blender resolves the images relative to the saved blend. Run a Godot import after export and include the extracted textures and import files with the GLB.

`rd_finish.contacts()` bakes short-range shading as vertex colours. Each moving panel, the steering yoke and each trim option get their own occlusion pass so removing a part leaves no shadow on its neighbours. The inward-facing tinted layer in `interior` keeps the glass roof visible from the cockpit when the exterior glass is hidden.

`game/scripts/car/roadster_display.gd` draws the instrument texture at 30 Hz while the cockpit is active. The centre panel uses the full 1024 × 640 image, including speed and lap time. The small red light near the console runs only in the night cockpit. Leaving the seat restores the parked image and releases the viewport and light. To update the parked image, save `car._model._instruments.get_texture().get_image()` as `textures/screen_ui.png` after a rendered cockpit frame at rest and rebuild.

The Rocket pressure vessel fills the space beside the centre tunnel. Its 96-sided shell encloses about 400 L at game scale, measured between the two end rings. That is an exterior volume estimate for the artwork. The installation and identification plate are interpretations based on the photographed rear tank.

### Moving parts

Positions are metres at real scale, in Blender axes (+Y forward, Z up). An axis is the node's own local axis. Angles are full travel from the closed pose.

| Node | Pivot | Axis | Travel | In-game behaviour |
| --- | --- | --- | --- | --- |
| `door_hinge_l/r` | (∓0.838, 0.860, 0.840) | Y | -66° | Door release; the doors swing up and out |
| `trunk_hinge` | (0, -1.871, 0.973) | X | 48° | Hatch release |
| `headlight_hinge_l/r` | (∓0.619, 2.235, 0.473) | Y | ∓14° | Headlights on: each cover drops at its rear edge to show the LED row. `light_bar_front` is the running light and stays visible |
| `flap_front_hinge` | (0, 1.744, 0.707) | X | -26° | Rear edge rises about 63 mm for high downforce and braking |
| `bargeboard_hinge_l/r` | (∓0.980, 0.994, 0.444) | Z | ∓12° | Rear edges swing out under fixed side repeaters |
| `wing_link_front` | (0, -2.095, 0.854) | X | see below | Centre link on each side |
| `wing_link_rear` | (0, -2.146, 0.854) | X | see below | Fork on each side |
| `wing_carrier` | (0, -1.904, 0.871) | X | opposite the links | Keeps both upper bearings level |
| `wing_pivot` | (0, -1.930, 0.911) | X | see below | Pitches both wing elements and their mounting pads |
| `skirt_front/rear/side_l/side_r` | slides | Blender -Z | up to 0.1072 m | Each rubber edge stops just above the road |
| `fan_1..4` | spins | `spin_axis_blender` | continuous | Fan-car mode |
| `steering_wheel` | (-0.409, 0.185, 0.692) | the column: its thinnest bounding-box axis | `lock_to_lock_deg` 180 | Steer by wire: 90° each way. The origin is the column centre. It rests tilted 8° back, square to the column |
| `wheel_*` | wheel centre | axle | continuous | |

### Aero reference and calibration

[Top Gear’s rear wing demonstration](https://www.youtube.com/watch?v=JdkIOhFmbKI&t=1848s) shows the low and high positions, slotted underside and end plates. The [explanation of the linkage](https://www.youtube.com/watch?v=JdkIOhFmbKI&t=1892s) identifies a four-bar on each side. The model approximates the hidden geometry with equal parallel links and a level carrier. The fork folds around the centre link in a recessed guide. `wing_carrier` is parented to the forward link and counter-rotates by the same angle. The rear pins stay on the fork throughout travel. The pitch eases in after 46% of the lift command so the wing clears the deck.

The following values describe the game model. Travel is the change in position of the pitch bearing from rest. Pitch is relative to the stowed skin, which slopes down towards the tail.

| Setting | Link rotation | Pitch | Rise | Rearward |
| --- | ---: | ---: | ---: | ---: |
| Stowed | 0° | 0° | 0 mm | 0 mm |
| Low drag | 134.72° | -5° | 106 mm | 338 mm |
| High downforce | 113.72° | -26° | 150 mm | 284 mm |
| Air brake | 102.72° | -72° | 165 mm | 250 mm |

[The floor and fan discussion](https://www.youtube.com/watch?v=JdkIOhFmbKI&t=1081s) describes all four seals down at low speed. The front and rear lift at speed while the sides stay down. Automatic mode raises the ends above 90 km/h and lowers them below 72 km/h. Each shoe uses the four tyre contact heights to estimate the highest point under its footprint. Manual fan on lowers all four, and off retracts them. `pose(skirt=1, skirt_end=0)` previews the high-speed floor in Blender. The thresholds, travel, blade count and fan speeds are estimates. The animation reads existing suspension contacts and leaves fan force and handling tuning alone.

[The front walkaround](https://www.youtube.com/watch?v=JdkIOhFmbKI&t=1768s) and [Track Mode sequence](https://www.youtube.com/watch?v=6UTxB7GaQyI&t=12s) show the fender panels and hood outlet. The Rocket fairings move with their painted panels, an inference from the mount location. The nozzles stay on the chassis. The footage does not establish independent motion of the fender crests, lower intake or splitter. These stay fixed. The triangular headlamp covers follow the lights.

Run `blender --factory-startup -b roadster.blend --python-exit-code 1 --python scripts/check_motion.py` after saving a rebuild. This samples selected hard-part clearances at 21 steps, including each wing mode and one blade pitch. It excludes overlapping trim and seals. The Godot actuator test checks the exported linkage in motion, fan axes, seal heights and automatic state changes.

### Pillars around the front quarter glass

Each side has a fixed triangle of quarter glass between the windscreen and the door glass, with a pillar on each side of it, as in Tesla's interior press image:

- A slim diagonal pillar at the windscreen's side edge, from the header corner down to the dash top. It is the front of the cant rail trim, narrowed ahead of `A_SLIM_Y`.
- A thick pillar at the leading edge of the door glass (`door_pillar()` in `rd_cabin.py`), from the belt line up into the cant rail. It is part of `interior` and stays put when the door opens. It is found from the door glass itself, so it follows the seam if the body changes.

The two meet at the header corner, so the quarter glass shows as a triangle that is widest at the dash.

### What the driver's camera sees

The game draws one side of every face and hides the glass objects in the cockpit view. From the driver's seat the body shell is therefore invisible, except where a painted face happens to point at the eye, and an open trim sheet that faces the shell is not there at all: the driver sees the track through it. An ordinary Blender render hides both faults. Three things in `rd_cabin.py` deal with this:

- `face_toward()` turns each open sheet of `interior` and of the door cards to face the cabin (or the trunk, behind the bulkhead). Blender's own normal recalculation cannot know which side of an open sheet is the cabin; it had the rear side panels, the footwell side panels, the trunk liner and the glass partition facing out.
- `glass_surrounds()` builds a dark band round every pane of the fixed glass and of the trunk lid's glass, 6 mm inside the glass: 3 cm in from the pane's edge and 6 cm out past it. It hides the painted edge of the body's opening, which otherwise shows as a bright line round each window. Along the foot of the windscreen the band is 12.5 cm deep, and along the foot of the quarter lights it hangs 11 cm down behind the ends of the dash. Under the roof spine the border ends 12 mm past the glass so it stays inside the lined pads. The bands are part of `interior` and `trunk`, never of a `glass…` object. Do not lean the band's outer edge into the car to shroud the opening: 2 cm of lean opened a gap behind the band and let far more paint and daylight through.
- The door liner (`frame()` in `build_door_card`) runs the whole length of the door and has a cap from its top edge out to the glass, over the door's painted top lip.

The same rule applies from outside when a part is open. Two things are closed solids for that reason:

- **Each door.** `door_fit()` cuts the card off 5 mm inside the door's outline and joins every free edge of the card and liner to the door's panel with a shut face, so door, card and liner are one closed body. The parts of the card that lay past the door's edges are jamb trim in `interior` and stay on the body when the door opens.
- **The trunk.** The glass partition is a pane with two faces, and `canopy()` is a fixed inner roof from the partition's top forward into the hoop, under the part of the trunk lid that reaches over the cabin. With the lid up the trunk is shut off from the cabin.

To check a change, render with back-face culling on and the glass hidden from the game's eye point, or cast rays from it and count the ones that reach paint or leave the car without passing glass. At the last check a quarter-degree sweep found 12 samples of paint and 20 of daylight, all slivers at the foot of the left A-pillar and at the rear hoop.

### Door cards

Measured off Tesla's interior animation (`reference/DOOR.md`). From the glass line down: a suede roll, a carbon strip the full length of the door, a dark band, the pocket with its light grey pad, and the dark lower door down to a carbon sill. There is no armrest, pull, handle or speaker on the card: the white armrest in the photos belongs to the seat.

The card is two things laid one on the other.

- **The dark card** is a plain loft along the door. It carries the sill, the carbon strip and the roll, and a dark band above the pocket that stands 1 cm proud (`CARD_D0..2`, `STRIP_Z`, `BAND_Y`).
- **The pad** is a soft, light grey cushion laid round the pocket's lip. Above the pocket it is a band that thins to a rim toward the rear. Ahead of the pocket it is a wide chevron with a raked front edge and a rounded tip. Below, it is a ledge that ends by the seat back. `POCKET` is the pocket's outline as corners (y, z, radius) and `PAD` is a list of points the pad's outer edge is drawn through as a smooth curve. To change the pad's shape, move those points.
- The pad is built as a strip along the lip: at each point of the lip a row of vertices runs out to the pad's edge. Its crown height follows its width (`PAD_H`), it rolls over toward its outer edge (`PAD_ROLL`) and the edge is sunk into the card (`PAD_SINK`). The pocket is simply the dark card showing inside the pad.
- The card stands off the innermost point of the door's inner face. That point is read finely and smoothed along the door. Read coarsely it jumps by millimetres between stations and every jump shows as a crease down the card.

The light:

- A thin bright line at the pocket's lip and a bloom that dies away over the pad. It runs along the top edge, round the bend, down the raked front, round the nose and back along the bottom edge. It is brightest and blooms widest at the front, fades toward the rear along the top, and is dimmer along the bottom (`GLOW_LINE`, `GLOW_BLOOM`, and `lamp()` in `build_door_card`).
- It is one material, `door_glow`, with two small ramp textures read by the same UV: `door_glow.png` is the emission (crimson to black) and `door_pad.png` is the base colour (dark red to grey). Each vertex of the pad picks its place on the ramps by how much light reaches it, so the shape of the light is in the mesh and the game needs no shader for it. The base colour ramp is what keeps the lit lip red rather than pink in daylight.
- Emission strength is 1.2. The game tonemaps with AgX, which turns a strong pure red pink, so a higher strength makes the light look flatter and paler, not brighter.
- `mat()` refreshes `door_glow` on every build (both ramps and the strength), because the material in the saved blend is reused rather than made again.
- Both cards hang on their door hinges and swing with the doors.
- The card ends 5 mm inside the door's front, rear and bottom edges and is closed to the door all round (`door_fit()`); see "What the driver's camera sees".

### Camera housing

There is no rear-view mirror. At the top centre of the windscreen is the driver-assist camera housing (`housing()` in `build_tub`, sizes in the `CAM_*` constants, photo notes in `reference/CABIN.md`):

- A gloss black wedge under the glass ahead of the header: 44 cm long, 13.5 cm deep at its cut-off rear end and running out to a chisel edge forward, 16 cm wide at the rear and 24 cm at the front, with bevelled sides.
- A flat dark plate on its rear end, 21 cm by 6 cm with a thin bright rim, set 2 cm toward the driver and turned 8° toward them.
- One neck from the plate up into the roof's centre pad.

It is part of `interior`. Tesla's renders do not settle whether the plate is a mirror or a cover; it is modelled as a dark gloss plate, which is right either way.

### Steering column and its slot in the dash

The column meets the dash through a narrow slot cut into the dash's rear edge, as on the show car (`reference/COLUMN.md` has the photo measurements). The column has no instrument hood. The black suede dash rolls up to a recessed defroster slot at the base of the windscreen. Keep this a single surface so the contact bake stays smooth. The air path at the front is concealed behind the carbon lip, with a thin red light guide and no exposed grilles. The centre screen is the only instrument display.

- The slot is a trapezoid that narrows as it goes in. Its inner end barely clears the column (13.5 cm against a 12 cm column) and it is about 28 cm wide at the dash edge and 16.5 cm deep. It is lopsided: the door-side wall runs nearly straight fore and aft, the centre-side wall flares. The inner corners are round and both walls sweep out into the dash edge. `notch_depth(x)` in `rd_cabin.py` is the outline and the `NOTCH_*` constants are its sizes.
- A carbon lip 1.5 cm wide lines it (`notch_lip()`). Inside it is plain black, with a floor just under the column that cannot be seen from any seat.
- The column runs 8° below level (`COL`), and the yoke stands square on it. From the hub forward it is a plain round drum with one seam, then a bare stretch (a core, angular plates and a slotted body on top), then a second cylinder with a seam ring that goes into the slot. A carbon blade runs under it to the dash's lower edge. Nothing on it moves; it is part of `dash`. There are no stalks: the controls are on the yoke.

### Thrusters

All ten are fixed to the car and never move, parked or firing. Positions are the node origins (the centre of the nozzle's exit), metres at real scale.

| Node | Position | Points | What it is |
| --- | --- | --- | --- |
| `thruster_down_fl/fr` | (∓0.966, 0.902, 0.164) | down | Rocket trim cold-gas thrusters. On the body side behind the front wheel. A collar, a beaded neck and a short bell hang below the body-colour bullet fairing (`thruster_fairing_fl/fr`), in the gap where the black sill panel stops (see below) |
| `thruster_down_rl/rr` | (∓0.746, -1.947, 0.199) | down | Same. The bell hangs below the rear blade on a pipe that passes through a port in it and ends inside a black riser (part of `plumbing`), which runs straight up through the carbon shelf into the body |
| `thruster_yaw_l/r` | (∓0.896, 1.813, 0.209) | outward | Yaw thrusters, flush in the body side ahead of the front wheel |
| `thruster_rear_1..4` | (∓0.361 and ∓0.120, -2.264, 0.504) | rearward | The four nozzles across the tail |

**The sill stops for the front nozzles.** The black sill panel is not notched around the front nozzle. It ends with a square, vertical face 45 mm behind the nozzle's centre (y = 0.857), just behind the collar, and from there to the wheel arch the side of the car is open from the white body's lower edge down to the ground. The nozzle hangs in that gap. This is how the real car is built (`reference/THRUSTER.md` has the measurements and the photos they came from).

- `front_gap()` in `rd_interior.py` cuts the gap out of `body` (the carbon panel) and `body_under` (the black shell behind it), then adds a black recess to `body_under`: the panel's end face, a shallow wall behind the collar, a shelf, and a deeper wall behind the bell. The recess is what stops the footwell showing through, so keep it if the gap moves.
- The upper wall is only about 23 mm in from the sill's face, because the footwell's kick panel is right behind it. The collar sinks into that wall; the bell hangs clear in front of the deeper wall.
- The nozzle is built by `thruster_stack()` in `rd_details.py`. Two thin bracket rods and a clip are part of the nozzle's own mesh. The node's origin and axis are unchanged.
- Only the outer half of the fairing is visible. The half inside the body is kept thin so that it stays out of the footwell (the cabin audit counts its paint if it does not).
- Not modelled: the thin low blade that runs forward under the gap on the real car and sweeps up ahead of the nozzle. In the photos it lies outboard of the nozzle, and our nozzle hangs further out than the sill's face, so a blade there would cut through the bell.

### Dimensions

From `rd_scale.numbers()` on the current build: wheelbase 2.825, track 1.6325 front and 1.6763 rear, wheel radius 0.3425 front and 0.3670 rear, tyre width 0.2875 front and 0.3509 rear, axle midpoint at y = -0.0707, body 4.637 long, 2.068 wide, 1.193 high.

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

- The T-top panels are not separate parts; the roof glass is one piece either side of the spine.
- The diagonal gussets at the windscreen corners were removed at the owner's request. The real car has them.
- The front fairing, nozzle and sill gap and the rear nozzle and riser follow the hangar photo (`to_Tesla-Roadster-Rocket-Nozzles_Max-Power_beffjezos.jpg`, measured in `reference/THRUSTER.md`) and Tesla's rear launch image. The low blade under the front gap is missing, and the front nozzle may sit further outboard than the real one. No photo of the cabin tank or the yaw thrusters exists; those are our design, built to fit the space.
- The yoke is about 28 cm behind the dash edge. The photos put the hub face 12 to 18 cm behind it. Moving it changes the driver's view, so it is left for the owner to decide.
- The door pad's rear end is an open section a few millimetres tall, hidden by the card behind it. Above the card's rear end the door's own dark inner face shows for about 7 cm.
- Front fender crease is softer than the real car.
- Side repeater lower panel has no step.
- Top Gear's car carries its pressure tank behind the seats under the rear hatch, with both seats in place. Ours has one tank there and one where the passenger seat would be (the `rocket` trim).
- The six-spoke wheel follows the press photos and the Petersen car. The **Aero Disc** option recreates the alternative wheel in the Rocket display photo. The diameter of the cover, paired bridges and recessed centre are estimated from the photo. The weave is a material approximation. Rebuild the option from the repo root after import with `PHONE_RACER_PORT=0 godot --headless --path game --script ../art/cars/roadster/scripts/build_rims.gd -- disc`.
- Godot generates mesh LODs on import. The source has no separate low-detail cabin.

More references: the [evo gallery](https://www.evo.co.uk/tesla/roadster/20363/new-tesla-roadster-in-pictures) and [Petersen photos](https://supercarblondie.com/new-tesla-roadster-spotted-up-close-and-personal/) for the wheels and exterior, and [MotorTrend's driver view](https://www.youtube.com/watch?v=y7oKy09ALfM) for the yoke.

## Working on it with others

`roadster.blend` is binary and cannot be merged. Keep script changes small and on your own branch, rebuild from the merged scripts if two branches touched the car, and re-save the blend from that rebuild.
