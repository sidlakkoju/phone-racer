#!/bin/zsh
set -euo pipefail
root=${0:A:h:h}
cd "$root/sim"
cargo build --release -p racer_godot -p racer_tune
mkdir -p "$root/game/bin"
rm -f "$root/game/bin/libracer_godot.dylib"
cp target/release/libracer_godot.dylib "$root/game/bin/libracer_godot.dylib"
echo "native library installed in game/bin"
