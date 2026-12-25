# Phase 3 trackside furniture: asset catalogue

`art/env/scripts/gen_catalogue.py` regenerates the `## Family:` sections from the build statistics and leaves everything above them alone. Rebuild everything with:

```
python art/env/scripts/texgen.py            (needs numpy and Pillow)
blender -b --factory-startup --python-exit-code 1 -P art/env/scripts/build_barriers.py
blender -b --factory-startup --python-exit-code 1 -P art/env/scripts/build_signage.py
blender -b --factory-startup --python-exit-code 1 -P art/env/scripts/build_buildings.py
blender -b --factory-startup --python-exit-code 1 -P art/env/scripts/build_venues.py
python art/env/scripts/texgen_structures.py (needs numpy and Pillow)
blender -b --factory-startup --python-exit-code 1 -P art/env/scripts/build_structures.py
```

A family whose statistics (`art/env/source/stats/<family>.json`, git-ignored) are missing keeps the section it already has in this file. Barriers, signage and buildings also render check images to `art/env/renders/` once the `.blend` is saved; without the sky and ground files listed in `CREDITS_ENV.md` they skip that.

## Conventions

- Units are metres. Blender is Z-up; GLBs are exported Y-up, so Blender +X stays +X, Blender +Z becomes Godot +Y and Blender -Y becomes Godot +Z.
- Every GLB holds `<asset>_lod0`, `<asset>_lod1`, `<asset>_lod2` and `<asset>_col` as separate objects sharing one origin, plus any special meshes listed below.
- `<asset>_col` is a box-only proxy with no material. Godot imports it as an ordinary visible MeshInstance3D, but no code reads it: the game's collision comes from the hand-copied `FurnitureCatalog.BOXES`. After changing a box, copy the `CATALOG` line that `build_buildings.py` and `build_venues.py` print into that table (`build_barriers.py` and `build_signage.py` print none).
- Barriers and boards that tile: origin at the start end on the ground, +X along the track, track-facing face on the local Blender Y=0 plane (Godot Z=0) with the body behind it (Blender +Y, Godot -Z).
- GLBs reference shared textures in `game/env/hd/textures/` by relative path, so each atlas is imported once and shared by every asset of the family.
- Materials: `env_barriers`, `env_fence`, `env_signage`, `env_buildings`, `env_emissive`, `start_light`, `lamp_lens`, `env_flag`, `env_glass`, `env_glass_room`, `env_glass_rail`, `env_contact`, `start_gantry_screen`.
- `start_light` and `lamp_lens` ship unlit. To light them, enable emission on the material (red for `start_light_1..5`, white for floodlight and grandstand lenses, any flag colour for `marshal_light_panel`).
- `flag_cloth` has a second UV set: U is 0 at the hoist and 1 at the fly end, V is 0 at the bottom, for weighting a vertex-shader wave.
- Baked ambient occlusion is stored in vertex colours (COLOR_0); `furniture.gdshaderinc` multiplies it into albedo.
- **Structures** (bridges and tunnels of drawn tracks, `build_structures.py`, assembled by `game/scripts/world/track_structures.gd`): a kit of 2 m modules. Walls, copings, parapets and girders run along +X with the visible face on Y=0 and their origin at the top of the face, and hang 12 m down so they can be sunk on any slope. A module is not placed rigidly: `RunBend` bends it between the joint frames at its two ends, so keep every vertex within 0..2 m along the run and expect the cross-section to be sheared at a mitre; deck pieces hang under the road surface; arch and lining rings have their origin on the crown. The three wall finishes use their own tiling textures (`env_struct_concrete`, `env_struct_stone`, `env_struct_brick`) mapped in metres, so sheared and stretched modules still line up. Their `_col` boxes are for reference only: `TrackStructures` builds its own wall boxes. Sources are CC0 ambientCG sets blended in `texgen_structures.py`.
- Barrier tiles are placed rigidly, chord by chord. `furniture.gdshaderinc` then trims each tile's two ends from its instance data (`TrackFurniture._trim_joints`): the end sections lean into the mitre plane shared with the next tile and drop to its height, so the backs of the tiles neither fan open nor overlap on a bend. Collision boxes stay square.
- Repeated barriers come in interchangeable variants (no suffix, `_b`, `_c`) with slightly shifted texture offsets; mix them at random along a run.
- `<asset>_grass` meshes are optional weed tufts at the base (material `env_grass`); hide them where the barrier stands on tarmac.
- `env_fence` is alpha-blended on purpose. In an in-engine test at 25 to 200 m an alpha-tested mesh turned solid or vanished in the mip chain; blending lets the wires average into a translucent veil. Alpha to coverage or alpha hash are alternatives if sorting is a problem.

## Solidity rules (asset pass v2)

- Godot's automatic mesh LODs are off for every furniture GLB: `envlib.write_import` writes `meshes/generate_lods=false` into `game/env/hd/<asset>.glb.import` on export (it patches an existing file or writes a stub). The hand-built `_lod0/1/2` meshes are the only detail levels. With the automatic ones on, the default tier (`mesh_lod_threshold` 1.0) decimated these meshes a second time: a tyre wall went from 5122 triangles to 70, the floodlight's far mesh lost its mast and the pit building's faces collapsed into each other.
- LOD0 hard edges are bevelled in `envlib.bevel_object` (`bevel=` in `Family.add`, 4 mm on Armco hardware up to 25 mm on the pit building, two segments on the large concrete pieces) and shaded with face-weighted normals, so edges carry a highlight instead of a one-pixel crease. Edges whose neighbouring face is narrower than 2.4 bevel widths are left alone, which keeps thin plates from collapsing. LOD1 and LOD2 are not bevelled; a bevel is below one pixel at their ranges.
- No single sheets with exposed edges: roofs and canopies are `MB.slab` (closed, 10 to 14 cm thick), sign faces are 30 mm boxes, sponsor hoardings are rigid 35 mm panels on a post frame, the tyre-wall belt is 24 mm with a chamfered top, Armco rails are 8 mm.
- LOD0 tubes have at least six sides (`MB(min_sides=6)`) and tyres sixteen.
- Far LODs keep the silhouette and widen what would fall below a pixel: fence posts and top rails, pit-wall posts, gantry truss chords and diagonals (`MB.truss` scales radii 1.5 and 2.4 times in LOD1 and LOD2), sign posts, flag poles, and the floodlight ladder (a single strip in LOD2). Parts that cannot hold a pixel and are not silhouette (fence cables, ladder rungs, safety hoops, lightning rod) are dropped instead.
- `blender -b art/env/<family>.blend -P art/env/scripts/check_coplanar.py` lists faces of one mesh that lie in the same plane, face the same way and overlap (z-fighting); `-- <object prefix>` limits it and `COPLANAR_MAX=n` lists more pairs. Barriers and signage are clean. The buildings report only joints between parts of the same material (truss nodes, rail ends).
- Vertex colours hold ambient occlusion only; texture detail is broad (normal maps at 20 to 60 % of their source strength).
- In-engine checks: `tests/env_shots.gd` has close-up spots for every family (`ONLY=close`, `ONLY=pit_garages`; `RES=2560x1440 WINDOWED=1` sets the window size), and `tests/flicker_probe.gd` holds the camera at six spots, moves it 0.6 mm between frames and reports how many pixels change by more than 0.1 in brightness, with a heat image per spot (`OUT=...`, `ONLY=...`, `GFX_AA=taa` to test a temporal mode). Filled areas in the heat image are z-fighting; thin lines are edge aliasing. Run both with `PHONE_RACER_PORT=0` while another copy of the game is open.

