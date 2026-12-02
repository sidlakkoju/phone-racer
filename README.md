# Phone Racer

A racing game for the Mac, driven by an iPhone held like a steering wheel. See [PLAN.md](docs/PLAN.md) for decisions and build order.

Current stage: **racing against AI**. A grey-box raycast car on a proving ground and race track, driven by the phone (or keyboard), with live tuning, sound, haptics, and AI opponents at five skill levels.

## Layout

One repository holds both halves of the game and the tools that connect them.

- `game/` Godot 4.7 project: the Mac game.
  - `scenes/drive.tscn` is the main scene; `scenes/telemetry.tscn` is the link-quality screen.
  - `scripts/car/` holds the car node (`car.gd`, which does the wheel raycasts and gets its forces from the Rust car model), its tunable values (`car_tuning.gd`) and the chase camera.
  - `scripts/input/` receives controller packets and shapes phone tilt into steering.
  - `scripts/pairing/` draws the pairing QR code.
  - `scripts/tuning/` lists the tunable values (`tuning_schema.gd`) and answers tuning commands from the phone.
  - `scripts/world/` builds the test ground and the race track.
  - `scripts/ai/` holds the racing line (`racing_line.gd`, cached in `ai/racing_line.tres`), the car's grip and power limits, the skill levels, and `ai_driver.gd`, a read-only view of a native AI driver.
  - `scripts/race/` wraps the native race director: grid, start lights, laps, positions and results.
  - `tuning/` holds saved tuning (written by the in-game panel).
  - `tests/handling_test.gd` runs scripted handling tests headless; `tests/ai_test.gd` runs AI races headless and prints lap times, contacts, overtakes and more.
- `sim/` Rust simulation core shared by the game and the tuner.
  - `core/` the car model, track, racing line, skill levels, AI driver and race director, with parity tests against Godot (`cargo test --release`).
  - `godot/` the GDExtension the game loads (`NativeCar`, `NativeTrack`, `NativeRace`).
  - `tune/` the native per-track AI tuner (`racer_tune`).
- `controller/` Swift controller app. `project.yml` is the XcodeGen spec; the `.xcodeproj` is generated from it (`cd controller && xcodegen generate`) and is not checked in.
- `docs/PLAN.md` holds decisions and build order.
- `tools/fake_phone.py` sends fake controller packets and reports round-trip time; `--still`, `--orbit DEG`, `--orbit-pitch DEG`, `--zoom FACTOR`, `--glance`, `--lock` (with `--unlock-at S`), `--short` (the older 40-byte packet), `--rear-view-at S` and `--reset-view-at S` exercise the camera controls.
- `tools/install_phone.sh` builds, installs and launches the app on a connected iPhone.

## Running

Build the native library once, and again after changing anything in `sim/` (needs Rust; the first build takes a few minutes):

```bash
tools/build_native.sh
```

Mac:

```bash
godot --path game
```

While no phone is connected, the game shows a pairing QR code. Scan it with the app's Pair button or the iPhone Camera app.

