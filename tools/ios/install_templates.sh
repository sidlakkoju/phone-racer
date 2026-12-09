#!/bin/zsh
set -euo pipefail
version=$(godot --version | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?\.stable')
tag=${version%.stable}-stable
dest="$HOME/Library/Application Support/Godot/export_templates/$version"
if [[ -f "$dest/ios.zip" ]]; then
  echo "iOS export templates for $version are already installed"
  exit 0
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "Downloading the Godot $tag export templates (about 1.3 GB)..."
curl -fL --progress-bar -o "$work/templates.tpz" "https://github.com/godotengine/godot/releases/download/$tag/Godot_v${tag}_export_templates.tpz"
unzip -q -o "$work/templates.tpz" templates/ios.zip templates/version.txt -d "$work"
mkdir -p "$dest"
cp "$work/templates/ios.zip" "$work/templates/version.txt" "$dest/"
echo "iOS export templates installed in $dest"