## Modern venue pass (v3)

The buildings family was rebuilt as a new, clean F1-style venue: white composite panels, anodised aluminium, mirror-tinted curtain-wall glass, dark steel accents, no weathering and no invented logos (functional text only: garage numbers, PIT LANE, RACE CONTROL).

- **Textures.** `texgen.build_buildings` is procedural apart from two faint CC0 concrete details (ambientCG Concrete031 and Concrete034, already credited). Regions of the 4096 atlas: `wall` (white composite, 2 x 1 m panels with a few per cent of tone variation), `cladding` (aluminium), `garage_wall` (mid grey), `glass`, `interior` (the dim room layer the glass shader shows behind the panes), `door` (roller shutter), `garage_1..20`, `text_control`, `text_pitlane`, `steel_white`, `steel_dark`, `seats`, `floor` (glossy epoxy), `roof`, `paving`, `precast`, and the swatches `red`, `green`, `blue`, `orange`, `galv`, `tyre`, `satin`, `quilt_red`, `quilt_blue`. The emissive atlas has three screen contents (`screen`, `screen_b`, `screen_c`) and `floor_glow`, a soft streak on floor-coloured albedo that fakes the light bars' reflection in the garage floor. `texgen.WEAR` (0.15) scales every streak, scuff, rust and base-grime term of the barrier and signage atlases.
- **Glass.** Glazing uses its own material `env_glass` (same atlas) drawn by `furniture_glass.gdshader`: neutral grey-green panes whose reflectivity rises towards grazing angles, with a room from the `interior` strip behind each 1 m pane: the strip holds 32 rooms, and each pane picks one at random (by pane and storey), with about 30 % unlit, brightness varied by 40 % either way and a warm or cool tint. `glass_rows` in the shader holds the atlas rows of `glass` and `interior`. `FurnitureMaterials.set_windows` raises the glow with the preset's lamp energy; at night about half the panes are lit warm. The control room uses `env_glass_room`, the same shader with every pane lit and 2.6 times the glow. Panes sit 12 cm behind the spandrel bands with reveals, and LOD0 has a mullion fin every 2 m.
- **Pit building.** 130 x 12.5 m: twenty 6 m garage bays, a terrace floor with a glass balustrade and a cantilevered glass floor above them, a roof canopy with a 0.7 m fascia on columns and tapered outriggers, plant rooms and HVAC on the rear roof, and a 10 m race control tower (five storeys and a control room with outward-leaning glass, 23.5 m). The constants are at the top of `build_buildings.py` and mirrored in `FurnitureCatalog.GARAGE`.
- **Garages.** The LOD meshes contain only the door openings. `pit_building_bay` (catalogue key `bay`) is the whole interior of one bay (door opening 5.0 x 3.6 m, 5.7 m wide, 9.0 m deep, 3.8 m high): tessellated floor and walls with baked contact shading, an overhead truss rig with light bars, air lines and a monitor on a boom, tyre trolleys, an engineer desk, cabinets, screens, a rear doorway and painted floor marks. `pit_building_door` (key `door`) is one slatted roller door. `PitGarages` (`game/scripts/world/furniture/pit_garages.gd`) draws a door per bay, rolls it up by scaling it towards its top edge, and shows a bay interior and its light only while that door is open. It also owns a collision box per door (solid until the door is 55 % open), one reflection probe that sits in the open bay nearest the player so the epoxy floor mirrors the light bars, and the tuning-panel trigger.
- **Collision.** `pit_building_col` is a pier and a dividing wall per bay boundary, the block behind the garages (starting at the cabinets) and the tower; the bays themselves are open and the car drives on the ground under the floor.
- **Grandstand.** 40 x 18 m: front wall with a blank fascia and gates, sixteen seat rows with two vomitories, a walkway and glass-fronted boxes behind the top row, a 0.4 m roof on six tapered cantilever rafters with masts, fore-stays, back-stays and a gutter. LOD1 seats are two quads each and LOD2 seats are strips per block.
- **Paddock.** Two low glazed lounges with open viewing terraces face the garage service lane. Curving paint and entrance arrows lead around either end of the pits, with fencing and concrete walls along the outside. The flag poles stand beside the cafe terraces. The stands opposite the garages carry the Bichon from the flag artwork in their seat colours.
- **Start gantry.** Legs 21.8 m apart (behind the pit wall and the outer wall), a 1.45 m truss beam with walkway, handrail, ladder and blank fascia, and a flush black light panel. `start_gantry_screen` (catalogue key `screen`) is a separate flat quad with its own material and UV 0..1 (top-left corner at UV (0,0) as seen by an approaching driver once exported). Godot local centre (-0.425, 8.345, 0), 4.5 m wide along Z, 1.69 m high, facing -X, unchanged from the old `timing_display`.
- **Marshal post.** A cabin on a 1.6 m platform behind a 3.8 m debris fence on the track side, with stairs and a path. `marshal_light_panel` is two quads back to back on a mast at the -X end, above the fence and perpendicular to the track, so one of them faces oncoming cars whichever way the post is placed. `marshal_post_num_1..8` (catalogue keys `num_1..8`) are number plates; the placement code gives each post one.
- **Floodlight.** Galvanised twelve-sided pole in three sections, plinth, cabinet, caged ladder, catwalk and a head of 60 fixtures on yokes in six staggered rows tilted 10 to 25 degrees, centred 30.8 m up, with ladder hoops every 0.72 m and two rest platforms (material `lamp_lens`).
- **Pit wall.** 126 m, with nine 12 m team-stand decks (2 m gaps centred on multiples of 14 m; the placement code slides the wall so the gantry leg stands in a gap).
- **Unchanged names.** `start_light_1..5`, `marshal_light_panel`, `flag_cloth`, and the materials `lamp_lens` and `start_light`.

