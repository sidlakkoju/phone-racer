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
`game/` with the `Web` preset to `build/web`, using the web engine below. Set `PHONE_RACER_SIGNAL` to the pairing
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
- WebGL compiles a shader for each material and kind of light the first time it is
  drawn, which used to hitch the first lap. `ShaderWarmup`
  (`game/scripts/world/shader_warmup.gd`) draws them all behind the loading card
  ("Preparing the graphics"): every material in the scene, hidden ones and the
  other catalogue cars included, on tiny proxies in front of a camera of its own,
  in each light context it can meet (none, omni, spot, both, shadowed spot). It
  runs at boot, after a track rebuild, and before driving when the lighting
  changed in the menu. Native builds skip it; `PHONE_RACER_WARMUP=1` forces it on
  for a test (`game/tests/shader_warmup_test.gd`).
- `shell.html` answers WebGL state queries the engine makes every frame from state
  it tracks, since each one stalls the page waiting for the GPU process.
- `shell.html` also reports Apple's 16 texture units as 32, the combined limit, so
  Godot's own textures sit at units 21-30 instead of colliding with a material's.
  Shaders still have to read 16 textures at most, so the terrain leaves out its
  detail normal maps on the web, and shaders only declare the floodlight textures
  they read.
- `graphics.gd` uses its `WEB` profile and a lower resolution on touch devices.
  Phones report at most a 2x screen to the engine (`shell.html`); the 3D picture is
  sized from the real ratio, so only the UI is drawn on the smaller canvas.
- The export runs from a copy of `game/` in `build/web-game`, where
  `web_textures.py` imports the large 3D textures VRAM compressed (many are
  Lossless in `game/`, which the web would decode on load and keep uncompressed on
  the GPU). Its rules list per texture group which formats and size limits apply;
  `python3 tools/web/web_textures.py --list game` prints the result.
  The copy's GT3 RS definition also points at its detailed model, which the game
  shows wherever it exists, and the web packs leave out the low-detail model and
  its textures (`DETAILED_ONLY`).
  It also imports the copy's models without shadow meshes, a second
  position-only copy of each mesh: the shadow pass draws the full meshes instead.
- There are two packs: `index.pck` with the textures in desktop GPU formats
  (S3TC/BPTC/RGTC) and `index.mobile.pck` with phone ones (ETC2/ASTC). `shell.html`
  loads the one the GPU can sample; `?pack=desktop` or `?pack=mobile` forces either.
- After the export, `reblock_pack.py` recompresses the packs' scenes, meshes and
  fonts. Godot stores them as zstd in 4 KiB blocks, which compress poorly and
  don't shrink further under the server's gzip; each becomes a single level-19
  block, which Godot reads the same way. The packs download about 12 MB smaller.
  It uses the `zstd` tool, or Python 3.14's `compression.zstd`; on CI it fails
  without either.
