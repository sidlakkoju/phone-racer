#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/ios/engine.sh"
src="$sim_dir/src"
mkdir -p "$sim_dir"
if [[ ! -d "$src" ]]; then
  git clone -q --depth 1 --branch "$tag" https://github.com/godotengine/godot.git "$src"
fi
# A previous engine's SCons may use the older Python shipped with Xcode.
venv="$sim_dir/venv"
if [[ ! -x "$venv/bin/scons" ]]; then
  if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))'; then
    echo "The Godot simulator build needs Python 3.10 or newer on PATH." >&2
    exit 1
  fi
  python3 -m venv "$venv"
  "$venv/bin/python" -m pip -q install 'scons>=4.4,<5'
fi
cd "$src"
"$venv/bin/scons" platform=ios target=template_debug arch=arm64 simulator=yes disable_path_overrides=no -j$(sysctl -n hw.ncpu)
cp "bin/${sim_lib:t}" "$sim_lib"
echo "arm64 simulator template built: $sim_lib"