## Realism pass (v4)

- **Glass.** `furniture_glass.gdshader` treats a pane as a mirror-tinted sheet: metallic 1, roughness `glass_rough` (0.06), F0 `glass_f0`, so it reflects the sky radiance map. Each pane tilts its normal by `pane_warp` so reflections break at the mullions, reflections below a faked skyline are darkened, and the room layer only shows where the reflection is dark. The `interior` strip has blinds at varied heights instead of coloured blocks. `env_glass_rail` (balustrades) is the same shader with a low F0 and no room layer.
- **Shared shading.** `furniture.gdshaderinc` darkens vertical faces towards the model's ground plane (`base_dark`, 0.35 m falloff) and adds a slow world-space tone drift (`tone_var`). `texgen.panels` gives each wall and cladding panel its own tone and a slight warm or cool cast, with faint rain streaks from the top joint.
- **Contact shadows.** `env_contact` (64 px RGBA gradient, alpha-blended, drawn by `furniture_fence.gdshader`) is a skirt of ground quads around wall bases, plinths and the pit wall in LOD0 and LOD1 (`skirt_line`, `skirt_rect` in `build_buildings.py`).
- **Garage doors.** `pit_building_door` uses the `door` region (32 slats of 24 px, about 109 mm, with a convex highlight, an interlock line and scuffs) on 31 profiled slats, with 70 mm dark guide rails. Garage numbers are 0.84 x 0.78 m plates on the terrace edge. `PitGarages.REST` leaves a few doors open or part open.
- **Canopy.** The pit building's track-side fascia is 1.9 m deep and carries `led_band` (emissive atlas, neutral dark LED modules with one light line), with a strut and a hanger per column. Louvre blades shade the top-floor glazing and curtain walls have a transom.
- **Other.** Start lights have dark red LED lenses and half visors; the floodlight pole is three slip-jointed galvanised sections and the head is 60 slim rectangular fixtures, each aimed slightly differently; the grandstand's front band is `led_band`, the roof covers the rear three quarters of the rows and the vomitories are numbered; the marshal cabin is open, orange below and white above, with a sloped roof, a belt-faced base and a 0.9 m number plate on the fence; pit-wall stand panels are neutral greys.
- **Finishes.** Cladding panels are 3.2 x 1.2 m with darker joints and wall panels in the garages are 1 m wide; `led_band` is a near-black glossy module strip with module seams every 0.5 m and a metal edge; glass F0 is lower, panes tilt more at grazing angles and vary by face, and mullions are dark grey; grandstand seats pick one of four close blues per seat and the roof has a 0.6 m front fascia with a gutter; the floodlight pole is one galvanised tone on a 0.3 m pad with a paved apron and cable duct, its head has an outer frame and finned fixture backs; the marshal post has flag holders and a radio box; pit-wall stands have clad fascias, dark trims, a drip edge, cable trunking, monitor brackets, five-star chair bases and step handrails; the pit building rear has glazed double entrances with canopies, exit signs, door canopies and louvre panels.
- **Garages and service side.** Each garage door has a galvanised roller housing above it and a per-instance tone (`inst_tone`, set by `PitGarages`); `pit_building_bay` gains wall trunking with drops and sockets, an electrical cabinet, two wheel-gun stands with hoses to the overhead reels, four car stands and `env_contact` shading in the floor and wall corners (third material); the marshal post has extinguishers on a board on the base; the pit building rear has condensers on pads, wall-mounted condensers and cable tray risers; the start gantry has a mesh walkway deck (`env_fence`, fourth material), a second cable tray and bolted splice plates.
- **Details.** The orange swatch is clean satin with light streaks; garage floor roughness is 0.1; the floodlight pad and the marshal slab extend below ground so they cannot float on a slope, the ladder has standoff brackets every 1.5 m and fixtures have two fins; pit-wall stands have a satin fascia, a mesh rear panel with a full-height rail frame, monitors tilted back and metal steps; the marshal cabin has a door frame and a clamp rail on the screen; the grandstand front has a double handrail. Glass: smoother faked skyline (removes the wavy line on large panes), lower reflectance head-on and at night, more and more varied lit rooms at night.
- `Region.uv` clamps U for swatch regions, so a tube that wraps more than once no longer samples the neighbouring swatch (this was the green stripe on the floodlight pole).

## Venue sizes (`build_venues.py`)

Drawn tracks have start/finish straights of different lengths, so the start/finish venue comes in three sizes. `FurnitureCatalog.VENUES` holds the asset names, lengths and garage count of each; the large one is the buildings family above, unchanged.

Pit buildings, hospitality suites and grandstands share a folded canopy edge with recessed lighting. Pit garages have matching number plates on the track and service sides. A marked service road with pedestrian crossings links the garage apron to the sheltered hospitality entrances.

The glazing uses whole-tile UV offsets per storey and a seed shared by the panes on each facade. This keeps each room continuous across its window and stable as the building changes detail level. All three sizes reuse the buildings and emissive atlases.

| Size | Pit building | Garages | Pit wall | Paddock | Main grandstand |
|---|---|---|---|---|---|
| L | `pit_building`, 130 m | 20 | `pit_wall`, 126 m | `paddock`, 156 m | 2 x `grandstand` (40 m) |
| M | `pit_building_m`, 94 m | 14 | `pit_wall_m`, 90 m | `paddock_m`, 120 m | 2 x `grandstand_small` (24 m) |
| S | `pit_building_s`, 58 m | 8 | `pit_wall_s`, 54 m | `paddock_s`, 84 m | 1 x `grandstand_small` |

`grandstand_large` (64 m) is a covered main stand for long straights; no size uses it by default.

