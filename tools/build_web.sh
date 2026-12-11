#!/bin/zsh
# Builds the web version of the game into build/web.
#
#   tools/build_web.sh            build the wasm library and export the game
#   tools/build_web.sh --serve    and then serve build/web on http://localhost:8060
#
# Needs Emscripten 4.0.20 (the version Godot 4.7 is built with; set EMSDK or
# install it in ~/.local/emsdk), a pinned Rust nightly with rust-src and the
# wasm32-unknown-emscripten target, and the Godot web export templates. The
# script installs the Rust and template parts itself.
set -euo pipefail

# SHA-256 of stdin: sha256sum on Linux, shasum on macOS.
sha256() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-64; }
root=${0:A:h:h}
em_version=4.0.20
# -Zbuild-std needs nightly; a fixed one keeps the build from changing under us.
rust_nightly=nightly-2026-12-09

emsdk=${EMSDK:-$HOME/.local/emsdk}
if [[ ! -x "$emsdk/emsdk" ]]; then
  echo "Installing Emscripten $em_version in $emsdk"
  git clone -q --depth 1 --branch "$em_version" https://github.com/emscripten-core/emsdk.git "$emsdk"
fi
if [[ ! -d "$emsdk/upstream/emscripten" ]] || ! grep -q "$em_version" "$emsdk/upstream/emscripten/emscripten-version.txt" 2>/dev/null; then
  "$emsdk/emsdk" install $em_version >/dev/null
  "$emsdk/emsdk" activate $em_version >/dev/null
fi
source "$emsdk/emsdk_env.sh" >/dev/null 2>&1

rustup toolchain install $rust_nightly --profile minimal -c rust-src -t wasm32-unknown-emscripten >/dev/null 2>&1

# gdext 0.5.6 asserts that its Variant layout has the same alignment as
# Godot's opaque one, which it declares 4-byte aligned on 32-bit targets
# although Godot's Variant is 8-byte aligned on wasm32. The sizes do match, so
# the web build compiles a copy of godot-core with only the size checked.
cd "$root/sim"
gdext_version=$(grep -A1 '^name = "godot-core"$' Cargo.lock | sed -n 's/^version = "\(.*\)"$/\1/p')
registry=$(print -l $HOME/.cargo/registry/src/*/godot-core-$gdext_version(N) | head -1)
if [[ -z $registry ]]; then
  cargo fetch --locked >/dev/null
  registry=$(print -l $HOME/.cargo/registry/src/*/godot-core-$gdext_version | head -1)
fi
patched="$root/sim/target/web-patch/godot-core"
if [[ ! -f "$patched/.patched-$gdext_version" ]]; then
  rm -rf "$patched"
  mkdir -p "${patched:h}"
  cp -r "$registry" "$patched"
  python3 - "$patched/src/builtin/variant/rust_variant.rs" <<'EOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = "    sys::static_assert_eq_size_align!(RustVariant, sys::types::OpaqueVariant);\n"
if old not in s:
    sys.exit("godot-core changed: check whether the wasm32 Variant patch is still needed")
open(p, "w").write(s.replace(old, "    assert!(size_of::<RustVariant>() == size_of::<sys::types::OpaqueVariant>());\n"))
EOF
  touch "$patched/.patched-$gdext_version"
fi

# Patching rewrites Cargo.lock to point at the copy; put the real one back after.
cp Cargo.lock "$root/sim/target/web-patch/Cargo.lock"
trap 'cp "$root/sim/target/web-patch/Cargo.lock" "$root/sim/Cargo.lock"' EXIT
log="$root/sim/target/web-patch/cargo.log"
# No debug info on the web: the release profile's line tables make rustc link with
# --profiling-funcs, which keeps a name section in the download that only a
# profiler reads.
if ! cargo +$rust_nightly build -Zbuild-std=std,panic_abort --release -p racer_godot --target wasm32-unknown-emscripten \
    --config "patch.crates-io.godot-core.path=\"$patched\"" --config profile.release.debug=0 > "$log" 2>&1; then
  grep -v "was not used in the crate graph" "$log" >&2
  echo "wasm build failed" >&2
  exit 1
