#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
cache=${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}
lib="$cache/libgodot.ios.template_debug.arm64.simulator.a"
[[ -f "$lib" ]] || "$root/tools/ios/build_sim_template.sh"
"$root/tools/ios/export.sh" debug "iOS Simulator"
cd "$root/build/ios-sim"
slice=PhoneRacerGame.xcframework/ios-arm64_x86_64-simulator
cp "$lib" "$slice/libgodot.a"
xcodebuild -project PhoneRacerGame.xcodeproj -scheme PhoneRacerGame -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath dd CODE_SIGNING_ALLOWED=NO ARCHS=arm64 -quiet build
echo "Simulator app: build/ios-sim/dd/Build/Products/Debug-iphonesimulator/PhoneRacerGame.app"