- **Shared with the large venue.** Origin, axes and depths (pit building 12.5 m, paddock 47.4 m, stands 18.6 m), the garage bay (`FurnitureCatalog.GARAGE`: 6 m pitch, first bay at 2 m, door 5.0 x 3.6 m), the `pit_building_bay` and `pit_building_door` meshes (taken from `pit_building.glb`), the 14 m pit-wall pitch, and the buildings atlas. No texture was added. A building is its garages plus a 10 m control block at the +X end and 2 m at each end.
- **`pit_building_m`** (14 garages) is a national circuit's pit building, not the large one cut short: one upper floor of glazed suites behind a 1.3 m balcony with a glass rail, a mono-pitch roof that rises towards the track on tapered brackets, and a three-storey control tower with an upright glazed control room (15.4 m to its roof slab).
- **`pit_building_s`** (8 garages) is a club circuit's: a single storey with a slim door canopy on tie rods, a roof terrace behind a parapet with benches and a light canopy, and a two-storey block with a glazed race control cab (10.75 m).
- **`pit_wall_m`, `pit_wall_s`.** 90 m with six 12 m team-stand decks and 54 m with three 8 m decks. The gaps stay centred on multiples of 14 m, so the placement code slides them like the large wall.
- **`paddock_m`** has two terrace lounges and four trucks. **`paddock_s`** has a single lounge and two trucks. Both have the same 13 m side aprons as the main circuit.
- **`grandstand_small`** is 24 m: sixteen rows, one vomitory, a concourse with two kiosks behind the top row instead of boxes, and a light roof on rear columns with props. **`grandstand_large`** is 64 m: four vomitories, two levels of glass-fronted boxes (15.8 m) and a mast-and-stay cantilever roof over every row with an LED fascia.
- **Game.** `FurnitureCatalog.kind()` maps a sized asset to the family whose behaviour it shares (`pit_building`, `pit_wall`, `paddock`, `grandstand`), `STANDS` holds each stand's length, roof height and lamp positions, and `PitGarages.setup` takes the garage count. `tests/venue_shots.gd` puts a size on the built-in straight and photographs it (`VENUE=S|M|L|XL`, where XL is the large venue with one `grandstand_large`; `PRESETS`, `ONLY`, `OUT`, `RES`, `WINDOWED` as in `env_shots.gd`). It rebuilds the venue itself: the built-in circuit always has the large one, and drawn tracks get the size that fits their straight.
- **Coplanar check.** `venues.blend` reports the same kind of joints as the buildings: paving slabs, rail ends and truss nodes of one material.

## Family: barriers (`art/env/barriers.blend`)

### armco

- **File:** `game/env/hd/armco.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.13 x 0.55 x 0.81 m
- **Triangles:** LOD0 1572, LOD1 644, LOD2 196
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `armco_col` (collision, 12 triangles), `armco_grass` (28 triangles)

### armco_b

- **File:** `game/env/hd/armco_b.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 0.55 x 0.81 m
- **Triangles:** LOD0 1572, LOD1 644, LOD2 196
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `armco_b_col` (collision, 12 triangles), `armco_b_grass` (28 triangles)

### armco_c

- **File:** `game/env/hd/armco_c.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.02 x 0.57 x 0.81 m
- **Triangles:** LOD0 1572, LOD1 644, LOD2 196
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `armco_c_col` (collision, 12 triangles), `armco_c_grass` (28 triangles)

### armco_end

- **File:** `game/env/hd/armco_end.glb`
- **Size (X along track, Y depth, Z height in Blender):** 3.00 x 0.59 x 1.48 m
- **Triangles:** LOD0 2094, LOD1 890, LOD2 260
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** armco_end: joining end at the origin, rail flares back and buries toward +X over 3 m; armco_start is its mirror with the joining end at X=3
- **Tiling:** 3.0 m terminal
- **Special meshes:** `armco_end_col` (collision, 12 triangles)

### armco_start

- **File:** `game/env/hd/armco_start.glb`
- **Size (X along track, Y depth, Z height in Blender):** 3.00 x 0.59 x 1.48 m
- **Triangles:** LOD0 2094, LOD1 890, LOD2 260
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** armco_end: joining end at the origin, rail flares back and buries toward +X over 3 m; armco_start is its mirror with the joining end at X=3
- **Tiling:** 3.0 m terminal
- **Special meshes:** `armco_start_col` (collision, 12 triangles)

### tyre_wall

- **File:** `game/env/hd/tyre_wall.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.57 x 1.06 m
- **Triangles:** LOD0 6830, LOD1 3058, LOD2 824
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `tyre_wall_col` (collision, 12 triangles), `tyre_wall_grass` (24 triangles)

### tyre_wall_b

- **File:** `game/env/hd/tyre_wall_b.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.14 x 1.58 x 1.06 m
- **Triangles:** LOD0 6830, LOD1 3058, LOD2 824
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `tyre_wall_b_col` (collision, 12 triangles), `tyre_wall_b_grass` (24 triangles)

### tyre_wall_c

- **File:** `game/env/hd/tyre_wall_c.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.53 x 1.06 m
- **Triangles:** LOD0 6830, LOD1 3058, LOD2 824
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `tyre_wall_c_col` (collision, 12 triangles), `tyre_wall_c_grass` (24 triangles)

### tyre_wall_painted

- **File:** `game/env/hd/tyre_wall_painted.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.38 x 1.06 m
- **Triangles:** LOD0 6830, LOD1 3058, LOD2 824
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; red and white painted belt, variants (no suffix, _b)
- **Special meshes:** `tyre_wall_painted_col` (collision, 12 triangles)

### tyre_wall_painted_b

- **File:** `game/env/hd/tyre_wall_painted_b.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.38 x 1.06 m
- **Triangles:** LOD0 6830, LOD1 3058, LOD2 824
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; red and white painted belt, variants (no suffix, _b)
- **Special meshes:** `tyre_wall_painted_b_col` (collision, 12 triangles)

### concrete_barrier

- **File:** `game/env/hd/concrete_barrier.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.13 x 0.81 x 1.07 m
- **Triangles:** LOD0 212, LOD1 86, LOD2 38
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_barrier_col` (collision, 12 triangles), `concrete_barrier_grass` (28 triangles)

### concrete_fence

- **File:** `game/env/hd/concrete_fence.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.79 x 3.93 m
- **Triangles:** LOD0 918, LOD1 512, LOD2 96
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_fence_col` (collision, 12 triangles), `concrete_fence_grass` (28 triangles)

### concrete_barrier_b

- **File:** `game/env/hd/concrete_barrier_b.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.09 x 0.79 x 1.07 m
- **Triangles:** LOD0 212, LOD1 86, LOD2 38
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_barrier_b_col` (collision, 12 triangles), `concrete_barrier_b_grass` (28 triangles)

