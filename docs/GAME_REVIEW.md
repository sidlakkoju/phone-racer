# Game review: what a player sees

Reviewed on 2 December 2026 at HEAD 1455c24 plus the trackside asset pass v2 (`art/env/ASSETS.md`), default graphics tier, against Forza Motorsport, Gran Turismo 7 and the F1 series.

## How this was reviewed

- A 12-car race followed from a midfield AI car for one and a half laps, a frame every 1.75 s, through every camera view and both lighting presets, HUD on: `logs/review/lap/` (contact sheets `logs/review/sheet_0.jpg` to `sheet_5.jpg`; two 12-frame consecutive bursts `006_burst_*` and `030_burst_*`).
- The fixed reference shots and the new close-ups from `tests/env_shots.gd`, both presets, 2560x1440: `logs/env/assets_v2/after/`.
- A stationary-flicker measurement with `tests/flicker_probe.gd`: `logs/env/assets_v2/flicker/` (SMAA) and `flicker_taa/`.
- Stills only. Nothing here was judged on a moving image, so pacing, camera feel at speed and temporal stability in motion are marked "not verified" where they come up.
- Audio, handling and the phone controller were not reviewed.

`docs/GRAPHICS_MAX_SPEC.md` already covers the empty landscape and missing vegetation, car reflections and grounding, tyres and brakes, shadow grain, the flat golden hour, grass, curbs, run-off paint, gravel, far asphalt, motion blur and particles, glass, paint, tyre marks, haze and HDR. Those are not repeated. Where one of them matters more than its rank there suggested, it is listed under "Priority changes" at the end.

Kind: **A** asset, **E** engine setting or shader, **P** gameplay presentation (HUD, camera, race staging).

## Ranked by visible impact

### 1. The HUD is a developer console (P)

- **What a player sees:** eight panels cover about 40 % of the frame. A "Pair your iPhone" QR card about 470 px wide (of 2560) stays in the top-right corner for the whole race when no phone is paired. The bottom edge carries a one-line key legend that runs off the screen. The speed box prints downforce in kilograms and front balance. The watch panel prints the planner rate. The phone panel prints packet loss, the frame rate and the physics rate. The full 12-row standings table is always open. See `logs/review/lap/007_t007.5_cam0_l0.jpg`.
- **Against the references:** Forza and GT7 show position, lap, a small relative-gap list of three to five cars, a compact speed, gear and rev cluster in a corner, and a minimap. Everything sits on the frame edge with no opaque boxes, and the centre and lower-centre of the road stay clear. Here the speed box sits in the lower centre, directly over the road ahead in bumper view and over the car's own tachometer in the cockpit.
- **Fix:**
  - A race layout that is the default once the lights go out: position and lap top-left, last and best lap under it, five standings rows centred on the player, speed, gear and a rev bar bottom-right, minimap bottom-left, no panel backgrounds darker than 35 % alpha.
  - The QR card only on the menu and the grid, collapsing to a small "no phone" icon when the race starts.
  - Downforce, slip, wheel angle, planner text, packet statistics, frame rate and the key legend move to one debug overlay on a key.
  - In cockpit and hood views the speed box hides or shrinks to gear and speed only, because the car's own dial is on screen.
- **Cost:** none.

### 2. The racing line is a row of solid 3D chevrons (P)

- **What a player sees:** thick, opaque, saturated arrows standing on the road. In the bumper and cockpit views one chevron fills a third of the screen width (`logs/review/sheet_4.jpg`, bottom row) and the line is the brightest, most saturated object in every frame. It hides the surface, the tyre marks and the curb the player is aiming at, and at golden hour it is the only thing that is not dim.
- **Against the references:** a flat ribbon or small flat arrows lying in the surface, about a third of a metre wide, half transparent, starting several metres ahead of the car, with the colour change carrying the information. Most players run "braking only".
- **Fix:** a flat strip 0.3 to 0.4 m wide drawn in the road plane with alpha about 0.5, colour multiplied by scene exposure so it dims at golden hour, starting 6 to 8 m ahead and fading out over the last 20 m; a "braking zones only" option; the full line off by default above the easiest assist level.
- **Cost:** none, and it removes overdraw.

### 3. Automatic mesh decimation was eating the hand-built detail levels (E, fixed for furniture, open for cars)

