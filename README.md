# Roadster Racing

Roadster Racing is a racing simulator for desktop, iPhone and the web. You can steer with an iPhone held like a wheel. You race a Porsche 911 GT3 RS against up to 11 AI opponents on a generated circuit, with live tuning, synthesized engine sound, 3D audio and haptics on the phone.

## Desktop downloads

[Linux x86-64](https://github.com/sidlakkoju/roadster-racing/releases/download/desktop/Roadster-Racing-Linux-x86_64.zip) · [Windows x86-64](https://github.com/sidlakkoju/roadster-racing/releases/download/desktop/Roadster-Racing-Windows-x86_64.zip) · [macOS 14+ universal](https://github.com/sidlakkoju/roadster-racing/releases/download/desktop/Roadster-Racing-macOS.zip) · [SHA-256 checksums](https://github.com/sidlakkoju/roadster-racing/releases/download/desktop/SHA256SUMS)

Extract the full ZIP before launching Roadster Racing. Keep the executable, pack and native library together. Check the [release notes](https://github.com/sidlakkoju/roadster-racing/releases/tag/desktop) for the signing and notarization status of the current Mac build. Fresh desktop installs use **Settings → Graphics → Quality → Auto**. Auto starts at Ultra RT on Vulkan drivers with ray queries and adjusts quality during races to target 60 FPS. Choose a named preset to keep quality fixed. Resolution changes the window size in windowed mode and the scene output in fullscreen, keeping the HUD at native resolution. If Auto still falls below 60 FPS at Low, select a lower resolution. Saved settings and explicit graphics overrides take priority.

The [Desktop workflow](.github/workflows/desktop.yml) builds each push to main that changes something it ships. It tests all three exports and publishes Linux and Windows to the rolling `desktop` release. With [Mac signing enabled](tools/desktop/README.md), GitHub Actions signs the universal app, submits it to Apple and staples the ticket. The last Mac download stays live until its replacement passes Gatekeeper on a fresh runner. The release notes identify the source commits. To package the current platform locally, install Python 3.10+, Rust, `zstd`, the matching Godot editor and its export templates. Run `python3 tools/build_desktop.py` from a clean checkout. macOS also requires Xcode and rustup. The ZIP lands in `build/`. For a custom player, set `GODOT_CUSTOM_TEMPLATE` to the engine binary in a dedicated directory containing only that player and its redistributable runtime files.

## Quick start

Install Rust, Zsh and the standard [Godot 4.8 stable editor](https://godotengine.org/download/archive/4.8-stable/). Desktop, web, iOS and CI use the same release. Building the phone controller also needs a Mac with Xcode, XcodeGen and Blender. Once installed, the phone can drive the game on either platform.

Check that `godot --version` starts with `4.8.stable`. If you keep several editors, set `GODOT` to the absolute path of the 4.8 executable for the project scripts. On macOS they also look for `~/.cache/phone-racer/godot-4.8/Godot.app` before checking `PATH`. Commands that call `godot` directly use your shell's `PATH`.

To build, import and launch manually, run these commands in order.

```bash
tools/build_native.sh
godot --headless --path game --import
godot --path game
```

`build_native.sh` builds the Rust simulation library. Rerun it after changing anything in `sim/`. Repeat the import after pulling changes or switching editors so Godot picks up new models, textures and script classes.

`tools/play.sh` automates all three steps. Give it a branch or a pull request number to try someone's change without touching your own checkout.

```bash
tools/play.sh                              # this checkout
tools/play.sh modeling-agent/door-cards    # a branch
tools/play.sh 17                           # a pull request
```

A branch or PR is checked out in a separate `../phone-racer-play` worktree, which is reset on every run, and your menu settings are copied into it.

Without a phone, drive with the keyboard or send fake input with `python3 tools/fake_phone.py`.

### Rain on web, iPhone and desktop

Pick **Rain** under **Lighting** in Settings. You can also open the web game with `?RAIN=1` or launch Godot with `RAIN=1`. Switch to the cockpit to see drops gather and the wiper clear the glass. The Roadster and GT3 RS use their detailed interiors when loaded. The Classic gets a toy driver and a single wiper.

In **Rain**, allow more room to brake and roll on the throttle more gently out of a corner. Each tire uses the wet grip of the surfaces under its tread. The game uses 82% of dry asphalt grip on wet asphalt and 70% on wet painted kerbs (down from 92%). These are tuning values for a uniformly wet circuit. Grass and gravel retain their original grip. Changing the weather also updates the racing line's speed targets and the opponents' braking points without editing your setup.

Web, iPhone and lighter graphics settings use a storm sky, falling rain and tire spray. At a standstill you can hear rain on the roof. The sound fades under cover.

On desktop with **Forward+**, **Default** and **Max** add individual grass blades, layered woodland, detailed paint and cinematic motion blur. Rain adds a storm sky, falling water, streaks on glass and paint, rippling puddles, reflected bodywork and spray from other cars. These effects run in regular Free Drive and races. To try the full set, run `GFX_TIER=max RAIN=1 tools/play.sh` from this checkout. For a side-by-side comparison with the lighter rendering path, add `GFX_REALISM=0`. The standalone desktop experiment below has its own water-depth model.

### Ultra RT and Path on desktop

On a Vulkan desktop with ray queries, select **Settings → Graphics → Ultra RT** or run `GFX_TIER=rt RAIN=1 tools/play.sh`. Try a dark Roadster beside a bright car. Its neighbor stays reflected in the door as it leaves the camera frame. Wet pavement also picks up passing wheels and tail lamps. The setting applies to the regular game, including the garage, Free Drive and races.

For multi-bounce lighting, choose **Settings → Graphics → Path** or run `GFX_TIER=path RAIN=1 tools/play.sh`. Look for sky between branches, light filtering through the canopy and reflections across the windshield. Path traces light at 60% of the output width and height and reconstructs it at display resolution. Thin highlights can shimmer in motion. For more detail on which effects still use rasterization, see [Path lighting](docs/GRAPHICS_MAX_SPEC.md#path-lighting).

Both presets require Forward+, ray query support and buffer device addresses. Unsupported devices keep their existing graphics options. The phone shows Max when the desktop uses either traced preset. Web, iPhone and the standalone experiment use their existing renderers.

### Metal ray tracing on Mac, iPad and iPhone

On devices with Metal ray tracing support, ray tracing (under **Settings → Graphics** on Mac and **Settings** on iOS) starts on and remembers your choice. Look for nearby cars reflected in wet asphalt and contact shading under the tires on dry roads. Try **Rain** in chase view with another car alongside.

The [Metal pass](docs/GRAPHICS_MAX_SPEC.md#metal-ray-tracing-on-mac-ipad-and-iphone) works at every graphics tier. Older supported GPUs can run these queries without dedicated acceleration. The Vulkan Path preset is separate.

### Monkey Raceway after rain (desktop experiment)

After building and importing the project, run `tools/rain.sh onboard gt3rs` for a wet drive from the cockpit. In free drive, press **1** for the Roadster, **2** for the GT3 RS or **3** for the Classic. Switching cars returns you to the start line and clears rewind history. Press **C** to switch cameras or **L** to race the selected car. Press **T** to return to free drive.

| Command | View |
| --- | --- |
| `tools/rain.sh drive classic` | Chase camera with the regular HUD |
| `tools/rain.sh onboard roadster` | Driver’s seat with the HUD hidden |
| `tools/rain.sh film gt3rs` | AI drive with tracking, passenger, cockpit and trackside shots. Press **Esc** to exit. |
| `tools/rain.sh bench classic` | 12-car race benchmark at native render scale with TAA |

Each mode takes any of the three car IDs. Omitting the car selects the No. 07 Roadster. The Classic keeps its box body and single-spoke wheels, with a toy driver and a working wiper. The Roadster and GT3 RS drivers brace under braking and turn their heads into bends. The GT3 RS driver also moves a pair of fingers to shift. Both cars have a live view behind them.

The GT3 RS has four running lights around each projector. Use the car's headlight control to switch the low beams off and leave the running lights on. For an unobstructed view of the wheel, run `RAIN_DRIVER=0 tools/rain.sh onboard gt3rs`. This also hides the Roadster driver. The Classic keeps its toy driver.

The low sun breaks through cloud over the pit straight. Use `RAIN_SKY=overcast tools/rain.sh drive classic` for diffuse light. Trees and bushes move in the wind. Standing water reflects the car in a plane fitted to the tire contacts, which approximates the surface over crests.

The Roadster's new motor sound also works in the regular game after a native rebuild. Accelerate from rest, lift, then brake to hear the launch thump, rising motor and reduction gears, and the softer note on regeneration. You can still adjust motor whine, gear rush, inverter and fan volume separately.

In free drive, the tires lose grip with speed and water depth. The simulation combines the two contact patches on each axle according to wheel load. The Roadster starts with its suction fans off, so leave more room to brake. Races, hot laps and the film keep the standard handling. The tires leave visible trails that refill over 3.5 seconds. Those trails do not change grip for following cars.

Use `RAIN_GRIP=dry tools/rain.sh onboard` for the standard grip and fan settings on the same wet track. Use `RAIN_STEADY=1 tools/rain.sh onboard` for the standard camera motion, or `RAIN_PAINT=red tools/rain.sh` for the red road car with aero wheels and no racing driver. The experiment uses desktop Forward+ and disables settings saves. Close it and use the regular launcher to return to the usual game.

### Linux

The Linux and Windows downloads enable [DLSS Quality](tools/dlss/README.md) on supported NVIDIA RTX systems. Select native TAA or FSR 2 in Graphics, or launch with `GFX_DLSS=0` to disable NVIDIA runtime discovery. A separate Linux experiment includes 2× frame generation.

If your distribution packages Godot 4.8 stable, you can use that build (on Arch, `pacman -S godot`). Otherwise use the editor linked under [Quick start](#quick-start). The native build installs `game/bin/libracer_godot.so`. The game renders with Vulkan, and the MetalFX upscaler setting falls back to FSR2. The phone reaches the game on UDP port 47800, so allow that through the firewall from your LAN, for example `ufw allow from 192.168.0.0/24 to any port 47800 proto udp`. The Blender export scripts look for `blender` on `PATH`, or set `BLENDER`.

### Web

[Visit Roadster Racing](https://sidlakkoju.github.io/roadster-racing/) or [play in your browser](https://sidlakkoju.github.io/roadster-racing/play/). Use the keyboard or the iPhone controller on a computer, or tilt and touch on a phone. Run `tools/build_web.sh --serve` to build locally. See the [web build guide](tools/web/README.md) for details.

### iPhone (first time)

1. Plug in the iPhone, tap Trust, and turn on Settings → Privacy & Security → Developer Mode.
2. Run `tools/install_phone.sh`.
3. Trust the developer in Settings → General → VPN & Device Management.
4. Open Roadster Racing Controller and scan the QR code the game shows.

Free signing expires after 7 days; rerun the install script to refresh it.

#### Connection

One scan pairs every way to connect. The controller tries them all, uses the fastest one that answers and changes over on its own when a link drops or a better one appears. The link in use and its round trip show next to each other in the app.

- **USB** · Plug the iPhone into the computer. This has the least and steadiest delay. A Mac needs no setup. On Linux, install `usbmuxd` (on Arch, `pacman -S usbmuxd`) and tap **Trust** on the phone once.
- **Wi-Fi** · Both on the same network. 5 GHz or 6 GHz has less delay than 2.4 GHz.
- **Direct Wi-Fi** · Mac only, without a shared network. Used when the phone can't reach the Mac over Wi-Fi.
- **Bluetooth** · The last resort, on Linux and in the exported Mac app. It works without any network but has the most delay.

Turn on diagnostics in the app's settings to see the input delay for each link. To log a whole drive on the computer, start the game with `PHONE_RACER_LOG=logs/packets.csv` and run `python3 tools/analyze_log.py logs/packets.csv`. `tools/link_bench.py` measures the game's share without a phone, and `PHONE_RACER_LINKS=0` limits the game to Wi-Fi. See [Controller links](docs/CONTROLLER_LINKS.md).

### The game on iPhone and iPad

The game runs on iPhone and iPad as **Roadster Racing** (`com.phoneracer.game.p3x24ujsh2`), separate from the controller. It is built from `game/` with Godot's iOS export.

**Controls:**
- **Steering:** tilt the phone like a wheel. It re-centres at each race countdown, and Re-centre in the pause sheet does it any time.
- **Pedals** use the left 42% of the screen for brake and the right 42% for throttle. Touch anywhere in either zone at the height you want, then slide up for more or down for less. Lift to release.
  - Both bars default to **80% size**. On phones, input starts about 16% up the screen and reaches full strength about 62% up. Halfway along either bar gives 50%. On larger screens the stops stay within thumb reach at about 71 and 280 points from the bottom.
  - The first few drives show the pedal zones. The bars stay visible as you drive.
- **The middle of the screen:** tap for the next camera, hold to look back.
- **Rewind:** after a spin, a crash or leaving the track, a Hold to rewind button appears above the speedo for 5 s. It's also in the pause sheet.
- **Pause** (top left) opens the pause sheet: Resume, Look around, Edit layout, Rewind (hold), Restart, Reset car, Camera, Racing line, Re-centre, Modes (race, free drive, AI hot laps, watch), Tune car, Settings and Main menu. While paused, drag the scene to look around, pinch to zoom and double-tap to reset the view.

Settings has the graphics tier and a 60 / 120 fps choice. Both start from defaults for the phone's model and are saved on the phone.

Low Power Mode or serious thermal pressure pauses [Metal ray tracing](#metal-ray-tracing-on-mac-ipad-and-iphone) until conditions improve. The simulator and unsupported devices keep their regular road materials.

#### Installing on your iPhone or iPad

You need:
- a Mac with Xcode, signed in to an Apple account in team **P3X24UJSH2** (Xcode → Settings → Accounts), the same as for the controller app;
- Godot 4.8 stable for device and simulator exports. Both use the editor from [Quick start](#quick-start). Set `GODOT_IOS` to the 4.8 executable to override that choice for iOS. This release includes a [Mobile shader lock fix](https://github.com/godotengine/godot/pull/123312). The device exporter selects native Metal hazard tracking before engine startup so the ray pass can safely share a texture with Godot.
- Rust with `rustup`.

Once per Mac:

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
tools/ios/install_templates.sh
```

The second command installs the matching iOS template in `~/Library/Application Support/Godot/export_templates/4.8.stable/`.

Plug in your device, tap **Trust**, and turn on **Settings → Privacy & Security → Developer Mode**. The device restarts. You only need this step once per device.

Run these commands from the repository root with the iPhone or iPad plugged in and unlocked.

```bash
tools/build_native.sh
tools/ios/install_game.sh
```

`install_game.sh` does four things:

1. builds the Rust library for iOS (`tools/ios/build_native.sh`);
2. exports the Xcode project to `build/ios/` (`tools/ios/export.sh release`);
3. builds it signed for development with team P3X24UJSH2 (`xcodebuild -allowProvisioningUpdates`);
4. installs and launches it with `xcrun devicectl`.

The first build takes several minutes. Later builds take about a minute. The app is about 206 MB.

If command-line signing fails (for example "No Accounts" or "No profiles"):

1. open `build/ios/PhoneRacerGame.xcodeproj` in Xcode;
2. choose the **PhoneRacerGame** target → Signing & Capabilities → Team **P3X24UJSH2** ("Automatically manage signing" is already on);
3. pick your iPhone or iPad as the run destination and press **Run**.

The first launch on the phone may ask you to trust the developer in **Settings → General → VPN & Device Management**. Free signing expires after 7 days; rerun the install script to refresh it.

**Notes:**
- The export bakes the game's Metal shaders into the app (Godot's shader baker), so the phone doesn't compile them while you play. The baker needs the same Mobile renderer as the device running in the editor, so `export.sh` briefly opens a Godot editor window for the device export instead of running headless. It also needs Xcode's `metal` compiler.
- The high-resolution sky and ground textures are not in git (see "Notes for agents"). Without `tools/env/build_env_assets.sh` the app uses the small fallbacks, like the Mac. On the phone, the HD sky loads on a worker thread: a lighting change shows the small sky at once and sharpens a moment later. If the GPU can't sample the HD sky's BPTC format, that thread also decodes it, at half size, instead of the renderer doing it on the main thread.
- `tools/ios/install_game.sh debug` builds the debug template instead, which prints Godot's log to Xcode's console.
- On the phone the 3D world renders in a SubViewport at 2/3 of the screen (`GFX_OUTPUT` overrides it), with 2× MSAA followed by MetalFX spatial upscaling. Godot’s Mobile renderer draws the cars and track together in one opaque pass. The HUD and menus stay at full resolution. The 60 / 120 fps setting controls the display's refresh rate. If the phone can't hold 60 at the lowest render scale, it drops to an even 30 and keeps the selected graphics tier.
- `game/tests/mobile_bench.gd` measures the game on a device: copy it into the app's Documents (`xcrun devicectl device copy to --domain-type appDataContainer --domain-identifier com.phoneracer.game.p3x24ujsh2 --source game/tests/mobile_bench.gd --destination Documents/mobile_bench.gd`), launch with `--environment-variables '{"PHONE_RACER_BENCH":"user://mobile_bench.gd","PHONE_RACER_NO_SAVE":"1","BENCH_LOG":"run1"}'`, and copy `Documents/run1.log` back. `BENCH` picks the steps (`menu_idle,cars,lights,race,race_lights,tracks`); the log has frame times, 1% lows, draw calls, pipeline compiles and the iOS thermal state.

#### iOS Simulator

`tools/ios/build_simulator.sh` builds `build/ios-sim/dd/Build/Products/Debug-iphonesimulator/PhoneRacerGame.app` from the "iOS Simulator" preset. That preset also packs `game/tests/`, so capture scripts run with `--script res://tests/<script>.gd`.

The official 4.8 simulator template contains x86_64 engine code. Put Python 3.10 or newer on `PATH` before building for the simulator. For Apple silicon, the first run calls `tools/ios/build_sim_template.sh` to compile the arm64 library from the `4.8-stable` source tag. Subsequent builds reuse it from `~/.cache/phone-racer/ios-simulator/4.8.stable/`.

Use the simulator build script so both the packed project and the generated app's `godot_cmdline` select OpenGL Compatibility. The device preset uses Metal Mobile. Software rendering in the simulator can take several seconds per frame or stall while compiling shaders. Use the simulator for input and lifecycle checks. Measure graphics, frame rate and haptics on a physical iPhone.

## Controls

With a paired iPhone, use up and down to move between rows and left and right to change a choice. Select advances and Back returns. On the track screen, move down to Draw and press Select, then draw a closed loop on the phone. Save selects the new track. Select a drawn track to rename or delete it. Pause and the race results bring back the directional pad.

Each player uses one controller, and the web version takes only one. A physical phone takes priority over an updated Simulator controller. If the phone shows “Another controller is playing”, close the other controller app. Older Simulator builds can hold the slot even when a phone says “Connected”.

Dynamic Chase starts low and close behind the car, leaning into turns and responding to kerbs. Switch to Chase for a higher, wider, steadier view. Press C or tap the middle of the screen to cycle back to Dynamic Chase.

| Key | Phone | Action |
| --- | --- | --- |
| WASD / arrows | tilt, pedals | drive |
| Space (hold) | Boost (hold) | fire the Roadster’s rear jets in any driving mode |
| J (hold) | Fly (hold) | apply lift, release to coast, land automatically |
| W / S, A / D, Q / E in flight | stick and bank, or full IMU | set pitch, roll and yaw rates |
| U / K | | Roadster Rocket, jump / kickflip |
| Y | | Roadster Rocket, climb the Playground ramp and roll out of the overhang |
| F | | Roadster Rocket, launch to 60 mph with four rear jets |
| F2 / F3 | | Roadster Rocket, open or close Flight lab / cycle tabs |
| L | flag button | start a race (Esc ends it) |
| C | View | cycle cameras: Dynamic Chase (default), Chase, Far chase, hood, cockpit, bumper |
| I | | open the Roadster display during a drive |
| Q (hold) | Look back (hold) | look behind |
| mouse drag, scroll | Look around (hold or lock), pinch | look around and zoom |
| click a part of any car | | show its card, click again to work it: doors, trunk, wing, bargeboards, front flap, fans, headlights (menu and driving) |
| X | Reset view | reset the camera |
| V, or Pause → Racing line | road button | racing line |
| P, hold Backspace | Pause, Hold to rewind | pause, rewind up to 30 s |
| R / T | | reset car / go to track |
| [ ] \ | binoculars | watch the next or previous car, back to yours |
| O / H | binoculars menu / flag menu | AI planner overlay / AI hot lap |
| Tab | Tune | tuning panel |
| F4 | | split screen debug panel |
| stop inside a pit garage | | tuning panel, and the settings sheet on the phone; the doors open as you approach |

During a race or an AI hot lap, click a visible part on any racer to use the same controls. On touchscreens, choose **Pause → Look around** and tap the part. Each racer keeps its own settings when you switch views. Starting a new race or AI hot lap resets the AI cars.

In the Roadster cockpit, click or tap the centre screen, then select **Open** on the **Roadster display** card. You can also press **I** from any driving view. Only the enlarged display pauses driving. **Close** or Esc returns you to the previous view and pause state. In the parked cockpit the selected page stays on the glass until you pull away or change cameras.

- **Home** lets you drag the car to rotate it. Select a diamond to work a door, the trunk, rear wing, hood vent, bargeboards, fans or lights.
- **Vehicle** has aero presets, exterior lights, display options and a powertrain cutaway. **Listen** plays three original synth tracks. **Navigate** shows the circuit and toggles the racing line.
- **Track Mode** shows live telemetry while driving. **Setup** adjusts the aero controls, front and rear downforce split, brake bias, ABS and traction control. The balance and assist changes use the tuning panel's settings. Choose **Save** in Tune to keep them for future sessions. **Exit Track Mode** returns to Home.

**Roadster Rocket** · Boost and Fly work in races, solo hot laps and Free Drive. You can hold them during the countdown to start at green. Hold **Space** or **Boost** for up to 80 kN of forward thrust, with or without throttle. Release or brake to cut the burn. Manual boost continues past 60 mph. The **F** launch stops at 60 mph.

Hold **Fly** or **J** to lift off. **Boost** sits above the larger **Fly** button beside the brake. Tap **Settings → Flight** in the mobile game or **More → Settings → Roadster flight controls** on the iPhone controller. Each app remembers its own choice.

- **Stick · Absolute** (default) · Bank the phone to roll, with the same center you use to steer on the road. In the air, a stick appears just left of the throttle. Push up to lower the nose, pull down to raise it and move sideways to yaw. Lift your thumb to center the stick. On the controller, use **More → Center** to reset the steering center.
- **Stick · Relative** · Use the same stick for pitch and yaw. Your grip at takeoff sets neutral roll for that flight.
- **Full IMU** · Your grip at takeoff sets neutral for all three axes. Tilt forward to lower the nose, turn the phone to yaw and bank to roll.
- **Keyboard** · Use **W/S** for pitch, **A/D** for roll and **Q/E** for yaw.

Hold an input to keep rotating through a flip. Return to neutral to stop spinning at the current angle.

Release **Fly** to coast. The jets still steer the car in the air, including after a jump. With the flight controls neutral, landing assist levels the car and slows the descent near the ground. **Fly**, **Boost** or any pitch, roll or yaw command immediately gives you control. Return to neutral to let the assist resume. A late release or low tank pressure can still lead to a hard landing. **R** resets the car and refills the tanks.

**Playground stunts** · Choose Free Drive on the Playground. Press **Shift + U** or **Shift + K** to line up with the five parked cars, **Shift + Y** for the ramp or **Shift + F** for the runway. Let the car settle, release Shift and tap the same letter to start. Leave the fans on Auto or On for the ramp. The car stops on the wall, climbs onto the overhang, then rolls upright after the tyres leave the lip.

You can also jump, kickflip or launch from a standstill on level ground with plenty of room ahead and overhead. Braking cancels the run-up. The jump, kickflip and ramp require at least 95% of the gas supply. **R** resets the car and refills it.

The controller uses the ten fixed nozzle positions and directions from the model. At 120 Hz it uses measured height, velocity, orientation and spin to command each jet. Mass stays at the selected tune as gas drains. The shared 250 kg supply, 55 s specific impulse and valve limits are simulation assumptions. A regulator holds maximum thrust steady until half full, then it falls with the remaining gas. See the [Roadster engineering interview](https://www.youtube.com/watch?v=22rvpUecLts&t=1048s) and [Engineering Explained’s hover calculation](https://www.youtube.com/watch?v=hJSbro3EBnY&t=493s).

**Roadster HUD** · COPV pressure and supply left are percentages of a full tank. They match because the simulation holds temperature and tank volume constant. Available thrust shows the maximum the regulator can deliver, even when the jets are idle. Move or resize the COPV panel in the HUD editor.

**Flight lab** · While driving the Roadster on desktop, press **F2** and click a tab or press **F3**. The gauges show the shared COPV nitrogen supply, flow in kg/s, estimated pressure and maximum available thrust. The amber tick marks the hover landing reserve. Try these experiments on the Playground.

- **Thrusters** · Hold **J** and compare the front and rear lift pairs. Each reading shows applied kN and a percentage of that nozzle’s rated thrust. Click a nozzle or its readout to see the turning moments it produces around the centre of gravity. Click again to return to the phase explanation.
- **Feedback** · Watch ground clearance, requested and applied lift, turning moments and rotation rates. Hold **Backspace** to rewind, release to inspect a saved frame and press **P** to resume.
- **Tune** · Drag the sliders, scroll or use +/− to change lift, rotation rates, response, coasting control, phone sensitivity and landing behaviour live. A larger catch margin starts landing assist earlier. Set it to zero to disable the assist. **Save** keeps your settings locally. **Defaults** restores the starting values.
- **Pressure** · Watch the dot move left during a burn. The tank model assumes constant temperature and volume, so estimated pressure is the fraction of gas remaining. The regulator maintains rated thrust down to 50% pressure. At 40%, each 20 kN jet can still deliver 16 kN. Absolute pressure and individual bottle pressures are not modelled.

On the GT3 RS, select either door to open or close it independently. Select the rear wing or a front duct for **Active aero**. In **Auto**, the front flaps and upper rear wing flatten on fast full-throttle straights, add tyre load for corners and act as an air brake under hard braking. Drag and grip change as the surfaces move. Picking a fixed position overrides Auto, including during braking. Switch to the cockpit for live shift lights, lap times, a circuit map and pedal inputs.

On the car screen, choose **Lineup** (G) to see the starting grid and click a car. The arrow keys also change the selection. Drag to rotate the selected car.

The GT3 RS starts in **White** with matching factory split seven-spoke wheels. Choose **Rims** (R) beside the paint colours to switch between **White**, **Black** (satin ten-spoke) and **Graphite** (the original finish).

With the Roadster selected, choose **Rims + Brakes** (R) beside the paint colours. Select **Stock** (white aero inserts), **Stock Open** (the same wheel with the inserts removed), **Apex** (graphite with a polished lip) or **Aero Disc** (the vented cover seen on the display car). The arrow keys cycle through the wheels. The first paint swatch is **Ano White**, a matte off-white. Pick a **Calipers** swatch or press C to cycle colours. **Brakes** (B) takes the rear wheel off for a close look at the caliper and carbon-ceramic disc. Press B again to refit it.

Drag to orbit and scroll to zoom. **Whole car** or Space switches between the wheel and the full car. **Done**, Enter or Esc returns to the garage with all four wheels fitted. The game saves paint and rims for each car on this device, along with the Roadster’s caliper colour. These choices leave handling unchanged.

**Tune** (T) and **Settings → Advanced tuning** open the same 3D inspector. Drag to orbit and scroll or use +/− to zoom. Click a part or select a setting on the left to bring it into view. Try **Front downforce** for the Roadster hood flap or a cutaway of the GT3 RS front ducts. Choose **Whole car** to pick another part. Click the rear wheels for rear steering and torque vectoring.

The aero preview illustrates the selected load using the model’s available travel. **Replay** shows the movement again. During driving, speed, braking and the active aero controls determine the actual position. Opening tuning during a drive pauses the session. **Done** or Esc restores the previous view and pause state with adjustments applied. **Save** keeps the tune for future sessions.

In a race, **F1** shows standings and the detailed HUD. **M** toggles the map overview. Click or tap the race map to alternate between the whole circuit and a close view that follows your car. Settings (Tab in the menu) includes lighting, graphics and speed units.

**Settings → Steering sensitivity** adjusts tilt steering on the mobile game and when using a phone to steer on desktop. Drag toward **High** for more steering at the same tilt, or **Low** for gentler turns. Tap **Default** to restore your tuned response. With the row selected, use ← / → to adjust and Enter to reset. The slider leaves your Max tilt, Deadzone and Response curve settings intact.

On desktop, **Settings → Graphics → 3D resolution → Native** renders the 3D scene at full window resolution while keeping the selected graphics tier. Try it on Default for sharper detail without the extra effects of Max. Choose **Preset** to restore the tier’s original scale if the frame rate drops. The choice is saved locally. On supported NVIDIA RTX systems the Linux and Windows downloads show **Upscaling** there instead, where **Native TAA** renders at full resolution.

### Split screen

On desktop, up to four phones can share one computer. Each one drives its own car in its own part of the screen.

- **Add a player** · Pair the first phone, then click **Phone** at the top of the menu and choose **Add a player**. Scan the same code with the next phone. **Pause → Add a player** does the same during a drive. The list under **Phone** also disconnects each player on their own.
- **Joining** · A new player joins a free drive at once and a race at its next start.
- **Settings → Split screen** · **Horizontal** puts players one above the other and **Vertical** side by side. **Auto** picks for your screen.
- Rewind is off while several people play.

Press **F4** to try layouts without phones. The panel sets the number of players, the screen's aspect ratio and the split, and can let bots drive the empty cars. It also shows each phone's link, packet loss and input delay. Nothing in it is saved.

### Customize the driving display

During a drive, open **Pause → Edit layout**. On desktop, press **P** to pause. Your desktop and touch layouts are saved separately on this device.

- Drag a display to move it. Drag a highlighted corner or use **− / +** to resize it. Use the arrows beside the name to select overlapping items. The tachometer follows the speedometer until you edit it separately.
- On touchscreens, choose **Center pedals** for a middle grip. Drag each bar to place it, or drag just its top or bottom to change where full input or zero begins. Each pedal still works across its whole side. You can also move Pause and Rewind. In the Roadster, drag **Boost** and **Fly** independently and resize each with a corner or **− / +**.
- **Move panel** switches the editor between the top and bottom of the screen. **Reset** restores the selected item and **Reset all** restores the entire layout. Choose **Save** to keep changes or **Cancel** to discard them.
- The editor uses the current driving view. On desktop, turn on **F1** details before pausing to arrange the additional free-drive displays. In a race, **M** or **F1** still controls whether the map is visible.

## Layout

- `game/`: Godot project (the desktop, web and iOS game). The game scene is `scenes/drive.tscn`, opened by a small boot scene for each platform (`scenes/boot_*.tscn`); scripts are under `scripts/`, headless and capture tests under `tests/`.
- `sim/`: Rust core shared by the game and the tools. It covers car physics, track, racing line, AI driver and planner, race director, engine synth and spatial audio. `godot/` is the GDExtension and `tune/` the AI tuner.
- `controller/`: the SwiftUI iPhone app. The Xcode project is generated from `project.yml` with `xcodegen generate`.
- `art/`: Blender sources and build scripts for the car and trackside assets.
- `tools/`: install, build, tuning and debugging scripts.
- `web/signal/`: the pairing server that introduces the iPhone controller to the web version.
- `docs/`: design notes:
  - [decisions and open ideas](docs/PLAN.md)
  - [controller links](docs/CONTROLLER_LINKS.md)
  - [AI tuning](docs/AI_TUNING.md)
  - [tracks](docs/TRACKS.md)
  - [environment and graphics](docs/ENVIRONMENT_PLAN.md)
  - [ray tracing and unbuilt graphics ideas](docs/GRAPHICS_MAX_SPEC.md)
  - [GT3 RS reference data](docs/cars/GT3RS_PLAN.md) and [model log](art/cars/gt3rs/LOG.md)
  - [GT3 RS handling and active aero](docs/cars/GT3RS_AERO.md)

## Contributing

All changes go through pull requests; nobody pushes to `main`. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Notes for agents

Things the code doesn't tell you:

- **Don't commit `game/tuning/*.tres`.** They are the owner's saved tuning from the in-game panel.
- **High-resolution sky and ground textures are not in git** (`game/env/hd/sky/`, `game/env/hd/surfaces/`, `art/env/source/`). `tools/env/build_env_assets.sh` downloads the CC0 sources and builds them. Without them the game falls back to the small committed versions. The track furniture models and their textures (`game/env/hd/*.glb`, `game/env/hd/textures/`) are committed, because they are built in Blender from `art/env/scripts/` and have no small fallback. New downloads must be CC0 and go in [CREDITS.md](CREDITS.md).
- **Phone protocol compatibility.** The phone and the game are updated independently, so every change must stay compatible both ways. Old packet sizes keep working, and unknown commands are ignored. The format is defined in `game/scripts/input/phone_receiver.gd` and `controller/PhoneRacer/ControllerLink.swift`.
- **Keep UDP packets under about 1.2 KB.** Larger ones fragment over Wi-Fi and get lost; the tuning reply is chunked for this reason.
- **Use `PHONE_RACER_PORT=0` for test runs.** Otherwise a test run takes UDP port 47800 from a running game, and the phone stops controlling it.
- **Frame-rate policy:** visual fidelity first. The target is 120 fps, 100 is acceptable, and 60 fps including 1% lows is the hard floor. Measure with `tests/race_fps.gd`, fullscreen at native resolution, with the screen unlocked and nothing else rendering. Godot reports no GPU time on Metal, so use Xcode's Metal System Trace for per-pass costs.
- **AI tuning depends on the car.** Each car has its own tune in `game/ai/<car>/`: the GT3 RS and the Roadster at tyre grip 1.30, plus a grip table. Rerun `CAR=<car> INSTALL=1 tools/tune_track.sh` after changing that car or the track; a car without a tune drives on untuned defaults and runs wide.
- **Physics interpolation is on project-wide.** MultiMesh instances that are rewritten every frame need `physics_interpolation_mode = OFF`, or they ghost between positions.

## Credits

Third-party assets and their licences are listed in [CREDITS.md](CREDITS.md).
