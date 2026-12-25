# Porsche 911 GT3 RS (992): model and car plan

This is the brief for building the game's first real car. An agent executes it end to end. Read the whole document before starting, and stop at every **Review gate** to save the listed renders and wait for approval.

## Decisions already made

| Topic | Decision |
|---|---|
| Car | Porsche 911 GT3 RS, 992 generation (2023 on), in its standard road configuration (no Weissach package parts unless stated) |
| Physics | Changes to the real car's dimensions: wheelbase, tracks, staggered wheel sizes and rear weight bias. Handling and AI are retuned afterwards. |
| How it is made | Built from scratch in Blender by the agent (the Blender MCP connection: `execute_blender_code` and the screenshot/render tools). No purchased or downloaded meshes. |
| Style | Realistic PBR: real proportions and panel detail, clear-coat paint, glass, carbon, rubber, working lights, reflections |
| Branding | Full branding (crest, PORSCHE script, GT3 RS lettering, the real name in menus) for this private build. Every piece of branding lives on a separate decal layer and name field so it can be removed in one step before the game is ever shared or published. |
| Future | This is the first of a lineup of cars, so everything car-specific goes into a car definition, never into shared constants. |

## Reference data

From Porsche's 992 GT3 RS press kit and Porsche's model pages ([press kit](https://download.newsroom.porsche.com/dam/jcr:1d390f77-93c3-49c0-89c7-634f5f02b26a/S22_3515_en.pdf), [porsche.com](https://porsche.com/canada/en/models/911/911-gt3-rs)), with secondary sources where noted. Where sources disagree, Porsche's figure wins.

| Quantity | Value | Notes |
|---|---|---|
| Length | 4,572 mm | |
| Width | 1,900 mm without mirrors, 2,027 mm with mirrors | |
| Height | 1,322 mm | roof; the wing's upper plane sits at about roof height |
| Wheelbase | 2,457 mm | |
| Front track | 1,630 mm | press kit (one spec site says 1,601) |
| Rear track | 1,582 mm | press kit (one spec site says 1,553) |
| Ground clearance | about 100 mm | steel suspension |
| Kerb weight (DIN) | 1,450 kg | already the game's mass |
| Weight distribution | about 39% front / 61% rear | official figure is for the 991.2 GT3 RS ([spec sheet](https://newsroom.porsche.com:443/dam/jcr:e00c2789-42c7-4dab-a818-a732003194b0/2019_911_GT3_RS_Technical_Specifications.pdf.PDF)); no official 992 figure found |
| Tyres | 275/35 R20 front, 335/30 R21 rear | |
| Tyre radius (computed) | 0.350 m front, 0.367 m rear | rim radius + sidewall |
| Downforce | 409 kg at 200 km/h, 860 kg at 285 km/h | already in the game's aero model |
| Aero balance | about 30% front / 70% rear | Porsche GT boss Andreas Preuninger's stated ideal |
| Engine | 4.0 l flat-six, 386 kW (525 PS), 465 Nm, 9,000 rpm, 7-speed PDK | out of scope here (see "Later") |

Front and rear overhangs, the screen and roof line, and the wing height are not published. Measure them from side-view photos scaled by the wheelbase. Use photos only as reference: never trace or project a photo onto the model as a texture.

## Phase 0: car definition and real dimensions (code)

The physics hard-codes one car's geometry in constants. Move it into the car definition first, then switch the values to the GT3 RS.

1. **Car definition.** Add the geometry to `CarTuning` (`sim/core/src/tuning.rs`, `game/scripts/car/car_tuning.gd`, `CarTuning::read_tres`, `read_tuning` in `sim/godot/src/lib.rs`):
   - `wheelbase`, `track_front`, `track_rear`, `wheel_radius_front`, `wheel_radius_rear`, `wheel_width_front`, `wheel_width_rear`, `mount_height`, `body_length`, `body_width`, `body_height`.
   - Keep the current values as the defaults, and keep the old geometry available, because the parity tests in `sim/core/tests` compare against recordings of the old car (`common::legacy_tuning()` must still produce it exactly).
   - Replace every use of these constants:
     - In Rust: `AXLE_FRONT`, `AXLE_REAR`, `HALF_TRACK`, `WHEEL_RADIUS`, `MOUNT_Y` and `BODY_SIZE` in `car.rs`; uses in `limits.rs` and `line.rs`; and `WHEELBASE`, `CAR_LENGTH` and `CAR_WIDTH` in `driver.rs`.
     - In GDScript: the matching constants in `car.gd`, and wherever the HUD or race code uses car size.
     - Wheel radius must be per axle everywhere it is used: wheel spin, drivetrain, the tyre model, the AI's force estimate and the speed limits.
2. **A car definition resource for the lineup.** Add a `CarDefinition` resource holding:
   - the display name;
   - the `CarTuning`;
   - the model scene;
   - default paint colours;
   - whether to show branding.

   The player and AI cars are built from it. For now there is one: `game/cars/gt3rs/gt3rs.tres`.
3. **GT3 RS values.**
   - **Geometry:** the table above.
   - **Centre of mass:** for 39/61, `com_forward` = 0.39 × wheelbase − wheelbase/2 = −0.27 m (behind the wheelbase midpoint).
   - **Aero balance:** `downforce_front` / `downforce_rear` about 135 / 275 kg at 200 km/h, which keeps the 409 kg total at about 33% front.
   - **Inertia:** set the inertia from the real body size, not the old 0.4 m-tall box. A 911-sized car has a yaw inertia of roughly 2,000–2,500 kg·m²; print it and check.
   - **Collision box:** use the real footprint (4.57 × 1.90 m), with a height that keeps the car on its wheels.
4. **Checks.**
   - `cargo test --release` in `sim/` passes.
   - `cargo run --release -p racer_core --example aero_check` and `--example rollover` still look sane at grips up to 1.7.
   - `godot --headless --fixed-fps 120 --path game --script res://tests/handling_report.gd` reports the 0–100, braking and skidpad figures. Compare them with the old car and report the differences.
5. **Retune the AI** for the new car:
   - the base tune with `GRIP=1.15` (see `docs/AI_TUNING.md`; the recipe is the pipeline at `GEN_SCALE=3 TRAFFIC=4`, then the s5 stage, verify and levels);
   - then `tools/tune_grip_table.sh`;
   - then the 25-race Godot batch.

   Only install tunes whose verification laps are all clean.

**Review gate 0:** the user drives the new handling before any modelling is merged. A rear-engined balance changes the feel the user currently likes, so this is their call.

## Phase 1: modelling in Blender

### Conventions
- **Units and orientation:**
  - Metres, scale 1.
  - Blender is Z-up. The car's nose points along Blender +Y, which becomes Godot −Z (forward) through the glTF exporter's +Y-up conversion.
  - The left side of the car is Blender −X.
- **Origin:** on the ground plane, midway between the axles, on the centre line.
- **Wheels:** wheel centres sit at the Phase 0 values: front axle at +wheelbase/2 along Blender Y, half-tracks from the table, and centre height = tyre radius at static ride height.
- **Object names, for the Godot rig:**
  - `body`: the main body. It can be several objects, each named `body_*`.
  - `glass`: all glazing.
  - `interior`.
  - `wing_main`, `wing_flap`: the wing flap is separate for later DRS animation, with its pivot on the hinge line.
  - `wheel_fl`, `wheel_fr`, `wheel_rl`, `wheel_rr`: tyre and rim. Origin at the hub centre, spinning about local X.
  - `disc_fl` and so on: brake discs, which spin with the wheel.
  - `caliper_fl` and so on: brake calipers, which steer but do not spin.
  - `light_head`, `light_tail`, `light_brake`, `light_reverse`.
  - `branding`: all logo and lettering geometry and decals. Nothing else may carry branding.
- **Topology:**
  - Quad-based subdivision surfaces for the body, with support loops for crisp panel edges.
  - Panel gaps are modelled as real shallow grooves, not textures.
  - Apply subdivision only at export.
  - Normals must point outward, and there must be no non-manifold edges on closed parts.

### Budget (12 cars must hold 120 fps at 3456×2168)
| Part | LOD0 triangles |
|---|---|
| Body, wing, aero parts | ≤ 70,000 |
| Each wheel with tyre, disc and caliper | ≤ 6,000 |
| Interior (seats, dash, wheel, roll cage, door cards) | ≤ 15,000 |
| Total | ≤ 110,000 |

Godot generates LODs on import. Check that LOD1 (about 40%) and LOD2 (about 12%) still hold the silhouette, and add hand-made lower LODs only if they don't. Materials: at most 10 surfaces per car.

### Materials (named so the Godot import can map them)
- `paint`: clear-coat car paint. Its base colour must be overridable per car instance (AI liveries).
- `carbon`: a tiled weave on the roof, wing, splitter, mirror caps and fender vents.
- `trim_black`: satin black plastic.
- `glass`: tinted and transparent; the windscreen is lighter.
- `rubber`: tyres. The sidewall lettering is a normal or roughness decal, which counts as branding if it names a tyre brand.
- `rim`: forged centre-lock wheels.
- `disc` and `caliper`.
- `lights`: an emissive material with separately controllable head, tail, brake and reverse elements.
- `decals`: one 2k atlas, on the `branding` object only.

Bake ambient occlusion for the body to a 2k texture. Every other texture is 1k or tiled.

### Build order, each with a review gate

Save every review render as a PNG in `docs/cars/gt3rs/reviews/<step>/`. Each render set is front, rear, side, top and 3/4 views (orthographic for the first three), plus a side-by-side or overlay against a scaled reference photo. List any measurement that is more than 1% off.

1. **Blockout to dimensions.** Box out the overall length, width and height, the wheel positions and sizes, the greenhouse, the overhangs and the wing.
   **Gate 1:** silhouette and proportions.
2. **Primary surfaces.** Model the body shell:
   - the front and rear fenders with the wide hips;
   - the bonnet with the central radiator outlet (the 992 GT3 RS has one central radiator and a vented front lid);
   - the doors, the roof, the engine cover with its shark fin, and the bumpers.

   **Gate 2:** surface quality, with reflections on a striped-environment test material to show kinks and wobbles.
3. **GT3 RS aero features:**
   - the swan-neck rear wing with its upper plane and DRS flap;
   - the louvres on the tops of the front fenders;
   - the vents behind the front wheel arches;
   - the side intakes ahead of the rear wheels;
   - the front splitter and side flaps;
   - the rear diffuser and the vents in the rear wheel arches.

   **Gate 3.**
4. **Wheels and brakes:** the staggered tyres with a proper sidewall profile, the forged centre-lock wheel design, the discs and the calipers.
   **Gate 4.**
5. **Lights and details:**
   - four-point LED headlights and the full-width rear light bar;
   - mirrors, door handles, the exhausts, the screen surround, wipers and badging positions;
   - branding goes on the `branding` object only.

   **Gate 5.**
6. **Interior:** low detail, readable through the glass:
   - bucket seats and the roll cage (Clubsport package);
   - the dash, the steering wheel (as a separate object, `steering_wheel`, pivoting about its column) and the door cards.

   **Gate 6.**
7. **Materials, UVs, AO bake, decals.**
   **Gate 7:** studio renders (a neutral HDRI and a three-point light) in GT silver, guards red and Python green.
8. **Export** `game/cars/gt3rs/gt3rs.glb`: glTF binary, +Y up, modifiers applied, custom properties off, and no cameras or lights.

## Phase 2: in the game

1. **Import.**
   - Import settings: generate LODs, shadow meshes and lightmap UV2 off.
   - Map the materials to Godot `StandardMaterial3D`s:
     - **Paint:** clear-coat on, with metallic flake through metallic and roughness.
     - **Glass:** alpha.
     - **Lights:** emissive.
   - Make the paint colour an instance uniform or a per-car material override, so AI cars keep their own colours.
2. **Rig.** Replace `_build_body_visuals` and `_build_wheel_visuals` in `car.gd` with instancing the definition's model scene:
   - **Wheels:**
     - Each wheel follows its pivot, with suspension travel from compression.
     - Front wheels steer about the vertical axis; all wheels spin about X.
     - Discs spin; calipers steer but don't spin.
   - **Cockpit:** the steering wheel turns with the input, about 9–10× the road-wheel angle.
   - **Lights:**
     - **Brake lights:** emissive when the brake input is above 0.05.
     - **Reverse light:** emissive in reverse.
     - **Head and tail lights:** always on.
   - **Wing:** the flap stays fixed for now.
3. **Branding switch.** A single `show_branding` flag on the car definition hides the `branding` object and swaps the display name.
4. **Cameras.** Refit the chase camera distances to the real car. A bonnet camera and a cockpit camera are follow-ups.

### Checks
- **Wheels on the ground:** in a test, each visual tyre's lowest point is within 1 cm of its raycast contact point, at rest, under braking, and in a 1 g corner.
- **Spin and steer directions:** wheel spin matches the direction of travel at 50 km/h, and the steering direction matches the input.
- **Screenshots:** a new `game/tests/car_screenshots.gd` saves a studio turntable (8 angles), the car on track at the hairpin and on the main straight, and a 12-car grid.
- **Frame rate:** `game/tests/fps_bench.gd` with a 12-car race must hold above 100 fps (goal 120) fullscreen at 3456×2168 with vsync off. Report averages, 1% lows and the worst frame.
- **Import and scripts:** no Godot import warnings and no script errors.

**Final review:** the user drives it, with the screenshots and fps numbers attached.

## Later (not part of this plan)
- **Powertrain:** the real engine (9,000 rpm, 465 Nm curve, 7-speed PDK ratios), which needs another AI retune.
- **Wing:** DRS flap animation tied to the aero model, and an air-brake effect under braking.
- **Cameras:** cockpit and bonnet cameras.
- **Environment:** the art pass for track, terrain, sky and lighting. The car's look depends on reflections, so the environment pass should add a proper sky, reflection probes and screen-space reflections.
- **More cars:** each new car gets its own `CarDefinition` and follows this same process.
