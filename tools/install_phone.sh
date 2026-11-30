#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
cd "$root/controller"

device=$(xcrun devicectl list devices 2>/dev/null | grep physical | grep iPhone | grep -E ' connected|available \(paired\)' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -1 || true)
if [[ -z "$device" ]]; then
  echo "No iPhone found. Plug it in (or pair it over Wi-Fi in Xcode) and unlock it." >&2
  exit 1
fi

xcodegen generate -q
xcodebuild -project PhoneRacer.xcodeproj -scheme PhoneRacer -destination "id=$device" \
  -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build

app="build/Build/Products/Debug-iphoneos/Phone Racer.app"
xcrun devicectl device install app --device "$device" "$app"
xcrun devicectl device process launch --device "$device" com.phoneracer.controller.p3x24ujsh2
