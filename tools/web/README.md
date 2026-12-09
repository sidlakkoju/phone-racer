# Web version

The game also runs in the browser: <https://sidlakkoju.github.io/phone-racer/>. The
`Web` workflow builds it with `tools/build_web.sh` and publishes it on GitHub Pages
on every push to `main` that touches the game; pull requests build it without
publishing.

- **Desktop browsers** play with the keyboard.
- **Phones and tablets** get the touch version: tilt to steer, press the left or
  right side for brake and throttle, as in the iPhone game. `?touch=1` or `?touch=0`
  forces either version.

## Build and run locally

```bash
tools/build_web.sh --serve      # then open http://localhost:8060
```

The first run installs Emscripten 4.0.20 (in `~/.local/emsdk`, or `$EMSDK`), the
pinned nightly Rust toolchain (`rust_nightly` in the script) with the
`wasm32-unknown-emscripten` target, and Godot's web export templates. It builds the
Rust library as a wasm side module and exports `game/` with the `Web` preset to
`build/web`.

The export is single-threaded with the Compatibility (WebGL 2) renderer, so:

- Work the native build does on threads runs inline (`spawn_detached` in
  `sim/godot/src/lib.rs`, the inline mode in `audio_bank.gd`).
- Shaders do their colour maths through `compat_color.gdshaderinc`, because
  Compatibility treats colours and textures as sRGB.
- WebGL compiles each material the first time it is drawn, so expect short hitches
  the first time new parts of the circuit come into view (most land in the menu).
- `shell.html` answers WebGL state queries the engine makes every frame from state
  it tracks, since each one stalls the page waiting for the GPU process.
- `graphics.gd` uses its `WEB` profile and a lower resolution on touch devices.
