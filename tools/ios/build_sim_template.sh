#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/ios/engine.sh"
src="$sim_dir/src"
mkdir -p "$sim_dir"
if [[ ! -d "$src" ]]; then
  git clone -q --depth 1 --branch "$tag" https://github.com/godotengine/godot.git "$src"
fi
if [[ ! -x "$cache/venv/bin/scons" ]]; then
  python3 -m venv "$cache/venv"
  "$cache/venv/bin/pip" -q install scons
fi
cd "$src"
"$cache/venv/bin/scons" platform=ios target=template_debug arch=arm64 simulator=yes disable_path_overrides=no -j$(sysctl -n hw.ncpu)
cp "bin/${sim_lib:t}" "$sim_lib"
echo "arm64 simulator template built: $sim_lib"