### concrete_fence_b

- **File:** `game/env/hd/concrete_fence_b.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.79 x 3.93 m
- **Triangles:** LOD0 918, LOD1 512, LOD2 96
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_fence_b_col` (collision, 12 triangles), `concrete_fence_b_grass` (28 triangles)

### concrete_barrier_c

- **File:** `game/env/hd/concrete_barrier_c.glb`
- **Size (X along track, Y depth, Z height in Blender):** 3.99 x 0.80 x 1.07 m
- **Triangles:** LOD0 212, LOD1 86, LOD2 38
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_barrier_c_col` (collision, 12 triangles), `concrete_barrier_c_grass` (28 triangles)

### concrete_fence_c

- **File:** `game/env/hd/concrete_fence_c.glb`
- **Size (X along track, Y depth, Z height in Blender):** 4.00 x 1.79 x 3.93 m
- **Triangles:** LOD0 918, LOD1 512, LOD2 96
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_grass` (grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided)
- **Pivot:** start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y
- **Tiling:** 4.0 m along +X; variants (no suffix, _b, _c) are interchangeable
- **Special meshes:** `concrete_fence_c_col` (collision, 12 triangles), `concrete_fence_c_grass` (28 triangles)

## Family: signage (`art/env/signage.blend`)

### braking_board_300

- **File:** `game/env/hd/braking_board_300.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 1.20 x 1.64 m
- **Triangles:** LOD0 748, LOD1 292, LOD2 32
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `braking_board_300_col` (collision, 12 triangles)

### braking_board_200

- **File:** `game/env/hd/braking_board_200.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 1.20 x 1.64 m
- **Triangles:** LOD0 748, LOD1 292, LOD2 32
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `braking_board_200_col` (collision, 12 triangles)

### braking_board_100

- **File:** `game/env/hd/braking_board_100.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 1.20 x 1.64 m
- **Triangles:** LOD0 748, LOD1 292, LOD2 32
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `braking_board_100_col` (collision, 12 triangles)

### corner_board_01

- **File:** `game/env/hd/corner_board_01.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_01_col` (collision, 12 triangles)

### corner_board_02

- **File:** `game/env/hd/corner_board_02.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_02_col` (collision, 12 triangles)

### corner_board_03

- **File:** `game/env/hd/corner_board_03.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_03_col` (collision, 12 triangles)

### corner_board_04

- **File:** `game/env/hd/corner_board_04.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_04_col` (collision, 12 triangles)

### corner_board_05

- **File:** `game/env/hd/corner_board_05.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_05_col` (collision, 12 triangles)

### corner_board_06

- **File:** `game/env/hd/corner_board_06.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_06_col` (collision, 12 triangles)

### corner_board_07

- **File:** `game/env/hd/corner_board_07.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_07_col` (collision, 12 triangles)

### corner_board_08

- **File:** `game/env/hd/corner_board_08.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_08_col` (collision, 12 triangles)

### corner_board_09

- **File:** `game/env/hd/corner_board_09.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_09_col` (collision, 12 triangles)

### corner_board_10

- **File:** `game/env/hd/corner_board_10.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_10_col` (collision, 12 triangles)

### corner_board_11

- **File:** `game/env/hd/corner_board_11.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_11_col` (collision, 12 triangles)

### corner_board_12

- **File:** `game/env/hd/corner_board_12.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_12_col` (collision, 12 triangles)

### corner_board_13

- **File:** `game/env/hd/corner_board_13.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_13_col` (collision, 12 triangles)

### corner_board_14

- **File:** `game/env/hd/corner_board_14.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_14_col` (collision, 12 triangles)

### corner_board_15

- **File:** `game/env/hd/corner_board_15.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_15_col` (collision, 12 triangles)

### corner_board_16

- **File:** `game/env/hd/corner_board_16.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.30 x 0.45 x 2.04 m
- **Triangles:** LOD0 470, LOD1 206, LOD2 22
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** ground centre under the board; face points to local -X (toward oncoming cars travelling +X)
- **Tiling:** single prop
- **Special meshes:** `corner_board_16_col` (collision, 12 triangles)

### sponsor_board_1

- **File:** `game/env/hd/sponsor_board_1.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** Monkey Racing (the team: the pixel bichon on lavender)
- **Special meshes:** `sponsor_board_1_col` (collision, 12 triangles)

### sponsor_board_2

- **File:** `game/env/hd/sponsor_board_2.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** Photos Swipe (the owner's app, its icon and blue)
- **Special meshes:** `sponsor_board_2_col` (collision, 12 triangles)

### sponsor_board_3

- **File:** `game/env/hd/sponsor_board_3.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** sidlakkoju.github.io
- **Special meshes:** `sponsor_board_3_col` (collision, 12 triangles)

### sponsor_board_4

- **File:** `game/env/hd/sponsor_board_4.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** Monkey Raceway (the circuit, with a chequer block)
- **Special meshes:** `sponsor_board_4_col` (collision, 12 triangles)

### sponsor_board_5

- **File:** `game/env/hd/sponsor_board_5.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** UVA Course Explorer (its logo and uvacourseexplorer.com)
- **Special meshes:** `sponsor_board_5_col` (collision, 12 triangles)

### sponsor_board_6

- **File:** `game/env/hd/sponsor_board_6.glb`
- **Size (X along track, Y depth, Z height in Blender):** 5.99 x 1.05 x 1.30 m
- **Triangles:** LOD0 510, LOD1 200, LOD2 52
- **Materials and textures:** `env_signage` (signage atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y
- **Tiling:** 6.0 m along +X
- **Graphic:** the silver Roadster in profile on black
- **Special meshes:** `sponsor_board_6_col` (collision, 12 triangles)

## Family: buildings (`art/env/buildings.blend`)

### pit_building

- **File:** `game/env/hd/pit_building.glb`
- **Size (X along track, Y depth, Z height in Blender):** 135.49 x 23.50 x 30.87 m
- **Triangles:** LOD0 40574, LOD1 7739, LOD2 1352
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_glass_rail` (); `env_glass_room` ()
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `pit_building_col` (collision, 528 triangles), `pit_building_door` (224 triangles), `pit_building_bay` (4290 triangles)

### pit_wall

- **File:** `game/env/hd/pit_wall.glb`
- **Size (X along track, Y depth, Z height in Blender):** 126.00 x 3.07 x 3.23 m
- **Triangles:** LOD0 17348, LOD1 3512, LOD2 1606
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM))
- **Pivot:** start end on the ground; -Y face of the wall (with the fence) faces the track, team stands on +Y (pit lane) side; decks are 12 m long with 2 m gaps centred on multiples of 14 m
- **Tiling:** single 126 m piece
- **Special meshes:** `pit_wall_col` (collision, 12 triangles)

