#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/ios/engine.sh"
if [[ -f "$templates/ios.zip" ]]; then
  echo "iOS export templates for $version are already installed"
  exit 0
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "Downloading the Godot $tag export templates (about 1.3 GB)..."
curl -fL --progress-bar -o "$work/templates.tpz" "https://github.com/godotengine/godot/releases/download/$tag/Godot_v${tag}_export_templates.tpz"
unzip -q -o "$work/templates.tpz" templates/ios.zip templates/version.txt -d "$work"
mkdir -p "$templates"
cp "$work/templates/ios.zip" "$work/templates/version.txt" "$templates/"
echo "iOS export templates installed in $templates"
