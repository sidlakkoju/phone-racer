#!/bin/zsh
# Same path, internal resolution and jitter for both temporal upscalers.
set -euo pipefail
cd "${0:A:h:h:h}"
cache=${PHONE_RACER_DLSS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/phone-racer/dlss}
player="${cache:A}/godot-dlss/bin/godot.linuxbsd.template_release.x86_64.llvm"
if [[ ! -x "$player" ]]; then
  echo 'Build the experimental player with tools/dlss/build.sh first.' >&2
  exit 1
fi
if [[ ! -f game/bin/libracer_godot.so || ! -f game/.godot/extension_list.cfg ]]; then
  echo 'Run tools/build_native.sh and import game/ with Godot 4.8 first.' >&2
  exit 1
fi
export PHONE_RACER_NO_SAVE=1
# Load NVIDIA's runtime in every mode, so the Graphics menu can switch between them.
export GODOT_DLSS=1 GODOT_DLSS_FRAME_GENERATION=1
export GFX_TIER=${GFX_TIER:-path}
export GFX_DLSSG=0
case ${1:-dlss} in
  2x)     export GFX_DLSSG=1 GFX_DLSS=1 GFX_AA=fsr2 GFX_SCALE=0.6666667 ;;
  dlss)   export GFX_DLSS=1 GFX_AA=fsr2 GFX_SCALE=0.6666667 ;;
  fsr2)   export GFX_DLSS=0 GFX_AA=fsr2 GFX_SCALE=0.6666667 ;;
  native) export GFX_DLSS=0 GFX_AA=taa  GFX_SCALE=1 ;;
  *) echo 'Usage: tools/dlss/run.sh [dlss|2x|fsr2|native] [Godot arguments...]' >&2; exit 2 ;;
esac
if (( $# )); then shift; fi
# Interactive play must use the game's default port advertised by the QR code.
# Keep scripts and headless runs off the live controller's socket.
for arg in "$@"; do
  case "$arg" in
    --|++) break ;;
    --headless|--script|-s) export PHONE_RACER_PORT=${PHONE_RACER_PORT:-0}; break ;;
  esac
done
exec "$player" --display-driver x11 --rendering-driver vulkan --path game "$@"
