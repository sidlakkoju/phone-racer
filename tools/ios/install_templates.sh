#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/ios/engine.sh"
if [[ -f "$templates/ios.zip" ]]; then
  echo "iOS export templates for $version are already installed"
  exit 0
fi
echo "Downloading the Godot $tag iOS export template (about 190 MB)..."
python3 "$root/tools/web/fetch_templates.py" \
  "https://github.com/godotengine/godot/releases/download/$tag/Godot_v${tag}_export_templates.tpz" "$templates" ios.zip
echo "iOS export templates installed in $templates"