### grandstand

- **File:** `game/env/hd/grandstand.glb`
- **Size (X along track, Y depth, Z height in Blender):** 42.85 x 22.50 x 18.66 m
- **Triangles:** LOD0 32398, LOD1 6162, LOD2 1088
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `grandstand_col` (collision, 48 triangles)

### paddock

- **File:** `game/env/hd/paddock.glb`
- **Size (X along track, Y depth, Z height in Blender):** 156.00 x 60.85 x 10.57 m
- **Triangles:** LOD0 230932, LOD1 79920, LOD2 26544
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_transporter` (transporter atlas 1024x512 (albedo, ORM)); `env_transporter_glass` (tinted cab glazing); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** pit_building pivot moved 12.5 m back (local Y=0 is the building's rear face); side returns extend 13 m past each end, rear fence at +Y 47.2 m
- **Tiling:** single piece behind pit_building
- **Special meshes:** `paddock_col` (collision, 228 triangles)

### floodlight

- **File:** `game/env/hd/floodlight.glb`
- **Size (X along track, Y depth, Z height in Blender):** 7.99 x 4.00 x 34.12 m
- **Triangles:** LOD0 9138, LOD1 1124, LOD2 134
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** pole base centre on the ground; lamp bank aims toward -Y
- **Tiling:** single prop
- **Special meshes:** `floodlight_col` (collision, 36 triangles)

### start_gantry

- **File:** `game/env/hd/start_gantry.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.40 x 24.20 x 9.28 m
- **Triangles:** LOD0 7558, LOD1 1940, LOD2 364
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `lamp_lens` (emissive atlas albedo 1024x1024, emission off); `start_gantry_screen` (no texture, flat dark colour; the game draws the live timing screen on it); `start_light` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** track centre on the ground under the beam; beam spans local Y (21.8 m between leg centres); lights and the screen face -X toward cars approaching in +X
- **Tiling:** single prop; span set by SPAN in build_buildings.py
- **Special meshes:** `start_gantry_col` (collision, 24 triangles), `start_light_1` (28 triangles), `start_light_2` (28 triangles), `start_light_3` (28 triangles), `start_light_4` (28 triangles), `start_light_5` (28 triangles), `start_gantry_screen` (2 triangles)

### marshal_post

- **File:** `game/env/hd/marshal_post.glb`
- **Size (X along track, Y depth, Z height in Blender):** 6.60 x 5.00 x 5.06 m
- **Triangles:** LOD0 998, LOD1 887, LOD2 318
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** front-left corner on the ground; the debris fence on local Y=0 faces -Y (track); the light panel on its mast at the -X end is two-sided along X
- **Tiling:** single prop
- **Special meshes:** `marshal_post_col` (collision, 48 triangles), `marshal_post_num_1` (12 triangles), `marshal_post_num_2` (12 triangles), `marshal_post_num_3` (12 triangles), `marshal_post_num_4` (12 triangles), `marshal_post_num_5` (12 triangles), `marshal_post_num_6` (12 triangles), `marshal_post_num_7` (12 triangles), `marshal_post_num_8` (12 triangles), `marshal_light_panel` (4 triangles)

### flag_pole

- **File:** `game/env/hd/flag_pole.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.79 x 0.70 x 8.12 m
- **Triangles:** LOD0 348, LOD1 118, LOD2 23
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)), `env_flag` (3072x1536 albedo and normal maps, two-sided, 3 x 3 grid). `TrackFurniture.flag_rect` selects a print per pole and randomly chooses black or white for each GT3 RS flag.
- **Pivot:** pole base centre on the ground; flag flies toward +X
- **Tiling:** single prop
- **Special meshes:** `flag_pole_col` (collision, 24 triangles), `flag_cloth` (320 triangles)

## Family: venues (`art/env/venues.blend`)

### pit_building_m

- **File:** `game/env/hd/pit_building_m.glb`
- **Size (X along track, Y depth, Z height in Blender):** 97.15 x 20.40 x 21.55 m
- **Triangles:** LOD0 8786, LOD1 4465, LOD2 764
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_glass_rail` (); `env_glass_room` ()
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `pit_building_m_col` (collision, 384 triangles)

### pit_building_s

- **File:** `game/env/hd/pit_building_s.glb`
- **Size (X along track, Y depth, Z height in Blender):** 60.00 x 17.47 x 15.36 m
- **Triangles:** LOD0 14074, LOD1 3099, LOD2 454
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_glass_rail` (); `env_glass_room` ()
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `pit_building_s_col` (collision, 240 triangles)

### pit_wall_m

- **File:** `game/env/hd/pit_wall_m.glb`
- **Size (X along track, Y depth, Z height in Blender):** 90.00 x 3.07 x 3.23 m
- **Triangles:** LOD0 11822, LOD1 2390, LOD2 1090
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM))
- **Pivot:** start end on the ground; -Y face of the wall (with the fence) faces the track, team stands on +Y (pit lane) side; 6 decks of 12 m centred between multiples of 14 m, so the gaps stay centred on multiples of 14 m
- **Tiling:** single 90 m piece
- **Special meshes:** `pit_wall_m_col` (collision, 12 triangles)

### pit_wall_s

- **File:** `game/env/hd/pit_wall_s.glb`
- **Size (X along track, Y depth, Z height in Blender):** 54.00 x 3.07 x 3.23 m
- **Triangles:** LOD0 4900, LOD1 1152, LOD2 574
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM))
- **Pivot:** start end on the ground; -Y face of the wall (with the fence) faces the track, team stands on +Y (pit lane) side; 3 decks of 8 m centred between multiples of 14 m, so the gaps stay centred on multiples of 14 m
- **Tiling:** single 54 m piece
- **Special meshes:** `pit_wall_s_col` (collision, 12 triangles)

### paddock_m

- **File:** `game/env/hd/paddock_m.glb`
- **Size (X along track, Y depth, Z height in Blender):** 120.00 x 60.85 x 10.57 m
- **Triangles:** LOD0 184902, LOD1 64340, LOD2 21406
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_transporter` (transporter atlas 1024x512 (albedo, ORM)); `env_transporter_glass` (tinted cab glazing); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** its pit building's pivot moved 12.5 m back (local Y=0 is the building's rear face); spans X -13 to 107 m and extends to +Y 47.4 m
- **Tiling:** single piece behind its pit building
- **Special meshes:** `paddock_m_col` (collision, 192 triangles)

