# Sourced after setting the checkout root. Use one editor for both presets.
# Device builds need the 4.8 Mobile shader lock fix and metal_sync.cpp.
source "$root/tools/godot.sh"
editor=$(racer_godot "${GODOT_IOS:-}")
tag="$RACER_GODOT_VERSION-stable"
version="$RACER_GODOT_VERSION.stable"
templates="$HOME/Library/Application Support/Godot/export_templates/$version"

# A simulator built from a different engine can link but fail to load the pack.
# Keep the source tree separate from the macOS editor's cache directory.
cache=${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}
[[ $cache == /* ]] || cache="$PWD/$cache"
sim_dir="$cache/ios-simulator/$version"
sim_lib="$sim_dir/libgodot.ios.template_debug.arm64.simulator.a"
