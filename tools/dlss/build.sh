#!/bin/zsh
# Build the experimental Linux Vulkan player outside the game checkout.
# PHONE_RACER_DLSS_JOBS controls parallelism. Extra arguments go to SCons.
set -euo pipefail
here=${0:A:h}
cache=${PHONE_RACER_DLSS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/phone-racer/dlss}
export PHONE_RACER_DLSS_JOBS=${PHONE_RACER_DLSS_JOBS:-4}

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo "The DLSS experiment requires Linux x86_64." >&2
  exit 1
fi
if [[ $PHONE_RACER_DLSS_JOBS != <1-> ]]; then
  echo "PHONE_RACER_DLSS_JOBS must be a positive integer." >&2
  exit 1
fi
mkdir -p "$cache"
cache=${cache:A}

venv="$cache/.venv"
if [[ ! -x "$venv/bin/python" ]]; then
  uv venv --python 3.13 "$venv"
fi
uv pip install --python "$venv/bin/python" 'scons==4.11.1' 'zstandard==0.26.0'
exec nice -n 6 "$venv/bin/python" "$here/release.py" --comparison "$cache/godot-dlss" "$@"