### paddock_s

- **File:** `game/env/hd/paddock_s.glb`
- **Size (X along track, Y depth, Z height in Blender):** 84.00 x 60.85 x 10.57 m
- **Triangles:** LOD0 93422, LOD1 32860, LOD2 10868
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_fence` (fence 512x512 RGBA, alpha-blended, two-sided (+ORM)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `env_transporter` (transporter atlas 1024x512 (albedo, ORM)); `env_transporter_glass` (tinted cab glazing); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** its pit building's pivot moved 12.5 m back (local Y=0 is the building's rear face); spans X -13 to 71 m and extends to +Y 47.4 m
- **Tiling:** single piece behind its pit building
- **Special meshes:** `paddock_s_col` (collision, 132 triangles)

### grandstand_small

- **File:** `game/env/hd/grandstand_small.glb`
- **Size (X along track, Y depth, Z height in Blender):** 26.85 x 20.12 x 14.91 m
- **Triangles:** LOD0 19773, LOD1 4094, LOD2 606
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `grandstand_small_col` (collision, 48 triangles)

### grandstand_large

- **File:** `game/env/hd/grandstand_large.glb`
- **Size (X along track, Y depth, Z height in Blender):** 66.85 x 24.50 x 22.86 m
- **Triangles:** LOD0 51002, LOD1 9372, LOD2 1232
- **Materials and textures:** `env_buildings` (buildings atlas 4096x4096 (albedo, ORM, normal)); `env_contact` (); `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_glass` (buildings atlas, drawn by furniture_glass.gdshader); `lamp_lens` (emissive atlas albedo 1024x1024, emission off)
- **Pivot:** start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y
- **Tiling:** single building, +X along the track
- **Special meshes:** `grandstand_large_col` (collision, 48 triangles)

## Family: structures (`art/env/structures.blend`)

### wall_concrete

- **File:** `game/env/hd/wall_concrete.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.60 x 12.00 m
- **Triangles:** LOD0 20, LOD1 14, LOD2 6
- **Materials and textures:** `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** start of the run on the top edge, front face on Blender Y=0, body behind (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `wall_concrete_col` (collision, 12 triangles)

### pilaster_concrete

- **File:** `game/env/hd/pilaster_concrete.glb`
- **Size (X along track, Y depth, Z height in Blender):** 1.06 x 1.06 x 12.60 m
- **Triangles:** LOD0 138, LOD1 36, LOD2 18
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** centre of the wall line at wall-top height
- **Tiling:** one per wall end, change of height or bend
- **Special meshes:** `pilaster_concrete_col` (collision, 12 triangles)

### wall_stone

- **File:** `game/env/hd/wall_stone.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.60 x 12.00 m
- **Triangles:** LOD0 20, LOD1 14, LOD2 6
- **Materials and textures:** `env_struct_stone` (coursed stone 2048x2048, tiles every 3 m (albedo, ORM, normal))
- **Pivot:** start of the run on the top edge, front face on Blender Y=0, body behind (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `wall_stone_col` (collision, 12 triangles)

### pilaster_stone

- **File:** `game/env/hd/pilaster_stone.glb`
- **Size (X along track, Y depth, Z height in Blender):** 1.06 x 1.06 x 12.60 m
- **Triangles:** LOD0 138, LOD1 36, LOD2 18
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal)); `env_struct_stone` (coursed stone 2048x2048, tiles every 3 m (albedo, ORM, normal))
- **Pivot:** centre of the wall line at wall-top height
- **Tiling:** one per wall end, change of height or bend
- **Special meshes:** `pilaster_stone_col` (collision, 12 triangles)

### wall_brick

