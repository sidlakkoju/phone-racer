#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
models="$root/controller/PhoneRacer/Models"
if [[ ! -f "$models/.stamp" ]] || [[ -n "$(cd "$root" && find game/cars game/env sim/core sim/godot game/scripts/world game/scripts/race game/scripts/car game/tools tools/phone_assets tools/export_phone_assets.sh tools/godot.sh -type f -newer "$models/.stamp" -not -name '*.uid' -not -name '*.import' -print -quit 2>/dev/null)" ]]; then
  # The export shapes the tracks with the native library.
  "$root/tools/build_native.sh"
  "$root/tools/export_phone_assets.sh"
fi
cd "$root/controller"

device=$(xcrun devicectl list devices 2>/dev/null | grep physical | grep iPhone | grep -E ' connected|available \(paired\)' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -1 || true)
if [[ -z "$device" ]]; then
  echo "No iPhone found. Plug it in (or pair it over Wi-Fi in Xcode) and unlock it." >&2
  exit 1
fi

xcodegen generate -q
xcodebuild -project PhoneRacer.xcodeproj -scheme PhoneRacer -destination "id=$device" \
  -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build

app="build/Build/Products/Debug-iphoneos/Roadster Racing Controller.app"
xcrun devicectl device install app --device "$device" "$app"
xcrun devicectl device process launch --device "$device" com.phoneracer.controller.p3x24ujsh2
