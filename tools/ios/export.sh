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
if [[ $preset == "iOS Simulator" ]]; then
  renderer=(--headless)
else
  renderer=(--rendering-driver metal --rendering-method forward_plus)
  if ! xcrun metal --version >/dev/null 2>&1; then
    echo "Xcode's Metal toolchain is missing, so the shaders can't be baked. Install it with: xcodebuild -downloadComponent MetalToolchain" >&2
    exit 1
  fi
fi
saved_settings=$(mktemp)
cp project.godot "$saved_settings"
trap 'cp "$saved_settings" "$root/game/project.godot"; rm -f "$saved_settings"' EXIT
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