- **What a player saw:** trackside objects that looked crumpled, masts that vanished and popped back, garage fronts that flickered. Godot's importer had `meshes/generate_lods=true` on every GLB, so the default tier (`mesh_lod_threshold` 1.0) simplified each hand-built detail level a second time: the tyre wall went from 5122 triangles to 70, the floodlight's far mesh lost its mast while its lamp surface stayed, and the pit building's panels collapsed through each other. The max tier (`mesh_lod_threshold` 0) never showed it, which is why reviews made in max missed it.
- **State:** off for all furniture since asset pass v2 (written by the build scripts).
- **Still open:** `game/cars/gt3rs/gt3rs.glb.import` and `game/cars/gt3rs/hd/gt3rs_hd.glb.import` still have it on. Opponent cars at 40 to 150 m should be checked for collapsing spoilers, mirrors and wheel spokes in the default tier, and the setting turned off there too if the car model has its own detail levels.
- **Cost:** none for furniture (the hand-built far levels are already small). For cars, whatever the hand-built levels cost; measure with 12 cars.

### 4. Shade is blue-black (E)

- **What a player sees:** in the sunny preset everything out of direct sun drops to a dark navy: the pit lane under the building (`logs/env/assets_v2/after/close_pit_building.png`), the pit wall facing the track, the inside of the grandstand, the shadow side of every car. Shadowed tarmac is roughly a fifth of the brightness of sunlit tarmac in the captures, and strongly blue. Real shade at midday is a neutral grey two to three stops down, lifted by light bounced from the ground and the building opposite.
- **Fix:** below the max tier there is no bounce light at all, so add the cheap substitutes: a ground-bounce term in the ambient (a hemisphere whose lower half is the average sunlit ground colour instead of black sky), ambient energy raised about 30 % with the sky's blue desaturated by a third in the ambient only, and SSAO strength lowered to match so creases do not go black.
- **Cost:** none.

### 5. The cockpit is the weakest view and probably the most used (A, P)

Priority raised from item 11 of the max spec: a player steering with a phone will sit in this view.

- **New findings:**
  - A pale, torn patch on the left A-pillar where it meets the roof (`logs/env/assets_v2/after/cockpit.png`, top left): broken normals or a hole showing the headliner.
  - No driver: no hands, arms or gloves on the wheel, so the wheel is a floating disc.
  - The wheel rim crosses the tachometer and the HUD speed box is drawn on top of both.
  - The interior is one dark value; the only readable detail is the red stitching.
  - The mirror is a light grey slab, which reads as a hole in the roof at golden hour.
- **Fix:** repair the pillar and roof mesh; add gloved hands and forearms that turn with the wheel (two skinned meshes, about 3000 triangles); raise the eye point about 4 cm and narrow the default field of view by about 6 degrees so the top of the wheel rim sits just under the dial; give the mirror a dark tint with a cheap fake reflection (sky colour gradient) until real mirrors exist.
- **Cost:** negligible.

### 6. Twelve copies of one car in plain colours (A, P)

- **What a player sees:** the grid is the same GT3 RS in twelve flat paints with no numbers, liveries, sponsor panels, windscreen banners or visible drivers. A pack reads as a toy set (`logs/review/sheet_1.jpg`).
- **Fix:** race numbers on doors and bonnet and a windscreen banner with the driver name from the standings (one decal atlas, one extra draw per car at most), four to six livery layouts as a mask texture multiplied with two team colours, and a helmeted driver bust in every car including the player's in exterior views. More car models is the real answer but a far larger job.
- **Cost:** under 0.2 ms.

### 7. Nobody is there (A)

- **What a player sees:** empty grandstand seats on race day, no marshals at the marshal posts, empty garages and pit wall stands, no vehicles, tents, trucks or cameras anywhere. The max spec's first item covers trees and terrain; this is the human layer, and it is what makes a Forza or F1 circuit look like an event.
- **Fix:** a crowd as instanced camera-facing cards in the grandstand rows (a few colour variants, 60 to 80 % occupancy, far level baked into the seat texture); two marshals per post; a pit crew figure and a tool cart in the open garages; a recovery truck, a medical car and a TV camera platform as three static props.
- **Cost:** about 2000 instanced cards and under 20 000 triangles of props; under 0.3 ms.

### 8. Surface boundaries are staircases (E)

- **What a player sees:** the edge between grass and gravel is a saw-tooth with steps about a metre long (`logs/env/assets_v2/after/close_tyre_wall.png`, foreground), and the turf strip behind the curbs ends in rectangular blocks (`logs/review/sheet_3.jpg`, top row). From the chase camera these edges are in the lower half of the frame in every corner.
- **Fix:** store the surface masks as distance values rather than hard indices and threshold them in the shader with a noise offset of 10 to 20 cm, or raise the mask resolution to 25 cm near the track; add a 30 cm blend band where gravel spills onto grass.
- **Cost:** none.

### 9. Low sun turns the road into noise (E)