- Each reblocked pack is then split (`split_pck.py`, by the rules in `packs.json`) into
  a core that the page boots with (about half the bytes) and later packs: `drive`
  (the baked sounds), `skies` (the golden and night skies), `car-gt3rs`,
  `playground` and `extras` (the small and medium venues' buildings and the drawn
  tracks' structures). Only resources move; scripts, shaders and settings stay in
  the core. `pack_check.gd` fails the build if a resource in one pack refers to
  one in a later pack (car definitions on the web name their model by path,
  `web_cars.py`, so a car's model can wait in its own pack).
- Once the menu is up, the page downloads the later packs one at a time at low
  priority, writes each into the engine's file system between frames and the game
  mounts it (`WebContent`, `game/scripts/web/web_content.gd`, about 1 ms each). On a
  touch device `car-gt3rs` and `extras` only go into the service worker's cache
  and are mounted when something asks for them, which keeps their 40 MB out of
  the phone's memory until then. Anything that needs a later pack asks for it
  first: picking the GT3 RS, a sky, the playground or starting a drive waits
  behind a "Downloading" card with the bytes so far, and the car or sky changes
  when it is in. The menu opens on the Roadster from the core pack. It waits
  up to 20 s for the saved sky before using the core sky. A download that makes no
  progress for 20 s is dropped and retried; after two failures the card says it
  can't download it and is retrying.
  `?packs=hold` downloads nothing until asked (to test the waits), `?packs=lazy`
  or `?packs=eager` picks either behaviour, and `phoneRacer.packState()` reports
  each pack's bytes and state.
- The depth prepass is off on the web (`project.godot`): it drew every opaque
  object twice, and Apple's GPUs hide overdraw themselves.
- The page measures refresh rate during download. Desktop browsers default to
  the 120 FPS setting, touch devices to 60 FPS. Saved settings win. The page
  skips whole display frames when needed, so a 120 Hz screen can show every frame
  at 120 or every other frame at 60. A 60 Hz screen still draws once per refresh.
- At full quality, a high-density canvas can use up to twice the 3D pixels of
  the baseline (1.65 pixels per CSS pixel and 1800 rows on desktop, the tier's
  own scale on touch). Extra detail stops at the canvas size, 4K worth of pixels
  on desktop or 1080p worth on touch. The HUD stays at canvas resolution.
  `?GFX_OUTPUT=<fraction>` sets the baseline directly and skips the extra detail.
- FrameGuard removes the extra pixels if a quarter of a second's frames miss
  the 60 fps floor (or the display rate, if lower). The first step also cuts
  desktop MSAA to 2x or phone resolution to 90% of baseline. Later steps reduce
  scale to 70% on desktop or 60% on touch. Recovery takes at least eight good
  seconds per step. The last automatic step disables blur. Changing shadow mode
  would compile shaders mid-drive, so that only happens by hand.
  `?GFX_GUARD=<0-6>` holds a level. 5 draws the sun shadow only near the camera
  and 6 turns it off.
- Motion blur (`MotionBlur`, `game/scripts/world/motion_blur.gd`) is drawn in the
  same pass as FXAA (`web_post.gdshader`), on the 3D's own pixels. At canvas
  resolution the final picture runs the shader directly. Only a smaller 3D
  image needs an intermediate render target before upscaling. Motion blur acts
  by the camera's motion over an 8 ms shutter, from 60 km/h up to full strength at
  200 km/h, at most 3% of the picture's height (2% and 6 taps on touch). Without
  a depth buffer, each pixel's depth is taken from the road's plane under the car;
  the interface, the followed car and the nearest others on the screen (six in
  all) stay sharp: each pixel's ray is tested against each car's box, wings
  included, so the mask follows the box's outline. So does the hood, from its
  front edge down (per car, through the live lens). There is none in the menu,
  while paused or rewinding, in the cockpit and overhead views, while looking back
  or around from the hood or bumper, or for a moment after a cut (the chase
  camera's snap or blend, or a teleport); a long frame is not a cut. At night it
  is at half strength, and the FrameGuard turns it off from its last level. It is
  a setting (Settings, Motion blur), on unless the browser asks for reduced
  motion. `?GFX_BLUR=1` or `=0` forces it on or off, and
  `?GFX_BLUR_NIGHT=<x>` sets the night strength, for comparisons.
- `?perf=1` shows frame times, missed frames, WebGL calls and draws per frame, the
  canvas size and the guard's level in a corner, and returns them from
  `phoneRacer.perf()`.
- Each car on the web gets a soft contact shadow under its body and tyres
  (`CarContactShadow`, `game/scripts/car/car_contact_shadow.gd`): one draw per car,
  laid on the ground under it. Native builds never draw it. `?CONTACT_SHADOW=<x>`
  scales its strength and `?CONTACT_SHADOW=0` turns it off, for comparisons.
- The big files are named after their content (`index.<hash>.pck`,
  `index.<hash>.side.wasm`, `racer_godot.<hash>.wasm`, `config.<hash>.js`, the
  fonts...; `hash_names.py`), and a service worker (`game/web/sw.js`) keeps them on
  the device: hashed files come from its cache, the rest (the page, the manifest,
  the icons) from the network first. GitHub Pages revalidates every file after 10
  minutes with an ETag that changes on every deploy, so without it each deploy
  downloaded the whole game again. A deploy shows on the next load, and a visit
  after one downloads only the files that changed. `?sw=0` removes the worker and
  its cache; use it too to test a pack exported by hand over a build's hashed one
  (`mainPack` in `index.html`), which the worker would otherwise serve from its
  copy. Godot's own worker (the export's Progressive Web App option) isn't used: it
  keeps everything under one version per export, so each deploy downloads
  everything anyway, and it serves the page from its cache until every tab is
  closed.
- `manifest.webmanifest` (landscape, full screen) and the icons made from
  `game/icon_ios.png` (`web_icons.gd`) let a phone add the game to its home screen.
  iPhone Safari has no fullscreen for a page, so there the page suggests that
  instead (closing the hint is remembered).
- `shell.html` resumes the engine's AudioContext from its own "Tap to drive" (iOS
  only starts sound inside a tap, and the engine only sees taps on the canvas),
  quiets it while the page is hidden and tells the game, which pauses a race on
  touch as the iOS app does (`web_page.gd`), and answers a lost WebGL context with
  a message and a Reload button instead of the engine's alert.

## The web engine

The engine the page downloads (`index.<hash>.side.wasm`) is not Godot's official
template but one built without the parts of the engine the game doesn't use
(`tools/web/build_engine.sh`), because the browser downloads it and compiles all of
it on every visit: Godot loads it with `WebAssembly.instantiate`, which no browser
caches compiled, and on iPhone Safari compiling a large module also spikes memory.
It is the same Godot (4.7.2, dlink, no threads, release, `production=yes`,
`optimize=size`), with:

- `tools/web/engine.profile.json`, a Godot build profile. Its
  `disabled_build_options` turn off whole modules and engine parts: 2D physics,
  Godot's 3D physics (the game uses Jolt), navigation, XR, visual shaders, CSG,
  GridMap, glTF/FBX loading, multiplayer and ENet, Ogg/Vorbis/MP3/Theora,
  interactive music, noise, msdfgen, Basis Universal, the BMP/TGA/HDR/DDS/KTX
  loaders, ZIP, WOFF2 (Brotli) and Graphite fonts. Its `disabled_classes` leave
  unused node and resource classes out of ClassDB, so the linker drops their code:
  2D nodes, particles, skeletons and IK, AnimationPlayer/AnimationTree, decals,
  fog volumes, GI, sky materials, unused audio effects and streams, and the
  heavy GUI controls (Tree, TextEdit, RichTextLabel, GraphEdit...).
- Kept on purpose: the advanced text server (the fallback one has no OpenType
  features or GPOS kerning, so `tnum` on the lap timer and all kerning would go),
  SVG (the default theme's icons), RegEx (`graphics.gd`), mbedtls (`Crypto` makes
  the pairing room code), WebRTC and WebSocket (the phone link), Jolt, and
  every class the engine makes itself (World2D/3D, Theme, ViewportTexture,
  AudioBusLayout, the controls LineEdit's menu and tooltips use).

A disabled class is only left out of ClassDB: engine code that uses it inside still
works, but a script or scene that names it fails to load. `build_web.sh` checks
for that before exporting: `class_census.gd` lists every
engine class the game's scripts, scenes and resources use and fails the build if
one is missing from `engine_classes.txt`, the class list of the built engine.

The Rust library uses gdext's `lazy-function-tables` on the web: gdext otherwise
looks up every engine method at load and stops on the first one the engine lacks.
It also makes `racer_godot.wasm` a third of the size.

`engine.lock` names the build by its SHA-256. `build_web.sh` takes it from
`~/.cache/phone-racer/web-engine/`, or downloads it from the release
`web-engine-<first 12 hex digits>` of this repository and checks the hash, so CI
never builds Godot. `PHONE_RACER_STOCK_ENGINE=1 tools/build_web.sh` exports with
the official template instead, for comparisons. To change the engine (a new class,
a module back on, a new Godot):

```bash
# edit tools/web/engine.profile.json, then:
tools/web/build_engine.sh --publish   # ~15 min: builds, uploads the release, writes engine.lock and engine_classes.txt
tools/build_web.sh && node tools/web/test_smoke.mjs http://localhost:8060 chrome   # and webkit
```

and commit `engine.profile.json`, `engine.lock` and `engine_classes.txt`
together. `measure_load.mjs` times the compile of each module, the time to the
menu, and the page process's peak memory, for before-and-after numbers.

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

`test_smoke.mjs` plays once through, in Chrome, WebKit or Firefox: boots to the menu,
steps to a race, drives, and fails if no sound reaches the speakers or anything
logs an error. Run it after changing the web engine. Playwright's WebKit needs
Ubuntu's libraries; elsewhere, point `WEBKIT_EXECUTABLE` at a script that sets
`LD_LIBRARY_PATH` and runs its `MiniBrowser`.

```bash
node tools/web/test_smoke.mjs http://localhost:8060 webkit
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
