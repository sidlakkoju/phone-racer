# Sourced by the exporter and the template installer so they agree on the
# version directory. The simulator builds its own library with PATH's Godot.
ios_engine() {
  local preset=$1
  editor=godot
  if [[ $preset == iOS ]]; then
    local sidecar="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}/godot-4.8/Godot.app/Contents/MacOS/Godot"
    if [[ -n ${GODOT_IOS:-} ]]; then
      editor=$GODOT_IOS
    elif [[ -x "$sidecar" ]]; then
      editor=$sidecar
    fi
  fi
  version=$("$editor" --version | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?\.stable') || {
    echo "Could not identify a stable Godot editor at $editor" >&2
    return 1
  }
  # The paced loader also needs the Mobile shader lock fix in 4.8
  # (godotengine/godot#123312). See metal_sync.cpp for the driver setting.
  if [[ $preset == iOS && $version != 4.8.* ]]; then
    echo "iPhone export requires Godot 4.8 stable. Found $version. Set GODOT_IOS to the 4.8 executable." >&2
    return 1
  fi
}