fi
grep -E "^warning|Finished" "$log" | grep -v "was not used in the crate graph" || true
wasm="$root/sim/target/wasm32-unknown-emscripten/release/racer_godot.wasm"
mkdir -p "$root/game/bin"
cp "$wasm" "$root/game/bin/racer_godot.wasm"
echo "web library installed in game/bin/racer_godot.wasm"

version=$(godot --version | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?\.stable')
case "$(uname -s)" in
  Darwin) templates="$HOME/Library/Application Support/Godot/export_templates/$version" ;;
  *) templates="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$version" ;;
esac
if [[ ! -f "$templates/web_dlink_nothreads_release.zip" ]]; then
  tag=${version%.stable}-stable
  echo "Fetching the Godot $tag web export templates"
  mkdir -p "$templates"
  python3 "$root/tools/web/fetch_templates.py" \
    "https://github.com/godotengine/godot/releases/download/$tag/Godot_v${tag}_export_templates.tpz" "$templates" web_
fi

# The web engine: Godot's template built without the parts the game doesn't use
# (tools/web/build_engine.sh, "The web engine" in tools/web/README.md). engine.lock
# names the build by its SHA-256; it comes from the cache, or else from the
# repository's release of that name. PHONE_RACER_STOCK_ENGINE=1 exports with
# Godot's own template instead.
engine=""
if [[ -z ${PHONE_RACER_STOCK_ENGINE:-} ]]; then
  lock="$root/tools/web/engine.lock"
  field() { awk -v k=$1 '$1 == k { print $2 }' "$lock"; }
  engine_sha=$(field sha256)
  if [[ $(field profile) != $(sha256 < "$root/tools/web/engine.profile.json") ]]; then
    echo "tools/web/engine.profile.json changed since the web engine was built: run tools/web/build_engine.sh --publish" >&2
    exit 1
  fi
  if [[ $(field godot) != ${version%.stable}-stable ]]; then
    echo "The web engine is Godot $(field godot), the editor $version: rebuild it (tools/web/build_engine.sh)" >&2
    exit 1
  fi
  engine="${XDG_CACHE_HOME:-$HOME/.cache}/phone-racer/web-engine/$engine_sha/web_dlink_nothreads_release.zip"
  if [[ ! -f $engine ]]; then
    echo "Fetching the web engine ${engine_sha[1,12]}"
    mkdir -p "${engine:h}"
    curl -fsSL --retry 3 -o "$engine.part" \
      "https://github.com/${GITHUB_REPOSITORY:-sidlakkoju/phone-racer}/releases/download/web-engine-${engine_sha[1,12]}/web_dlink_nothreads_release.zip"
    mv "$engine.part" "$engine"
  fi
  if [[ $(sha256 < "$engine") != $engine_sha ]]; then
    rm -f "$engine"
    echo "The web engine doesn't match tools/web/engine.lock" >&2
    exit 1
  fi
fi

# The editor needs the native library to import and export.
case "$(uname -s)" in
  Darwin) native=libracer_godot.dylib ;;
  *) native=libracer_godot.so ;;
esac
[[ -f "$root/game/bin/$native" ]] || "$root/tools/build_native.sh"

out="$root/build/web"
rm -rf "$out"
mkdir -p "$out"
cd "$root/game"
godot --headless --import >/dev/null 2>&1 || true
# The web build has one thread, so it plays sound effects baked here instead of
# rendering them at run time (BakedSfx). The bake is removed after the export, so a
# later export can't pick up a stale one.
baked="$root/game/audio/baked"
trap 'cp "$root/sim/target/web-patch/Cargo.lock" "$root/sim/Cargo.lock"; rm -rf "$baked"; rmdir "${baked:h}" 2>/dev/null || true' EXIT
rm -rf "$baked"
PHONE_RACER_PORT=0 godot --headless --script res://tools/bake_sfx.gd 2>&1 | grep -E "bake_sfx|ERROR" || true
[[ -f "$baked/sfx_bank.res" ]] || { echo "sound effect bake failed" >&2; exit 1; }
# The web exports from a copy of game/ whose 3D textures import VRAM compressed
# (tools/web/web_textures.py); game/ and the native builds keep their imports.
# index.pck has the desktop GPU formats and index.mobile.pck the phone ones;
# shell.html loads the one the browser's GPU samples. The copy keeps its own
# import cache, seeded from game/'s the first time.
web_game="$root/build/web-game"
if [[ ! -d "$web_game/.godot" && -d "$root/game/.godot" ]]; then
  mkdir -p "$web_game"
  cp -a "$root/game/.godot" "$web_game/.godot"
