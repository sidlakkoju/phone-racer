#!/bin/zsh
set -euo pipefail
root=${0:A:h:h}
cd "$root/sim"
cargo build --release -p racer_godot -p racer_tune
case "$(uname -s)" in
  Darwin) lib=libracer_godot.dylib ;;
  Linux) lib=libracer_godot.so ;;
  *) echo "unsupported platform: $(uname -s)" >&2; exit 1 ;;
esac
mkdir -p "$root/game/bin"
rm -f "$root/game/bin/$lib"
cp "target/release/$lib" "$root/game/bin/$lib"
echo "native library installed in game/bin/$lib"
