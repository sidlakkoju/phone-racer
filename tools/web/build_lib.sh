#!/bin/zsh
# Builds the Rust simulation as the web version's wasm side module and installs it
# in game/bin/racer_godot.wasm. tools/build_web.sh runs this before it exports.
#
# Its output depends only on sim/, this script and tools/godot.sh: the Web workflow
# caches the library by their hash, so list any new input there too.
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/godot.sh"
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
echo "Building the web library (log: $log)"
if ! "$root/tools/heavy.py" --gb 4 cargo +$rust_nightly build -Zbuild-std=std,panic_abort --release -p racer_godot --target wasm32-unknown-emscripten \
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
