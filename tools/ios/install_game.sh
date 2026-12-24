#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
mode=${1:-release}
config=$([[ $mode == debug ]] && echo Debug || echo Release)
device=$(xcrun devicectl list devices 2>/dev/null | grep physical | grep -E 'iPhone|iPad' | grep -E ' connected|available \(paired\)' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | head -1 || true)
if [[ -z "$device" ]]; then
  echo "No iPhone or iPad found. Plug it in (or pair it over Wi-Fi in Xcode) and unlock it." >&2
  exit 1
fi
"$root/tools/ios/export.sh" $mode
cd "$root/build/ios"
xcodebuild -project PhoneRacerGame.xcodeproj -scheme PhoneRacerGame -configuration $config -destination "id=$device" \
  -derivedDataPath dd -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build
app="dd/Build/Products/$config-iphoneos/PhoneRacerGame.app"
xcrun devicectl device install app --device "$device" "$app"
xcrun devicectl device process launch --device "$device" com.phoneracer.game.p3x24ujsh2
