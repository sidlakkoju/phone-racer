#!/bin/zsh
# Builds the web version of the game into build/web.
#
#   tools/build_web.sh            build the wasm library and export the game
#   tools/build_web.sh --serve    and then serve build/web on http://localhost:8060
#
# Needs Emscripten 6.0.12 (matching Godot 4.8, set EMSDK or
# install it in ~/.local/emsdk-6.0.12), a pinned Rust nightly with rust-src and the
# wasm32-unknown-emscripten target, and the Godot web export templates. The
# script installs the Rust and template parts itself.
set -euo pipefail
root=${0:A:h:h}
source "$root/tools/godot.sh"
editor=$(racer_godot)
version=$RACER_GODOT_VERSION.stable
em_version=$RACER_EM_VERSION
# -Zbuild-std needs nightly; a fixed one keeps the build from changing under us.
rust_nightly=nightly-2026-12-09

emsdk=${EMSDK:-$HOME/.local/emsdk-$em_version}
if [[ ! -x "$emsdk/emsdk" ]]; then
  echo "Installing Emscripten $em_version in $emsdk"
  git clone -q --depth 1 --branch "$em_version" https://github.com/emscripten-core/emsdk.git "$emsdk"
fi
if [[ ! -d "$emsdk/upstream/emscripten" ]] || ! grep -Fxq "\"$em_version\"" "$emsdk/upstream/emscripten/emscripten-version.txt" 2>/dev/null; then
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
"$editor" --headless --import >/dev/null 2>&1 || true
# The web build has one thread, so it plays sound effects baked here instead of
# rendering them at run time (BakedSfx). The bake is removed after the export, so a
# later export can't pick up a stale one.
baked="$root/game/audio/baked"
trap 'cp "$root/sim/target/web-patch/Cargo.lock" "$root/sim/Cargo.lock"; rm -rf "$baked"; rmdir "${baked:h}" 2>/dev/null || true' EXIT
rm -rf "$baked"
PHONE_RACER_PORT=0 "$editor" --headless --script res://tools/bake_sfx.gd 2>&1 | grep -E "bake_sfx|ERROR" || true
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
# The big files get content-hashed names so the page's service worker (game/web/sw.js)
# can keep them until they change (tools/web/hash_names.py). The library's name is
# in the pack, so it is renamed before the export, the rest after.
python3 "$root/tools/web/hash_names.py" lib "$web_game"
cd "$web_game"
"$editor" --headless --import > "$out.import.log" 2>&1 || true
"$editor" --headless --script "$root/tools/web/bake_start.gd"
"$editor" --headless --export-release Web "$out/index.html" > "$out.log" 2>&1 || true
"$editor" --headless --export-pack "Web mobile" "$out/index.mobile.pck" >> "$out.log" 2>&1 || true
grep -E "ERROR|SCRIPT ERROR" "$out.log" | head -20 || true
[[ -f "$out/index.pck" && -f "$out/index.mobile.pck" ]] || { echo "export failed, see $out.log" >&2; exit 1; }
# Godot compresses scenes and meshes in 4 KiB zstd blocks, which neither compress
# well nor gzip on the way; recompress each as one block (tools/web/reblock_pack.py).
python3 "$root/tools/web/reblock_pack.py" "$out"/index{,.mobile,.etc2}.pck(N)
# The page starts with a core pack and fetches the rest while the track builds
# (tools/web/packs.json): split both packs, and check nothing left in the core refers
# to a file that moved.
python3 "$root/tools/web/split_pck.py" "$root/tools/web/packs.json" "$out"/index{,.mobile,.etc2}.pck(N)
"$editor" --headless --script "$root/tools/web/pack_check.gd" -- "$out/index.pck.split.json" 2>&1 | grep -E "^pack_check|^  " \
  || { echo "pack check failed" >&2; exit 1; }
mkdir -p "$out/fonts"
cp "$root/game/ui/fonts/InterTight.ttf" "$root/game/ui/fonts/JetBrainsMono.ttf" "$out/fonts/"
cp "$root/art/env/brand/roadster_side.png" "$out/roadster.png"
# This also writes config.js, which names the mobile pack and the pairing server
# the phone link uses (web/signal; ?signal= overrides it).
python3 "$root/tools/web/hash_names.py" finish "$out" "${PHONE_RACER_SIGNAL:-}"
cp "$root/game/web/sw.js" "$root/game/web/manifest.webmanifest" "$out/"
"$editor" --headless --script "$root/tools/web/web_icons.gd" -- "$root/game/icon_ios.png" "$out" > /dev/null 2>&1 || true
[[ -f "$out/icon-512.png" ]] || { echo "web icons failed" >&2; exit 1; }
du -sh "$out"/*

if [[ ${1:-} == --serve ]]; then
  exec python3 "$root/tools/web/serve.py" "$out" 8060
fi
