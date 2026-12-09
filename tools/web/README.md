# Web version

The game also runs in the browser: <https://sidlakkoju.github.io/phone-racer/>. The
`Web` workflow builds it with `tools/build_web.sh` and publishes it on GitHub Pages
on every push to `main` that touches the game; pull requests build it without
publishing.

- **Desktop browsers** play with the keyboard, or with the iPhone controller app
  (scan the code under Pair phone in the menu).
- **Phones and tablets** get the touch version: tilt to steer, press the left or
  right side for brake and throttle, as in the iPhone game. `?touch=1` or `?touch=0`
  forces either version.

## Build and run locally

```bash
tools/build_web.sh --serve      # then open http://localhost:8060
```

The first run installs Emscripten 4.0.20 (in `~/.local/emsdk`, or `$EMSDK`), a
pinned nightly Rust toolchain (`rust_nightly` in the script) with the `wasm32-unknown-emscripten` target, and Godot's web
export templates. It builds the Rust library as a wasm side module and exports
`game/` with the `Web` preset to `build/web`. Set `PHONE_RACER_SIGNAL` to the pairing
server's `wss://` URL to bake it into `config.js`; `?signal=` overrides it.

The export is single-threaded with the Compatibility (WebGL 2) renderer, so:

- Work the native build does on threads runs inline (`spawn_detached` in
  `sim/godot/src/lib.rs`, the inline mode in `audio_bank.gd`).
- The sound effects the native build synthesises on worker threads are baked
  instead: `build_web.sh` runs `game/tools/bake_sfx.gd` before the export, which
  saves the clips to `game/audio/baked/sfx_bank.res` (removed again after the
  export; `game/tests/baked_sfx_test.gd` checks a bake against a fresh render). The
  web build plays those bytes and keeps every clip for the session, so a track
  rebuild renders nothing. If you export by hand (`godot --export-pack Web`), run
  `godot --headless --path game --script res://tools/bake_sfx.gd` first, or the
  page renders the clips itself at load and freezes for a few seconds.
- Shaders do their colour maths through `compat_color.gdshaderinc`, because
  Compatibility treats colours and textures as sRGB.
- WebGL compiles each material the first time it is drawn, so expect short hitches
  the first time new parts of the circuit come into view (most land in the menu).
- `shell.html` answers WebGL state queries the engine makes every frame from state
  it tracks, since each one stalls the page waiting for the GPU process.
- `shell.html` also reports Apple's 16 texture units as 32, the combined limit, so
  Godot's own textures sit at units 21-30 instead of colliding with a material's.
  Shaders still have to read 16 textures at most, so the terrain leaves out its
  detail normal maps on the web, and shaders only declare the floodlight textures
  they read.
- `graphics.gd` uses its `WEB` profile and a lower resolution on touch devices.
- The export runs from a copy of `game/` in `build/web-game`, where
  `web_textures.py` imports the large 3D textures VRAM compressed (many are
  Lossless in `game/`, which the web would decode on load and keep uncompressed on
  the GPU). Its rules list per texture group which formats and size limits apply;
  `python3 tools/web/web_textures.py --list game` prints the result.
- There are two packs: `index.pck` with the textures in desktop GPU formats
  (S3TC/BPTC/RGTC) and `index.mobile.pck` with phone ones (ETC2/ASTC). `shell.html`
  loads the one the GPU can sample; `?pack=desktop` or `?pack=mobile` forces either.

## The phone link

Browsers can't take UDP, so the controller app talks to the game over a WebRTC data
channel (unordered, no retransmits) that carries the same packets as UDP. The two
find each other through a small pairing server, `web/signal/`: a Cloudflare Worker
with one Durable Object per room that only relays the offer, answer and ICE
candidates. Rooms are 10-character codes the browser keeps in `user://`, and the QR
code is `phoneracer://pair?room=<code>&signal=<wss URL>`. Game side:
`game/scripts/input/web_phone_link.gd`; phone side:
`controller/PhoneRacer/WebRTCLink.swift`.

Deploy the pairing server (needs a Cloudflare API token with the "Edit Cloudflare
Workers" template):

```bash
cd web/signal && npm install && CLOUDFLARE_API_TOKEN=... npx wrangler deploy
gh variable set PHONE_RACER_SIGNAL --body "wss://<worker>.workers.dev"
```

## Tests

`test_texture_units.mjs` drives by day and by night with WebGL limited to what
Apple devices allow (16 textures per shader, 32 in all). Linux and Windows browsers
allow 32 per shader, so a shader over the limit, or Godot's own textures sharing a
unit with a material's (which turned the grass white on Macs and iPhones), only
shows up there. Run it after changing a shader:

```bash
node tools/web/test_texture_units.mjs http://localhost:8060
```

`test_phone_link.mjs` pairs the game in Chrome or Firefox with a fake phone
(`fake_phone.html`) and checks the whole link: input echoes and round-trip time,
state and menu packets, haptics while driving and reconnecting.

```bash
cd tools/web && npm install
python3 serve.py ../../build/web 8060 &
(cd ../../web/signal && npx wrangler dev --port 8787) &
node test_phone_link.mjs http://localhost:8060 ws://127.0.0.1:8787 chrome
```