- **File:** `game/env/hd/wall_brick.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.60 x 12.00 m
- **Triangles:** LOD0 20, LOD1 14, LOD2 6
- **Materials and textures:** `env_struct_brick` (brick 2048x2048, tiles every 2.1 m (albedo, ORM, normal))
- **Pivot:** start of the run on the top edge, front face on Blender Y=0, body behind (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `wall_brick_col` (collision, 12 triangles)

### pilaster_brick

- **File:** `game/env/hd/pilaster_brick.glb`
- **Size (X along track, Y depth, Z height in Blender):** 1.06 x 1.06 x 12.60 m
- **Triangles:** LOD0 138, LOD1 36, LOD2 18
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_brick` (brick 2048x2048, tiles every 2.1 m (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** centre of the wall line at wall-top height
- **Tiling:** one per wall end, change of height or bend
- **Special meshes:** `pilaster_brick_col` (collision, 12 triangles)

### coping

- **File:** `game/env/hd/coping.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.74 x 0.18 m
- **Triangles:** LOD0 44, LOD1 10, LOD2 10
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** start of the run on the top edge, front face on Blender Y=0, body behind (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** 

### deck_slab

- **File:** `game/env/hd/deck_slab.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 17.80 x 0.78 m
- **Triangles:** LOD0 30, LOD1 18, LOD2 18
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** road centre line at road level
- **Tiling:** 2.0 m along +X, 17.8 m wide
- **Special meshes:** 

### girder

- **File:** `game/env/hd/girder.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.60 x 1.00 m
- **Triangles:** LOD0 34, LOD1 22, LOD2 14
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** road level above the girder's centre line; the girder hangs from -0.3 to -1.3
- **Tiling:** 2.0 m along +X
- **Special meshes:** 

### plinth

- **File:** `game/env/hd/plinth.glb`
- **Size (X along track, Y depth, Z height in Blender):** 0.70 x 0.70 x 1.00 m
- **Triangles:** LOD0 30, LOD1 10, LOD2 10
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** bottom centre of the front face
- **Tiling:** scale Z to fill between bearing shelf and girder
- **Special meshes:** 

### parapet_concrete

- **File:** `game/env/hd/parapet_concrete.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.45 x 1.43 m
- **Triangles:** LOD0 144, LOD1 48, LOD2 14
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** start of the run at deck level on the road-side face (Y=0), body outward (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `parapet_concrete_col` (collision, 12 triangles)

### parapet_stone

- **File:** `game/env/hd/parapet_stone.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.57 x 1.14 m
- **Triangles:** LOD0 20, LOD1 10, LOD2 10
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal)); `env_struct_stone` (coursed stone 2048x2048, tiles every 3 m (albedo, ORM, normal))
- **Pivot:** start of the run at deck level on the road-side face (Y=0), body outward (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `parapet_stone_col` (collision, 12 triangles)

### parapet_brick

- **File:** `game/env/hd/parapet_brick.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.57 x 1.14 m
- **Triangles:** LOD0 20, LOD1 10, LOD2 10
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_brick` (brick 2048x2048, tiles every 2.1 m (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** start of the run at deck level on the road-side face (Y=0), body outward (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `parapet_brick_col` (collision, 12 triangles)

### plate_girder

- **File:** `game/env/hd/plate_girder.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 0.45 x 2.50 m
- **Triangles:** LOD0 84, LOD1 36, LOD2 20
- **Materials and textures:** `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** start of the run at deck level on the road-side face (Y=0), body outward (+Y)
- **Tiling:** 2.0 m along +X
- **Special meshes:** `plate_girder_col` (collision, 12 triangles)

### steel_deck

- **File:** `game/env/hd/steel_deck.glb`
- **Size (X along track, Y depth, Z height in Blender):** 2.00 x 17.30 x 1.18 m
- **Triangles:** LOD0 78, LOD1 78, LOD2 18
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** road centre line at road level
- **Tiling:** 2.0 m along +X
- **Special meshes:** 

### flyover_pier

The pier supports open steel decks at overlapping crossings. Its pivot sits on the road centre line at deck level with X across the road. The shaft extends into the hillside.

- `game/env/hd/flyover_pier.glb` measures 18.12 × 2.84 × 34.77 m in Blender.
- LOD0 has 1,924 triangles, LOD1 has 324 and LOD2 has 148.
- The shaft and cap use `env_struct_concrete`. The steel bearings use `env_structures`.
- The level foundation is a separate `game/env/hd/flyover_footing.glb` with its origin at the top of the pile cap. Its 5.50 × 3.92 m footprint extends 6 m below the pivot so the downhill side stays buried. The three levels of detail have 94, 38 and 22 triangles.

### arch_vault

- **File:** `game/env/hd/arch_vault.glb`
- **Size (X along track, Y depth, Z height in Blender):** 19.80 x 2.00 x 2.60 m
- **Triangles:** LOD0 40, LOD1 20, LOD2 12
- **Materials and textures:** `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** crown of the arch on the centre line; X across the lower road (span 19.8 m, rise 2.6 m)
- **Tiling:** 2.0 m along +Y; shear X to follow a skew crossing
- **Special meshes:** 

### arch_face

- **File:** `game/env/hd/arch_face.glb`
- **Size (X along track, Y depth, Z height in Blender):** 19.80 x 0.64 x 3.82 m
- **Triangles:** LOD0 256, LOD1 88, LOD2 56
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** crown of the arch on the centre line; X across the lower road (span 19.8 m, rise 2.6 m)
- **Tiling:** one per side, front on Y=0 facing -Y
- **Special meshes:** 

### lining_box

- **File:** `game/env/hd/lining_box.glb`
- **Size (X along track, Y depth, Z height in Blender):** 19.80 x 2.00 x 8.00 m
- **Triangles:** LOD0 44, LOD1 44, LOD2 10
- **Materials and textures:** `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_struct_concrete_in` (the concrete texture again, for tunnel linings: the floodlights do not light it); `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal)); `env_structures_in` (the structures atlas again, for tunnel linings)
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** 2.0 m along +Y
- **Special meshes:** `lining_box_col` (collision, 24 triangles)

### lining_brick

- **File:** `game/env/hd/lining_brick.glb`
- **Size (X along track, Y depth, Z height in Blender):** 19.80 x 2.00 x 8.00 m
- **Triangles:** LOD0 92, LOD1 68, LOD2 24
- **Materials and textures:** `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_struct_brick_in` (the brick texture again, for tunnel linings); `env_struct_concrete_in` (the concrete texture again, for tunnel linings: the floodlights do not light it); `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** 2.0 m along +Y
- **Special meshes:** `lining_brick_col` (collision, 24 triangles)

### lining_precast

- **File:** `game/env/hd/lining_precast.glb`
- **Size (X along track, Y depth, Z height in Blender):** 19.80 x 2.00 x 8.00 m
- **Triangles:** LOD0 192, LOD1 120, LOD2 24
- **Materials and textures:** `env_emissive` (emissive atlas 1024x1024 (albedo, ORM, emission)); `env_struct_concrete_in` (the concrete texture again, for tunnel linings: the floodlights do not light it); `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** 2.0 m along +Y
- **Special meshes:** `lining_precast_col` (collision, 24 triangles)

### portal_box

- **File:** `game/env/hd/portal_box.glb`
- **Size (X along track, Y depth, Z height in Blender):** 22.56 x 1.98 x 11.20 m
- **Triangles:** LOD0 200, LOD1 84, LOD2 74
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal)); `env_structures` (structures atlas 2048x2048 (albedo, ORM, normal))
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** one per tunnel mouth, front on Y=0 facing -Y; headwall top 3.0 m above the crown
- **Special meshes:** 

### portal_brick

- **File:** `game/env/hd/portal_brick.glb`
- **Size (X along track, Y depth, Z height in Blender):** 23.04 x 1.20 x 11.22 m
- **Triangles:** LOD0 718, LOD1 230, LOD2 132
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_brick` (brick 2048x2048, tiles every 2.1 m (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal))
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** one per tunnel mouth, front on Y=0 facing -Y; headwall top 3.0 m above the crown
- **Special meshes:** 

### portal_green

- **File:** `game/env/hd/portal_green.glb`
- **Size (X along track, Y depth, Z height in Blender):** 23.04 x 2.34 x 11.22 m
- **Triangles:** LOD0 414, LOD1 150, LOD2 102
- **Materials and textures:** `env_barriers` (barriers atlas 2048x2048 (albedo, ORM, normal)); `env_struct_concrete` (board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal)); `env_struct_stone` (coursed stone 2048x2048, tiles every 3 m (albedo, ORM, normal))
- **Pivot:** crown of the roof on the centre line; X across the lower road (19.8 m between walls)
- **Tiling:** one per tunnel mouth, front on Y=0 facing -Y; headwall top 3.0 m above the crown
- **Special meshes:** 