fi
python3 "$root/tools/web/web_textures.py" "$root/game" "$web_game"
python3 "$root/tools/web/web_cars.py" "$web_game"
if [[ -n $engine ]]; then
  # The copy exports with the web engine (only its Web presets export).
  sed -i.bak "s|^custom_template/release=.*|custom_template/release=\"$engine\"|" "$web_game/export_presets.cfg"
  rm -f "$web_game/export_presets.cfg.bak"
fi
# The big files get content-hashed names so the page's service worker (game/web/sw.js)
# can keep them until they change (tools/web/hash_names.py). The library's name is
# in the pack, so it is renamed before the export, the rest after.
python3 "$root/tools/web/hash_names.py" lib "$web_game"
cd "$web_game"
godot --headless --import > "$out.import.log" 2>&1 || true
if [[ -n $engine ]]; then
  # A game that starts using a class the web engine left out fails here, not in
  # the browser.
  if ! PHONE_RACER_PORT=0 godot --headless --path "$web_game" --script "$root/tools/web/class_census.gd" -- \
      "$out.classes.txt" "$root/tools/web/engine_classes.txt" > "$out.classes.log" 2>&1; then
    grep -A1 "class_census" "$out.classes.log" >&2
    exit 1
  fi
  if grep -q "SCRIPT ERROR" "$out.classes.log"; then
    echo "class_census.gd couldn't load every script, see $out.classes.log" >&2
    exit 1
  fi
fi
godot --headless --export-release Web "$out/index.html" > "$out.log" 2>&1 || true
godot --headless --export-pack "Web mobile" "$out/index.mobile.pck" >> "$out.log" 2>&1 || true
grep -E "ERROR|SCRIPT ERROR" "$out.log" | head -20 || true
[[ -f "$out/index.pck" && -f "$out/index.mobile.pck" ]] || { echo "export failed, see $out.log" >&2; exit 1; }
# Godot compresses scenes and meshes in 4 KiB zstd blocks, which neither compress
# well nor gzip on the way; recompress each as one block (tools/web/reblock_pack.py).
python3 "$root/tools/web/reblock_pack.py" "$out"/index{,.mobile,.etc2}.pck(N)
# The page starts with a core pack and fetches the rest after the menu shows
# (tools/web/packs.json): split both packs, and check nothing left in the core refers
# to a file that moved.
python3 "$root/tools/web/split_pck.py" "$root/tools/web/packs.json" "$out"/index{,.mobile,.etc2}.pck(N)
godot --headless --script "$root/tools/web/pack_check.gd" -- "$out/index.pck.split.json" 2>&1 | grep -E "^pack_check|^  " \
  || { echo "pack check failed" >&2; exit 1; }
mkdir -p "$out/fonts"
cp "$root/game/ui/fonts/InterTight.ttf" "$root/game/ui/fonts/JetBrainsMono.ttf" "$out/fonts/"
cp "$root/art/env/brand/roadster_side.png" "$out/roadster.png"
# This also writes config.js, which names the mobile pack and the pairing server
# the phone link uses (web/signal; ?signal= overrides it).
python3 "$root/tools/web/hash_names.py" finish "$out" "${PHONE_RACER_SIGNAL:-}"
cp "$root/game/web/sw.js" "$root/game/web/manifest.webmanifest" "$out/"
godot --headless --script "$root/tools/web/web_icons.gd" -- "$root/game/icon_ios.png" "$out" > /dev/null 2>&1 || true
[[ -f "$out/icon-512.png" ]] || { echo "web icons failed" >&2; exit 1; }
du -sh "$out"/*

if [[ ${1:-} == --serve ]]; then
  exec python3 "$root/tools/web/serve.py" "$out" 8060
fi
