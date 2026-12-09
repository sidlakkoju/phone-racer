# Phone Racer

A racing game for the Mac and Linux, driven by an iPhone held like a steering wheel. You race a Porsche 911 GT3 RS against up to 11 AI opponents on a generated circuit, with live tuning, synthesized engine sound, 3D audio and haptics on the phone.

## Quick start

Requires Godot 4.7 and Rust. Building the phone app needs a Mac with Xcode and XcodeGen; once installed, the phone can drive the game on either platform.

```bash
tools/build_native.sh
```

```bash
godot --path game
```

`build_native.sh` builds the Rust simulation library; rerun it after changing anything in `sim/`.

After pulling, re-import once before running, so Godot picks up new models, textures and script classes. Running the game without the editor doesn't do this, and a stale import can leave cars without models:

```bash
godot --headless --path game --import
```

`tools/play.sh` does all of this in one go: it builds the native library, re-imports and launches. Give it a branch or a pull request number to try someone's change without touching your own checkout:

```bash
tools/play.sh                              # this checkout
tools/play.sh modeling-agent/door-cards    # a branch
tools/play.sh 17                           # a pull request
```

A branch or PR is checked out in a separate `../phone-racer-play` worktree, which is reset on every run, and your menu settings are copied into it.

Without a phone, drive with the keyboard or send fake input with `python3 tools/fake_phone.py`.

### Linux

Install Godot 4.7 from your distribution (on Arch: `pacman -S godot`), then build and run as above; the script installs `game/bin/libracer_godot.so`. The game renders with Vulkan, and the MetalFX upscaler setting falls back to FSR2. The phone reaches the game on UDP port 47800, so allow that through the firewall from your LAN, for example `ufw allow from 192.168.0.0/24 to any port 47800 proto udp`. The Blender export scripts look for `blender` on `PATH`, or set `BLENDER`.

### iPhone (first time)

1. Plug in the iPhone, tap Trust, and turn on Settings → Privacy & Security → Developer Mode.
2. Run `tools/install_phone.sh`.
3. Trust the developer in Settings → General → VPN & Device Management.
4. Open Phone Racer and scan the QR code the game shows.

Free signing expires after 7 days; rerun the install script to refresh it.

## Controls

| Key | Phone | Action |
| --- | --- | --- |
| WASD / arrows | tilt, pedals | drive |
| L | flag button | start a race (Esc ends it) |
| C | View | cycle cameras: chase, far chase, hood, cockpit, bumper |
| Q (hold) | Look back (hold) | look behind |
| mouse drag, scroll | Look around (hold or lock), pinch | look around and zoom |
| click a part of the car | | show its card, click again to work it: doors, trunk, wing, bargeboards, front flap, fans, headlights (menu and driving) |
| X | Reset view | reset the camera |
| V | road button | racing line |
| P, hold Backspace | Pause, Hold to rewind | pause, rewind up to 30 s |
| R / T | | reset car / go to track |
| [ ] \ | binoculars | watch the next or previous car, back to yours |
| O / H | binoculars menu / flag menu | AI planner overlay / AI hot lap |
| Tab | Tune | tuning panel |
| stop inside a pit garage | | tuning panel, and the settings sheet on the phone; the doors open as you approach |

The tuning panel covers the car, handling, AI level and field size, lighting (sunny afternoon or golden hour) and graphics tier (low, medium, default, max).

## Layout

- `game/`: Godot project (the Mac game). The main scene is `scenes/drive.tscn`; scripts are under `scripts/`, headless and capture tests under `tests/`.
- `sim/`: Rust core shared by the game and the tools. It covers car physics, track, racing line, AI driver and planner, race director, engine synth and spatial audio. `godot/` is the GDExtension and `tune/` the AI tuner.
- `controller/`: the SwiftUI iPhone app. The Xcode project is generated from `project.yml` with `xcodegen generate`.
- `art/`: Blender sources and build scripts for the car and trackside assets, plus audio analysis material.
- `tools/`: install, build, tuning and debugging scripts.
- `docs/`: design notes:
  - [PLAN](docs/PLAN.md)
  - [AI tuning](docs/AI_TUNING.md)
  - [tracks](docs/TRACKS.md)
  - [environment and graphics](docs/ENVIRONMENT_PLAN.md)
  - [max graphics spec](docs/GRAPHICS_MAX_SPEC.md)
  - [game review](docs/GAME_REVIEW.md)
  - [GT3 RS model](docs/cars/GT3RS_PLAN.md)

## Contributing

All changes go through pull requests; nobody pushes to `main`. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Notes for agents

Things the code doesn't tell you:

- **Don't commit `game/tuning/*.tres`.** They are the owner's saved tuning from the in-game panel.
- **High-resolution sky and ground textures are not in git** (`game/env/hd/sky/`, `game/env/hd/surfaces/`, `art/env/source/`). `tools/env/build_env_assets.sh` downloads the CC0 sources and builds them. Without them the game falls back to the small committed versions. The track furniture models and their textures (`game/env/hd/*.glb`, `game/env/hd/textures/`) are committed, because they are built in Blender from `art/env/scripts/` and have no small fallback. New downloads must be CC0 and go in [CREDITS.md](CREDITS.md).
- **Phone protocol compatibility.** The phone and the Mac are updated independently, so every change must stay compatible both ways. Old packet sizes keep working, and unknown commands are ignored. The format is defined in `game/scripts/input/phone_receiver.gd` and `controller/PhoneRacer/ControllerLink.swift`.
- **Keep UDP packets under about 1.2 KB.** Larger ones fragment over Wi-Fi and get lost; the tuning reply is chunked for this reason.
- **Use `PHONE_RACER_PORT=0` for test runs.** Otherwise a test run takes UDP port 47800 from a running game, and the phone stops controlling it.
- **Frame-rate policy:** visual fidelity first. The target is 120 fps, 100 is acceptable, and 60 fps including 1% lows is the hard floor. Measure with `tests/race_fps.gd`, fullscreen at native resolution, with the screen unlocked and nothing else rendering. Godot reports no GPU time on Metal, so use Xcode's Metal System Trace for per-pass costs.
- **AI tuning depends on the car.** Each car has its own tune in `game/ai/<car>/`: the GT3 RS and the Roadster at tyre grip 1.30, plus a grip table. Rerun `CAR=<car> INSTALL=1 tools/tune_track.sh` after changing that car or the track; a car without a tune drives on untuned defaults and runs wide.
- **Physics interpolation is on project-wide.** MultiMesh instances that are rewritten every frame need `physics_interpolation_mode = OFF`, or they ghost between positions.

## Credits

Third-party assets and their licences are listed in [CREDITS.md](CREDITS.md).
