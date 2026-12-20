#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
cd "$root/sim"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
targets=(aarch64-apple-ios aarch64-apple-ios-sim)
rustup target add $targets >/dev/null
for t in $targets; do
  cargo build --release -p racer_godot --target $t
done
work="$root/sim/target/ios-xcframework"
rm -rf "$work"
args=()
for t in $targets; do
  mkdir -p "$work/$t"
  cp "target/$t/release/libracer_godot.dylib" "$work/$t/libracer_godot.dylib"
  install_name_tool -id @rpath/libracer_godot.dylib "$work/$t/libracer_godot.dylib"
  strip -S -x "$work/$t/libracer_godot.dylib"
  args+=(-library "$work/$t/libracer_godot.dylib")
done
out="$root/game/bin/libracer_godot.ios.xcframework"
mkdir -p "$root/game/bin"
rm -rf "$out"
xcodebuild -create-xcframework $args -output "$out" >/dev/null
echo "iOS native library installed in game/bin/libracer_godot.ios.xcframework"
