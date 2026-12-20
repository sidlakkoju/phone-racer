# DLSS Super Resolution experiment

Try the Linux x86-64 Vulkan player on an NVIDIA RTX GPU. This is an opt-in
experiment for the desktop Forward+ renderer. The installed Godot editor, saved
graphics settings, CI and mobile and web builds stay unchanged.

## Run

Use an X11 or XWayland session, an RTX driver with NGX, Godot 4.8 stable,
the project's Rust toolchain, Git, Zsh, uv, Clang, LLD and the normal
[Godot Linux build dependencies](https://docs.godotengine.org/en/4.8/engine_details/development/compiling/compiling_for_linuxbsd.html).
Review the [NVIDIA SDK terms](https://github.com/NVIDIA/DLSS/blob/v310.9.16/LICENSE.txt)
before downloading. The script downloads Godot and NVIDIA's SDK to a private
build directory. No SDK library or engine binary is checked in.

From the repo root, run the following once and repeat after relevant changes.

```sh
tools/build_native.sh
PHONE_RACER_PORT=0 godot --headless --path game --import
tools/dlss/build.sh
RAIN=1 tools/dlss/run.sh dlss --fullscreen
```

The script builds a release player from 4.8-stable with a small source patch,
using four compile jobs by default. Set `PHONE_RACER_DLSS_JOBS` to change that.
Both scripts use `PHONE_RACER_DLSS_CACHE` or `~/.cache/phone-racer/dlss` under
the XDG cache directory. If the local checkout has a different engine revision
or conflicting patch, choose a fresh cache. Only use this player with trusted
projects. Path and script overrides are enabled to run from a source checkout.

The launcher defaults to Path lighting and disables saving and the phone port.
To use a phone, explicitly set `PHONE_RACER_PORT=47800` when no other game is
using the port. Use `GFX_TIER=max` for raster lighting.

- `tools/dlss/run.sh dlss` requests Quality at two-thirds width and height.
  Look for `[DLSS] Super Resolution Quality dispatched` and both image sizes.
- `tools/dlss/run.sh fsr2` uses Godot's FSR2 at the same input resolution.
- `tools/dlss/run.sh native` runs full-resolution TAA.

Use the same scene, camera and output size. The Path lighting budget scales
with the internal 3D size. The UI stays at the window resolution. These modes
do not generate frames or replace the Path renderer with Ray Reconstruction.

## Verify

```sh
tools/dlss/test.sh
for mode in native dlss fsr2; do
  env CAR=2 LIGHTING=3 SECONDS=40 tools/dlss/run.sh "$mode" --audio-driver Dummy --script res://tests/race_fps.gd
done
```

The first command requires room for a windowed 1920×1080 viewport. It writes
paired PNGs and logs to a temporary directory or the output directory passed
as its first argument. It checks the dispatch sizes in the log so a driver
fallback cannot pass as DLSS. It measures change over three successive frame
pairs on the parked GT3 RS front rim and the distant car, then checks repaint,
cockpit motion, a resize and a switch back to native resolution. The fixed-step
captures are for visual inspection. Use the separate real-time benchmark for
frame pacing.

## Integration

The patch uses Godot's FSR2 viewport mode to provide full-resolution output,
camera jitter, reverse-Z depth, HDR color and motion vectors before tone mapping.
Godot normally leaves a (-1, -1) marker in the motion buffer for static geometry.
FSR2 resolves that marker internally. The experiment uses Godot's depth-based
camera motion pass before dynamic objects write their velocities. NGX receives
unjittered previous-minus-current motion in input pixels.

One viewport owns the NGX history. A cut, skipped render frame or replacement
output resets it. A resize waits for the graphics queue before releasing the old
feature. The render graph declares sampled inputs and general output access to
cover both NGX's clear and its compute writes. The first frame of a new history
also resolves FSR2 in case NGX rejects creation. Unsupported sizes, additional
views and unavailable NGX use FSR2. A later evaluation failure disables DLSS for
the process and resumes FSR2 on the next frame.
