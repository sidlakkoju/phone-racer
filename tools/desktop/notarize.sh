#!/bin/bash
# Sign a trusted CI export on a Mac. Never modify the input ZIP.
set -euo pipefail
setup=false
if [[ ${1:-} == --setup ]]; then
  setup=true
  shift
fi
if [[ $# != 2 || ! $2 =~ ^[0-9a-f]{64}$ ]]; then
  echo "Usage: $0 [--setup] archive.zip expected-sha256" >&2
  exit 2
fi
[[ $(shasum -a 256 "$1" | awk '{print $1}') == "$2" ]] || { echo "Wrong archive digest" >&2; exit 1; }
identity=$(security find-identity -v -p codesigning ${SIGNING_KEYCHAIN:+"$SIGNING_KEYCHAIN"} | awk '/"Developer ID Application: .*\(P3X24UJSH2\)"/ {print $2}')
[[ $identity =~ ^[0-9A-Fa-f]{40}$ ]] || { echo "Expected one valid Developer ID Application identity for P3X24UJSH2" >&2; exit 1; }
auth=()
if [[ -n ${NOTARY_PROFILE:-} ]]; then
  auth=(--keychain-profile "$NOTARY_PROFILE")
else
  dir="${NOTARY_KEY_DIR:-$HOME/.config/phone-racer/testflight}"
  keys=("$dir"/AuthKey_*.p8)
  [[ ${#keys[@]} == 1 && -r ${keys[0]} && -r $dir/issuer-id ]] || { echo "Set NOTARY_PROFILE or configure the team API key" >&2; exit 1; }
  id=${keys[0]##*/AuthKey_}
  auth=(--key "${keys[0]}" --key-id "${id%.p8}" --issuer "$(cat "$dir/issuer-id")")
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="Roadster Racing.app"
identifier=com.sidlakkoju.roadsterracing
filename=Roadster-Racing-macOS.zip
if $setup; then
  app="Roadster Setup.app"
  identifier+=.setup
  filename=Roadster-Setup-macOS.zip
fi
out="$(dirname "$1")/notarized"
mkdir -p "$work/export" "$out"
ditto -x -k "$1" "$work/export"
bundle="$work/export/$app"
[[ $(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist") == "$identifier" ]]
codesign --verify --deep --strict "$bundle"
targets=("$bundle")
if ! $setup; then
  targets=("$bundle/Contents/Frameworks/libracer_godot.dylib" "$bundle")
fi
for target in "${targets[@]}"; do
  codesign --force --options runtime --timestamp --sign "$identity" "$target"
done
codesign --verify --deep --strict "$bundle"
ditto -c -k --keepParent "$bundle" "$work/submit.zip"
xcrun notarytool submit "$work/submit.zip" "${auth[@]}" --wait --output-format json > "$work/result.json" || { cat "$work/result.json"; exit 1; }
cat "$work/result.json"
[[ $(plutil -extract status raw "$work/result.json") == Accepted ]]
xcrun stapler staple "$bundle"
zip="$work/$filename"
ditto -c -k --sequesterRsrc "$work/export" "$zip"
ditto -x -k "$zip" "$work/check"
final="$work/check/$app"
codesign --verify --deep --strict "$final"
xcrun stapler validate "$final"
spctl --assess --type execute --verbose=4 "$final"
mv "$zip" "$out/"
shasum -a 256 "$out/$filename"