The car starts on the race track. Keys: WASD or arrows drive, R resets the car where it is, T goes to the track start, G goes to the open test ground, C changes camera, B toggles the chase view, dragging with the left mouse button looks around (the right button glances and springs back on release), the scroll wheel or a trackpad pinch zooms, X resets the view, M switches the minimap between the car-centered view and the whole-track overview, Tab opens the tuning panel, F1 toggles the wheel diagnostics, [ and ] follow the previous or next car by race position, `\` goes back to your own car, O shows or hides the AI planner overlay, H starts an AI hot lap (Shift+H at the Race group's AI level).

Look back: hold Q (or Look back, top left in the phone app) to see behind the car, and let go to look ahead again; it switches the moment you press and release: in the third-person views the camera swings round in front of the car and looks back over it at the cars following, and in the cockpit, hood and bumper views it switches to a wide rear camera on the back of the car, like a backup camera. Cameras: C (or View in the phone app) cycles Chase, Far chase, Hood, Cockpit and Bumper. Cockpit is the driver's view in the GT3 RS (left-hand drive, eyes about 1.03 m above the ground, 56° vertical field of view) with the dashboard, the turning steering wheel and a working tachometer in frame: the needle follows the engine with a little inertia and shows the limiter bounce, and the dial's display shows the gear and speed. The head follows the body with damped roll and pitch, shifts a few centimetres under braking, acceleration and cornering, and looks slightly into corners. In the cockpit your own cabin casts shadows and your own glass is hidden, and the sun's shadows are hard-edged (the soft-shadow filter over a screen full of nearby cabin surfaces costs about a third of the frame rate). Cars without a modelled cabin (the Classic) skip the Cockpit view. Bumper sits just ahead of the nose. B jumps to the chase view from any view; press it again to go back. Looking around works in every view, from that view. In Chase, Far chase and Overhead the camera orbits the car (all the way round, and from just above the road to nearly overhead) at that view's distance. In Cockpit, Hood and Bumper it turns in place: in the cockpit you turn your head from the driver's seat, up to 165° either way (over your shoulder to the rear window, leaning in a little as you look back), about 29° up and 45° down, with the eyes pivoting around the neck rather than the camera swinging outside the car. The view stays where you leave it, following the car. Zooming changes the orbit distance (from 3.2 m to 30 m from the car, and at most 2.5 times further out than the view's own distance) or, in Cockpit, Hood and Bumper, narrows the field of view up to 4 times. On the Mac, drag with the left mouse button to look around and use the scroll wheel or a trackpad pinch to zoom (zooming counts as looking around, so X resets it). In the phone app, the Look around button sits at the top right, above the throttle: hold it with one finger and drag with another below the Pause and Rewind buttons, and pinch there with two fingers to zoom. For a quick glance while driving, slide the finger that holds Look around sideways or up instead: the view springs back when you lift it. To keep look-around on, slide from Look around down to the lock under it, like locking video recording in the iOS Camera app: the button turns solid cyan and says Locked, the middle panel gets a cyan frame, and one finger dragging there looks around and two fingers pinch to zoom, with no finger needed on the button, so both thumbs stay free for the pedals. Taps on the middle panel's buttons still work while locked. Tap the Locked button to unlock; the view stays where it is. X (or Reset view) returns to the forward view of the current mode and resets the zoom; pressed again it returns to the default chase view. The pedals keep working while you look around. Camera controls also work while paused.

Racing line: V (or the road button in the phone app) shows or hides the racing line: raised chevron arrows every 2 m for 250 m ahead, growing slightly with distance so they stay readable near the horizon. Their colour compares your current speed with the target speed along the line: green where you can keep accelerating, yellow where you should lift, and red where you need to brake. The faster you arrive, the earlier the red starts.

Pause and rewind: P pauses and resumes. Hold Backspace to rewind up to 30 seconds (it speeds up after two seconds); when you let go the game stays frozen at that moment until you press the throttle, so you can retake a corner. The phone app has the same controls: a Pause button and a "Hold to rewind" pad, plus a pause menu with Resume, Restart race, Free drive and Tune. Rewind restores the whole simulation, AI included, so the replay from a rewind point is identical until you drive differently.

Cars: the default car is a Porsche 911 GT3 RS (992) with the real car's dimensions: 2.457 m wheelbase, 1.630 m front and 1.582 m rear tracks, 20" front and 21" rear wheels, 1,450 kg with 39% of the weight on the front. The drivetrain follows the real car: a 4.0-litre naturally aspirated flat-six with 465 Nm at 6,300 rpm and 525 PS at 8,500 rpm (a measured-shape torque curve, `torque_curve` in rpm/Nm pairs scaled by `peak_torque`), a 9,000 rpm limiter, the 7-speed PDK ratios (3.75, 2.38, 1.72, 1.34, 1.11, 0.96, 0.84, final drive 4.27) with near-seamless 60 ms shifts, launch control at 5,500 rpm and traction control that works from standstill. It also has rear-axle steering: below 50 km/h the rear wheels turn up to 2° against the fronts (a 25 cm shorter virtual wheelbase for slow corners) and above 80 km/h they turn with them (50 cm longer, for stability); `rear_steer_low` and `rear_steer_high` in the Steering group set the ratios. Against Porsche's and Car and Driver's figures (0–100 km/h 3.2 s, 0–200 km/h 10.6 s, a quarter mile in 10.9 s at 127 mph, 296 km/h, 1.16 g on the skidpad), the game's car does 0–100 in 3.5 s, 0–200 in 10.6 s, the quarter mile in 11.3 s at 129 mph, 296 km/h and 1.15 g at tyre grip 1.30, the GT3 RS default; `cargo run --release -p racer_core --example gt3rs_check` (in `sim/`) prints these. The Classic keeps its old engine and grip. The previous car is still there as the Classic. Pick the car and its paint in the Car group of the tuning panel (`car`: 0 GT3 RS, 1 Classic; `paint`: GT Silver, Guards Red, Python Green, Shark Blue, Black, White, Lava Orange, Racing Yellow, Gentian Blue, Arctic Grey, Ruby Star, Miami Blue). In a race every AI car takes the next colour in the palette, so no two of the 12 cars match. Each car is a `CarDefinition` in `game/cars/<id>/` (its factory tuning, model, paints and whether to show branding), its tuning is saved to `game/tuning/<id>.tres`, and its AI tunes live in `game/ai/<id>/`. The GT3 RS model plan is in [docs/cars/GT3RS_PLAN.md](docs/cars/GT3RS_PLAN.md).

Aerodynamics: the car has GT3 RS-level downforce: about 410 kg at 200 km/h and about 860 kg at 285 km/h, set 33% front on the GT3 RS (45% on the Classic), so fast corners grip noticeably harder than slow ones (about 1.0 g at 60 km/h, 1.3 g at 250 km/h). The front downforce pushes at the front axle and the rear at the rear axle, so the Tune sheet's `downforce_front` and `downforce_rear` (kg at 200 km/h) set the high-speed balance: more rear is more stable, more front turns in harder. Each wing adds drag (the rear wing costs more), so more wing means a lower top speed. Downforce also follows ride height: when the nose dips under braking the front gains and the rear loses, which moves the balance forward on corner entry, and if the nose drops more than 4 cm below its normal ride height the front loses grip suddenly (front-wing stall). `aero_ride_sensitivity` scales this effect (0 turns it off). Following another car closely in a race (within 40 m and roughly in line) costs up to 30% of front downforce and 10% of rear, so you understeer through fast corners behind someone but still get their slipstream on the straight, and the AI drives slower through corners when it is in another car's wake. The HUD shows the live downforce and front share above the speedometer. The downforce does not add to the tipping risk: it raises the load on the tyres and their grip together, so the car corners harder at speed without rolling over. `cargo run --release -p racer_core --example aero_check` (in `sim/`) prints downforce, top speed, braking and cornering grip for the old car, the Classic and the GT3 RS.

Racing: press L (or the flag button in the phone app) to start a race from a grid with start lights. Esc ends it. The Race tuning group sets the AI level (1 Rookie, 2 Amateur, 3 Pro, 4 Expert, 5 Alien), the number of opponents (0–11) and the laps. After a practice lap the lap panel shows which AI level matches your pace. In a race, R puts your car back on the track where it is.

Watching the AI: in a race, [ and ] (or the binoculars button in the phone app; long-press it for Previous car, My car and the planner overlay) move the camera to the next car by position, AI or your own, and `\` comes back to your car. Every camera view works on the followed car, including the GT3 RS cockpit and orbit, and the minimap centres on it. The HUD's Watching panel shows the car's name, position and AI level, its speed against the planner's target speed, its live steering, throttle and brake, and what the planner is doing: attacking someone and on which side, defending a side, following someone, evading, or which lane it is aiming for. H (or AI hot lap in the phone's flag menu) puts a solo Alien car on the track with the camera following it and the planner overlay on; press H again for the next level down, Shift+H (AI hot lap at race level) uses the Race group's AI level, and Esc ends it. Your own car waits on the test ground meanwhile. The hot lap panel shows the running lap time, last and best lap, the level's reference lap, and from the second timed lap a live delta to the car's best lap. O (Show planner in the binoculars menu) toggles the planner overlay for the followed car, described under AI opponents; with it on, C also offers an Overhead view that shows the whole plan. Spectating doesn't change the sound: you still hear your own car.

Tuning from the phone: tap Tune in the app. Sliders and +/− apply live; swipe a row for its default; Save writes to `game/tuning/`. The teleport menu jumps to the track or the test ground. From a terminal, `python3 tools/tune_cli.py` lists values and `--set NAME VALUE` changes one.

Tuning panel: ↑↓ select, ←→ adjust (Shift ×10, Option ×0.1), Backspace restores the default, Enter saves to `game/tuning/`.

Handling test (prints 0–100, braking distance, cornering grip and more):

```bash
godot --headless --fixed-fps 120 --path game --script res://tests/handling_test.gd
```

AI races (headless, much faster than real time). `MODE=solo` runs one car; `BOT=<level>` adds a stand-in player that brakes for traffic but otherwise ignores the AI; `HITS=1` prints every contact and off-track:

```bash
cd game && LEVEL=3 CARS=7 LAPS=3 godot --headless --fixed-fps 120 --path . --script res://tests/ai_test.gd
```

Rebuild the cached racing line after changing the track:

```bash
godot --headless --path game --script res://tests/ai_line_build.gd
```

Graphics: a photographic sky with matching sun (two lighting presets, chosen in the tuning panel's World → lighting row and saved with the race settings: 0 is a sunny afternoon, 1 is golden hour), image-based lighting and sharp sky reflections from the same photograph, depth haze, AgX tonemapping, soft four-split sun shadows (the landscape casts them too), screen-space ambient occlusion, bloom, and MetalFX temporal anti-aliasing from 77% resolution (FSR 2 off Apple hardware), with trackside detail levels that cross-fade instead of popping. The track has layered asphalt with repairs, a rubbered racing line, marbles and skid marks, live tyre marks from every car, painted lines and grid boxes, raised ridged curbs with astroturf behind, gravel traps on the fast corners, painted tarmac run-off at the hairpins, and mown, long and dry grass, dirt and rock on the hills. Trackside furniture is placed by rules from the track geometry: Armco, tyre walls behind the gravel and at the end of the run-off, concrete walls with catch fence along the main straight, a pit wall, pit building and pit lane, grandstands, a start gantry whose five lights follow the race countdown (the HUD shows the same lights), braking and corner boards, sponsor boards, marshal posts whose light panels turn yellow while a car is off nearby, floodlights that are lit at golden hour, and waving flags. Barriers and buildings have collision (details in [docs/TRACKS.md](docs/TRACKS.md) and [docs/ENVIRONMENT_PLAN.md](docs/ENVIRONMENT_PLAN.md)). The full-resolution skies (16K and 20K, BC6H) and surface textures (2K–4K, BC7) are not in git: `tools/env/build_env_assets.sh` downloads the CC0 sources into `art/env/source/` and builds them into `game/env/hd/` (sky stats and the sun direction come from `sim/envbake`); without them the game uses the small committed versions in `game/env/sky/` and `game/env/surfaces/`. The furniture models (`game/env/hd/*.glb`, built from `art/env/*.blend`, see `art/env/ASSETS.md`) are also not in git; without them the same layout, with the same collision, is drawn as plain boxes. `FURNITURE=0` leaves the furniture out and `FURNITURE_HD=0` forces the boxes. Every rendering switch (anti-aliasing and its temporal upscaler, render scale, filtering, shadow atlas, splits and their positions, distance, bias and filter quality, the soft sun penumbra, SSAO, SSIL, SDFGI, SSR, reflection probes, sky reflection size, glow, fog, surface detail distances, detail-level ranges) is one key in the tier tables of `scripts/world/graphics.gd`: `low` and `medium` for weaker devices (60 fps target, not yet tested on a phone), `default` (the look described above) and `max` (every feature at full quality regardless of cost: 16K soft shadows, SDFGI, SSIL, SSR, a reflection probe that follows the watched car, MetalFX temporal anti-aliasing at native resolution, three times the detail-level ranges). The tier is chosen in the tuning panel's World → graphics row (0 low, 1 medium, 2 default, 3 max), saved with the race settings and applied live, or with `GFX_TIER=low|medium|default|max`, which wins over the saved row; the measured cost of each tier and switch is in section 7 of [docs/ENVIRONMENT_PLAN.md](docs/ENVIRONMENT_PLAN.md). `GFX_SET=key=value,…` overrides any key on top of the tier for testing, as do the older `GFX_AA=smaa|taa|taa_fxaa|taa_smaa|msaa|fxaa|metalfx|fsr2|none`, `GFX_SCALE`, `GFX_OFF=ssao,glow,fog,soft,splits,shadow`, `GFX_ON=ssil,ssr`, `GFX_SOFT_Q`, `GFX_SSAO_Q` and `GFX_SHADOW_DIST`. `tests/env_shots.gd` renders the fixed reference shots for both presets (`OUT=… godot --path game --script res://tests/env_shots.gd`, `ONLY=` to pick some), including the start gantry, a braking zone, a fast corner, an Armco run, the catch fence at 60 and 200 m, the turf behind the curbs and the pit area from above; `tests/furniture_shots.gd` renders the start-light sequence, the marshal panels, the floodlights in both presets and the flags; `tests/wall_hit.gd` drives a car into each barrier type and prints how it behaves. The frame-rate standard is 120 fps mid-race with 12 cars, fullscreen at the MacBook Pro's native resolution (100 fps is acceptable where 120 would cost visible quality, and 60 fps including 1% lows is the floor; `LIGHTING=1` measures golden hour, `RES=3456x2168 WINDOWED=1` measures in a native-size window when fullscreen is not possible, for example while the screen is locked, and the report includes the GPU time when the driver provides it, which Metal does not; `ABLATE=road,terrain,…|hidecars|hidefurniture` flattens or hides parts of the scene, `CPUPROBE=1` adds script and physics time per frame and `FRAMELOG=file.csv` logs every frame against the track position. Per-pass GPU costs come from Xcode's Metal System Trace; the method, the breakdown and the current numbers are in the frame-rate pass section of [docs/ENVIRONMENT_PLAN.md](docs/ENVIRONMENT_PLAN.md). On the M1 Max the chase view now runs at 70 fps with 1% lows of 63 and the cockpit at 77–78 with 1% lows of 67–68, so the 60 fps floor holds in every driving view but 100 and 120 are not reached; `tests/flicker_capture.gd` records frame sequences of a floodlight approach, the garages, the catch fence and a race for checking flicker and popping):

```bash
cd game && godot --path . --script res://tests/race_fps.gd
```

`CAMERA=3` measures the race from the cockpit. `tests/camera_screenshots.gd` renders every camera view in a race and drives the rear-view, orbit, glance and reset controls through real UDP packets (`PHONE_RACER_PORT=47811 godot --path game --script res://tests/camera_screenshots.gd`, images in `logs/camera_v2/`), including looking around the cockpit, hood and bumper, orbiting and zooming the chase, far chase and overhead views, and resetting each; `tests/camera_probe.gd` prints the camera's state twice a second in a headless game, so `tools/fake_phone.py` can drive it (`cd game && CAMERA=3 PHONE_RACER_PORT=47801 godot --headless --path . --script res://tests/camera_probe.gd`, then `python3 tools/fake_phone.py --port 47801 --still --lock --orbit -120 --zoom 2`); `tests/tach_closeup.gd` renders the tachometer at set revs and logs the needle against the engine through a run to the limiter.

Link-quality screen:

```bash
godot --path game scenes/telemetry.tscn
```

iPhone (first time):

1. Plug the iPhone into the Mac and tap Trust on the phone.
2. On the iPhone, turn on Settings → Privacy & Security → Developer Mode (it restarts).
3. Run `tools/install_phone.sh`.
4. On the iPhone, trust the developer: Settings → General → VPN & Device Management.
5. Open Phone Racer, allow Local Network and Camera access, and scan the QR code on the Mac. Long-press the status line to type an IP instead.

Free signing expires after 7 days; rerun the install script to refresh it.

Holding the phone in landscape snaps the steering center to the nearest 90°. Tap Center to set the current tilt as straight ahead.

To record every packet for analysis, launch with a log path and summarize it afterwards:

```bash
PHONE_RACER_LOG=$PWD/logs/packets.csv godot --path game
```

```bash
python3 tools/analyze_log.py --last 60
```

Only one phone drives at a time: while a sender is active, packets from any other address are ignored and counted on screen.

Without a phone:

```bash
python3 tools/fake_phone.py --seconds 10
```

## Protocol (v1, UDP, little-endian)

Phone → Mac, 44 bytes (32 or 40 from older apps), about 100 per second:

| Offset | Type | Field |
| --- | --- | --- |
| 0 | u16 | magic `0x5052` |
| 2 | u8 | version `1` |
| 3 | u8 | type `1` (input) |
| 4 | u32 | sequence number |
| 8 | u64 | phone time, µs |
| 16 | f32 | steering tilt, radians (clockwise positive) |
| 20 | f32 | throttle 0–1 |
| 24 | f32 | brake 0–1 |
| 28 | u32 | buttons (bit 0: reset car, 1: pause, 2: rewind, 3: rear view, 4: reset camera, 5: orbit held, 6: orbit is a glance, 7: next camera view, 8: look back held) |
| 32 | f32 | orbit yaw, radians since the orbit hold began (positive swings the camera clockwise seen from above); optional |
| 36 | f32 | orbit pitch, radians since the orbit hold began (positive raises the camera); optional |
| 40 | f32 | orbit zoom, pinch scale since the orbit hold began (1 unchanged, above 1 zooms in: closer orbit or narrower field of view); optional |

The packet is 44 bytes from the current app. The Mac also accepts the older 40-byte packet (no zoom) and 32-byte packet (no orbit), and older Macs read only the fields they know, so either side can be updated first. Bits 3, 4 and 7 act on their rising edge. While bit 5 is set the Mac applies the change in the orbit fields since the previous packet (the zoom as a ratio), so a lost packet loses no motion; when bit 5 clears, the view stays where it is unless the last held packet had bit 6 set, in which case it returns to the view from before the hold. In Cockpit, Hood and Bumper the yaw and pitch turn the camera in place (positive yaw looks right, positive pitch looks down) instead of orbiting. A locked Look around button simply keeps bit 5 set, without bit 6, until it is unlocked.

Sound is synthesized by the game itself. The engine is synthesized live on the audio thread in Rust (`sim/core/src/engine_audio.rs`): it tracks crank angle per sample and fires each cylinder with small cycle-to-cycle variation through fixed exhaust pipe and formant resonances per bank, a separate intake path whose resonance opens up above about 5,600 rpm, flow noise and valvetrain ticks, so the harmonics sweep through fixed resonances as the revs rise and the sound never loops. It was tuned by measurement against recordings of the real GT3 RS. Effect loops (tyres, wind, road, impacts) are rendered at startup on background threads (`game/scripts/audio/`). Everything is driven by the same cues the haptics use. The Sound and Engine sound tuning groups adjust levels and engine character (engine changes apply live). Each car has its own engine character (`game/cars/<id>/engine_sound.tres`, saved per car to `game/tuning/engine_<id>.tres`): the GT3 RS is a flat-six with even 120° firing and a slight bank offset, sharper pulses and an induction howl and upper-harmonic `scream` that grow with revs to 9,000 rpm; the Classic keeps its cross-plane V8 burble. Opponents are heard in 3D: a native binaural mixer (`sim/core/src/spatial_audio.rs`) renders every rival's engine, tyre squeal and road noise relative to the camera, with interaural time and level differences, head shadow, a pinna model and a darker sound for cars behind you, distance loss and air absorption, and Doppler from their closing speed. It works best on headphones. Sound follows the camera: when you watch another car you hear that car up close and every other car, yours included, in the 3D mix, and the followed car is panned, darkened from the front and quieter with distance relative to the camera (turn your head in the cockpit and the engine moves to that side). `opponent_volume` sets their level, and `tests/spatial_demo.gd` renders a demo of a car circling the listener and then overtaking. Offline renders of test scenarios go to `logs/audio/`:

```bash
godot --headless --fixed-fps 120 --path game --script res://tests/audio_render.gd
```

Haptics: the Mac sends a type `5` message about 60 times a second to the active phone: a 4-byte header, then an 92-byte payload of cues already scaled by the Haptics tuning group (steering weight, understeer, front/rear slip, wheelspin, lock, curb and curb frequency, grass, road, rpm, engine, bump/landing/shift counters and amounts, flags). The cues come from `game/scripts/car/car_feedback.gd`, which the sound uses too. `python3 tools/haptics_probe.py` drives a game and prints them (run a second headless game with `PHONE_RACER_PORT=47801 godot --headless --path game` to avoid disturbing the real one).

Tuning messages share the 4-byte header (magic, version, type) followed by UTF-8 JSON. The phone sends type `4` commands (`schema`, `values`, `set` with `i` and `v`, `default`, `defaults`, `save`, `goto` with `to`: `track`, `ground`, `race`, `hotlap` or `hotlap_level`, `racing_line`, `watch` with `dir` 1 or −1 for the next or previous car and 0 for your own, `overlay`), and the Mac answers each with a type `3` message holding the values (and the full row list for `schema`). Older Macs ignore the commands they don't know. The Mac's state message to the phone also carries `watching` (the followed car's name, empty for your own), `overlay` and `hot_lap`.

Mac → phone, 24 bytes, one per input packet:

| Offset | Type | Field |
| --- | --- | --- |
| 0 | u16 | magic `0x5052` |
| 2 | u8 | version `1` |
| 3 | u8 | type `2` (echo) |
| 4 | u32 | echoed sequence number |
| 8 | u64 | echoed phone time, µs |
| 16 | u32 | time the Mac held the packet, µs |
| 20 | u32 | reserved |

The Mac keeps only the newest packet by sequence number and drops older ones. A gap of more than 250 ms, a new sender address, or a large backwards jump in sequence starts a new session.

## AI opponents

The AI and the track's elevation are tuned for the car as saved in `game/tuning/car_tuning.tres` (tyre grip 1.15 by default; the Tune sheet goes from 0.5 to 1.7, since above that the car grips harder than it can resist rolling and tips over, first in the track's compressions), so retune with `tools/tune_track.sh` after changing the car.

Every AI car is the same car as yours, driven only through steering, throttle and brake, with the same assists and grip. Levels change how close to the limit it drives, braking strength, consistency, mistakes, reaction and racecraft, not the car.

- **Racing line:** computed once per track by searching for the fastest line under the car's grip and power limits, then stored with speed profiles for nearby parallel lanes.
- **Planner (5–10 times a second):** picks a path through a grid of lanes ahead (about 11 m between rows, 2 m between lanes). It weighs time lost against the racing line, predicted collisions with other cars, and defending the inside before a corner, and commits to its previous choice so it does not weave.
- **Overtaking:** a car with a run on the one ahead commits to a side (usually the inside of the next corner), sits in the tow until shortly before the braking point, then pulls out. It aborts and tucks back in if it is not overlapping by the braking point. Cars within 40 m behind another get a slipstream (less drag and a tow); you get it too.
- **Defending:** at most one move per corner, only against a car that is closing, never under braking, released at turn-in, and always leaving a car's width.
- **Lap 1:** cars hold their grid lane through turn 1 and do not attack or defend until the field has spread out.
- **Racecraft rules:** the car behind is responsible for avoiding the car ahead; a car alongside keeps its lane, so nobody squeezes it; a defender picks one side once per straight; a pass is only taken if the speed plan can make the corner. The AI gives the player extra room.
- **Driving:** steering measures the car against its own planned path in world space (robust in tight hairpins) and combines path curvature, lateral and heading correction, and yaw-rate feedback, never asking the front tires for more than their peak slip angle. Throttle and brake follow the speed plan within a grip budget, back off when the rear slides, follow the car ahead using its upcoming braking, and evade a car closing in from the side. The pedals behave like a driver's feet: presses ramp in (about 0.17 s to full throttle, 0.07 s to full brake, faster in an emergency), releases are quick (about 35 ms off the throttle, 50 ms off the brake), and one pedal is fully released before the other is used. When a new plan arrives mid-blend it continues from the speed the car was actually following, and other cars fade in and out of the following logic by how much they overlap sideways rather than switching on and off, so the AI does not flick between throttle and brake. Set the race director's `bot_level` (1–5) to let the AI drive your car too; `tests/race_fps.gd` uses it.
- **Planner overlay (O):** draws the followed AI car's latest plan on the track, just above the road, rebuilt each time the planner replans (5–10 times a second). The lattice: each node is a disc at its world position, larger and pale cyan where it's cheap, shrinking through blue to small magenta as its cost rises above the cheapest node at that station (log scale, so a predicted collision stands out from a small time loss). Unusable nodes are hidden, nodes the search couldn't reach are faint, and nodes fade with predicted arrival time. Thin faint lines are the edges the search considered (consecutive stations within the lateral step limit, from reachable nodes). Lines across the lattice mark predicted arrival every 0.5 s, labelled every second, so where the marks bunch up the car will be slow. The chosen lattice nodes have white rings and are joined by a thin bright line, and the smoothed path the car steers along is a wide ribbon. Both are coloured on the racing line's gradient by the planned longitudinal acceleration a = v dv/ds: green where the car will accelerate (1.2 m/s² or more), yellow where it holds speed or lifts, orange to red as braking reaches 9 m/s². The speed for this comes from the planner's speed plan (`plan_v`), limited by how hard the car can accelerate from its speed when it planned, since `plan_v` itself is only the speed limit along the path. Everything the car has already passed fades out. The data comes from `NativeRace.planner_view` as one packed array per new plan (`sim/core/src/plan_view.rs` describes the layout); building the meshes takes about 0.4 ms per plan.

The skill levels are calibrated automatically against the track's AI-optimal lap (Rookie 15%, Amateur 10%, Pro 6%, Expert 3% off; Alien at the optimum), and can be fractional, such as 3.5. Within a race each car's pace varies a little below its level's limit so that there is a field to race. See [docs/AI_TUNING.md](docs/AI_TUNING.md) for how a track is tuned.

Every lap you drive is saved to `logs/laps/` (position along the track, lateral offset, speed, surface, inputs), which is how the AI's pace was compared with a human's.

Tracks have elevation: the generator lays each track over a gentle landscape and shapes it to real-circuit rules (limited gradients, crests gentle enough that the car stays planted, sharper compressions, a flat start/finish, banking). The current track has a compression and climb right after the main straight and a banked corner at the top of the hill. Details in [docs/TRACKS.md](docs/TRACKS.md).

Per-track AI tuning is automatic and needs no LLM: `tools/tune_track.sh` seeds a minimum-curvature line, evolves the racing line, per-corner speed and braking, and driving gains with ghost cars driving real laps in the native simulation (about 70 seconds on an M1 Max, or about 4 minutes with `GEN_SCALE=3` for a few tenths more), calibrates the levels, and installs `game/ai/track_tune.tres`. Details in [docs/AI_TUNING.md](docs/AI_TUNING.md).

## Credits

Third-party assets and their licences are listed in [CREDITS.md](CREDITS.md).
