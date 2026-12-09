#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
mode=${1:-debug}
preset=${2:-iOS}
version=$(godot --version | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?\.stable')
templates="$HOME/Library/Application Support/Godot/export_templates/$version"
if [[ ! -f "$templates/ios.zip" ]]; then
  "$root/tools/ios/install_templates.sh"
fi
if [[ ! -d "$root/game/bin/libracer_godot.ios.xcframework" ]] || [[ -n "$(find "$root/sim" -name '*.rs' -newer "$root/game/bin/libracer_godot.ios.xcframework/Info.plist" -print -quit)" ]]; then
  "$root/tools/ios/build_native.sh"
fi
if [[ ! -f "$root/game/bin/libracer_godot.dylib" && ! -f "$root/game/bin/libracer_godot.so" ]]; then
  "$root/tools/build_native.sh"
fi
out="$root/build/ios"
[[ $preset == "iOS Simulator" ]] && out="$root/build/ios-sim"
mkdir -p "$out"
cd "$root/game"
godot --headless --import >/dev/null 2>&1 || true
log="$out/export.log"
# The device preset bakes its Metal shaders at export ("shader_baker/enabled"). The baker only
# runs inside an editor that has Forward+ running, so that export can't be headless: it opens
# an editor window for the export and closes it. Without baked shaders the phone compiles each
# one on first use, which stutters, and froze long enough at launch for iOS to kill the game.
# The simulator preset renders with Compatibility and bakes nothing, so it stays headless.
if [[ $preset == "iOS Simulator" ]]; then
  renderer=(--headless)
else
  renderer=(--rendering-driver metal --rendering-method forward_plus)
fi
if ! godot $renderer --export-$mode "$preset" "$out/PhoneRacerGame.xcodeproj" >"$log" 2>&1 || grep -q "ERROR: Project export" "$log"; then
  grep -E "ERROR|error" "$log" >&2 || tail -20 "$log" >&2
  echo "export failed; full log in ${log#$root/}" >&2
  exit 1
fi
[[ -d "$out/PhoneRacerGame.xcodeproj" ]] || { echo "export failed; full log in ${log#$root/}" >&2; exit 1; }
if grep -q "Metal shader baking limited to SPIR-V\|disabling shader baking" "$log"; then
  echo "warning: Metal shaders were not fully baked (is Xcode's metal toolchain installed?); see ${log#$root/}" >&2
fi
echo "Xcode project exported to ${out#$root/}/PhoneRacerGame.xcodeproj"
