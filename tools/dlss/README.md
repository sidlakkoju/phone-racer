# DLSS Quality and 2× Frame Generation experiment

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

The script builds a release player from 4.8-stable with two source patches,
using four compile jobs by default. Set `PHONE_RACER_DLSS_JOBS` to change that.
Both scripts use `PHONE_RACER_DLSS_CACHE` or `~/.cache/phone-racer/dlss` under
the XDG cache directory. If the local checkout has a different engine revision
or conflicting patch, choose a fresh cache. Only use this player with trusted
projects. Path and script overrides are enabled to run from a source checkout.

The launcher defaults to Path lighting and disables saving. Use `GFX_TIER=max`
for raster lighting. To pair a phone, connect it to the same LAN and scan
the desktop game's QR code in Phone Racer. Interactive play uses UDP 47800.
Close any other desktop game using that port. Headless and script runs default
to an ephemeral port. An explicit `PHONE_RACER_PORT` overrides either default.

- `tools/dlss/run.sh dlss` requests Quality at two-thirds width and height.
  Look for `[DLSS] Super Resolution Quality dispatched` and both image sizes.
- `tools/dlss/run.sh 2x --fullscreen` adds one generated frame between renders.
  Use an SDR display with VSync enabled. Look for `[DLSS-G] Presenting` to
  confirm activation. The default remains Super Resolution alone.
- `tools/dlss/run.sh fsr2` uses Godot's FSR2 at the same input resolution.
- `tools/dlss/run.sh native` runs full-resolution TAA.

Use the same scene, camera and output size. The Path lighting budget scales
with the internal 3D size. The UI stays at the window resolution. Only `2x`
generates frames. All four modes use the game's existing lighting renderer.

### When to try 2×

Use a high-refresh screen with room above the game's rendered frame rate.
With a 165 Hz display and FIFO presentation, 2× can cap the game at roughly
82 rendered frames per second. Steering and physics cannot benefit from the
extra images. Keep `dlss` for lower latency. Disabling VSync can bunch the
two submissions together. A submission count alone cannot establish smooth
motion or the number of images visible on the display.

The Linux integration is experimental. On the RTX 5080 with driver 620.85.02
and SDK 310.9.16, Khronos validation reports image layout and write-after-write
hazards inside NGX frame generation. These also reproduce in an isolated
Vulkan program using the SDK without Godot. Keep this out of production.
Fine rain and disoccluded edges can soften in the interpolated image.

## Verify

```sh
tools/dlss/test.sh
for mode in native dlss fsr2; do
  env PHONE_RACER_PORT=0 CAR=2 LIGHTING=3 SECONDS=40 tools/dlss/run.sh "$mode" --audio-driver Dummy --script res://tests/race_fps.gd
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

### Measure steering response

Run the two modes at the same resolution and refresh rate, with default
threading and real time. The benchmark sends 48 steering pulses from a
separate thread to an ephemeral loopback port in a wet 12-car race.

```sh
TEST_DLSSG=1 tools/dlss/test.sh
out=$(mktemp -d)
for mode in dlss 2x; do
  PHONE_RACER_PORT=0 RACER_FG_TIMING=1 tools/dlss/run.sh "$mode" --fullscreen \
    --audio-driver Dummy --script "$PWD/tools/dlss/steering.gd" >"$out/$mode.log" 2>&1
done
python3 tools/dlss/analyze.py --expect 1x "$out/dlss.log"
python3 tools/dlss/analyze.py --expect 2x "$out/2x.log"
```

The script timestamps packet send and the first pre-draw with visible front
wheel rotation. It joins that marker to the first rendered frame submitted
to Vulkan. When supported, it calls `vkWaitForPresentKHR` only for that
response. The wait can affect subsequent frame timing. `STEER_SKIP=1`
provides a straight-line control without steering or waits. This excludes
the physical controller, Wi-Fi and panel response. The experiment measures
submission and driver completion times, with no claim of input-to-photon
latency. The normal launcher disables this instrumentation.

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

Frame generation runs after tone mapping on a single full-window SDR view.
The player saves the scene before the HUD, interpolates that image using
the corresponding depth, motion and camera history, then restores pixels
changed by the canvas. Cuts and resize frames display only the real image.
The graphics queue saves the finished render, presents the midpoint, then
acquires the next swapchain image for the saved render. A second fence
protects each reusable staging buffer. Unsupported devices and incompatible
swapchains retain normal presentation. The two modes share the NGX session.
