#!/bin/zsh
set -euo pipefail
version=$(godot --version | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?\.stable')
tag=${version%.stable}-stable
cache=${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}
src="$cache/godot-${tag%-stable}"
out="$cache/libgodot.ios.template_debug.arm64.simulator.a"
mkdir -p "$cache"
if [[ ! -d "$src" ]]; then
  git clone -q --depth 1 --branch "$tag" https://github.com/godotengine/godot.git "$src"
fi
if [[ ! -x "$cache/venv/bin/scons" ]]; then
  python3 -m venv "$cache/venv"
  "$cache/venv/bin/pip" -q install scons
fi
cd "$src"
"$cache/venv/bin/scons" platform=ios target=template_debug arch=arm64 simulator=yes disable_path_overrides=no -j$(sysctl -n hw.ncpu)
cp bin/libgodot.ios.template_debug.arm64.simulator.a "$out"
echo "arm64 simulator template built: $out"