- **What a player sees:** at golden hour, looking toward the sun from the bumper or cockpit, the asphalt highlight is a field of sparkling single pixels (`logs/review/sheet_4.jpg`, bottom row). It will crawl in motion (not verified).
- **Fix:** widen roughness from the variance of the normal map in the road and terrain shaders (the standard Toksvig or screen-space derivative method), and confirm the engine's screen-space roughness limiter is active for these custom shaders.
- **Cost:** under 0.1 ms.

### 10. Grime and occlusion read as dirt clouds and grain on clean surfaces (E)

- **What a player sees:** with the calmer v2 textures two engine-side effects are now the noisiest thing on the barriers. The world-space grime mask multiplies albedo by up to 32 %, which puts cloud-shaped dark patches across tyre-wall belts and concrete (`logs/env/assets_v2/compare/close_tyre_wall.jpg`). The shaded faces of the Armco carry a fine dot pattern from low-quality half-resolution SSAO or the soft-shadow filter (`logs/env/assets_v2/compare/crop_armco.jpg`).
- **Fix:** grime strength 0.15 for barriers and 0.12 for buildings, applied to roughness as well as albedo; SSAO one quality step up or one more blur pass in the default tier.
- **Cost:** grime none; SSAO about 0.3 ms.

### 11. The first corner is a queue (P)

- **What a player sees:** on lap one the field enters the first hairpin at 12 to 50 km/h nose to tail and stays bunched for several corners (`logs/review/sheet_1.jpg`, middle row: 50, 23 and 12 km/h). It looks like traffic, not a race start.
- **Fix:** outside the scope of this review to prescribe (AI code). Flagged because it is the first twenty seconds of every race.

### 12. Trackside scale and placement oddities (A, P)

- 33 m floodlight masts stand a few metres from the track edge inside the run-off, where a real circuit has them behind the barriers and spectator banks. They dominate every corner view (`logs/env/assets_v2/after/hairpin_chase.png`).
- The flags by the main straight are 2.4 m long on 8 m poles directly behind the catch fence and read as oversized.
- The pit-lane tarmac stops about 2 m short of the garage doors. Asset pass v2 covers the gap with a concrete apron on the building; the terrain paint should still reach the wall.
- **Fix:** move floodlights to at least 12 m behind the barrier line and halve their number on the infield; flags to 1.5 m on 6 m poles or moved to the grandstand roof line.
- **Cost:** none.

### 13. Small things that flicker when standing still (A, E)

- **Measured after v2:** no filled z-fighting areas remain at the pit garages, pit lane, grandstand, Armco or floodlights (`logs/env/assets_v2/flicker/*_heat.png`). What still changes between frames with a sub-millimetre camera move: catch-fence cables and mesh, grandstand seat rows, and the LED dot pattern of the pit-wall timing screens.
- **Fix:** screens need mipmapped emission with the dot mask fading out beyond about 15 m; fence and seats are an anti-aliasing matter and belong to the temporal AA work in progress.
- **Cost:** none.

### 14. Minimap and standings styling (P)

- The minimap is an opaque dark disc about 460 px across (of 2560). A thin outline of the track with dots, no disc, at two thirds of the size, does the same job.
- The gap column shows a small positive number on every row ("+0.9", "+0.4"), and it is not clear from the screen whether that is the gap to the leader or to the car ahead. A gap relative to the player, negative ahead and positive behind, is what the references show.
- **Cost:** none.

## Priority changes to items in the max spec

- **Car grounding (spec item 2, contact blobs) and shadow grain (item 4):** with the furniture now solid, the car is the object that looks pasted on: a ragged, blocky shadow with a light gap under the sills (`logs/env/assets_v2/after/car_closeup.png`). The contact blobs and one step of shadow filter quality should come into the default tier before any max-tier work.
- **Paint (item 13):** the player's car reads as grey primer in every chase frame. The clearcoat change is free and affects the object at the centre of the screen for the whole game. Move it to the top of the car list.
- **Run-off camouflage and gravel moiré (item 7):** unchanged in content, but from the overhead and far-chase views these are now the largest "old game" signal left in the frame after the furniture fix.
- **Golden hour (item 5):** still a flat dusk. With the racing line dimmed (item 2 here) the preset will look darker still, so the sky replacement should not wait for the max tier.

## What already holds up

- The main straight in the sunny preset: pit building, grandstand, gantry, fence and the sky together are convincing from the grid.
- Asphalt close to the car, the painted grid and the baked rubber.
- The start-light sequence on the gantry matching the HUD.
- Frame rate in the capture (the HUD's own counter, 12 cars, 2560x1440 window, another agent's benchmarks running at times): mostly 100 to 120 fps, with single readings near 70 just after a camera change.
