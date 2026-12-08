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
godot --headless --export-$mode "$preset" "$out/PhoneRacerGame.xcodeproj" 2>&1 | grep -E "ERROR|error" || true
[[ -d "$out/PhoneRacerGame.xcodeproj" ]] || { echo "export failed" >&2; exit 1; }
echo "Xcode project exported to ${out#$root/}/PhoneRacerGame.xcodeproj"
