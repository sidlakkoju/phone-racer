#!/usr/bin/env bash
# Run from a built, imported checkout. Keep the experiment out of saved settings.
set -euo pipefail
source "$(dirname "$0")/godot.sh"
godot=$(racer_godot)
cd "$(dirname "$0")/.."
export PHONE_RACER_NO_SAVE=1 PHONE_RACER_MENU=0
export PHONE_RACER_BENCH=res://tools/rain/rain.gd
export CONTACT_SHADOW=0.93 GFX_TIER=default GFX_AA=taa GFX_SCALE=1
export GFX_SET="ssr=1,ssr_steps=80,ssao_quality=2,shadow_distance=95,shadow_soft_quality=2,aniso_detail=1,car_probe=1,car_probe_distance=95"
mode="${1:-drive}"
if (( $# )); then shift; fi
case "${1:-}" in
  roadster|gt3rs|classic) export RAIN_CAR="$1"; shift ;;
esac
case "${RAIN_CAR:-roadster}" in
  roadster|gt3rs|classic) ;;
  *) echo "Choose roadster, gt3rs or classic." >&2; exit 2 ;;
esac
case "$mode" in
  drive) ;;
  onboard) export RAIN_ONBOARD=1 ;;
  film) export RAIN_FILM=1 PHONE_RACER_PORT=0 ;;
  bench) export PHONE_RACER_PORT=0
    unset CAR # The scene hook selects the requested car by catalog ID.
    exec "$godot" --path game --script res://tests/race_fps.gd "$@" ;;
  *) echo "Usage: tools/rain.sh [drive|onboard|film|bench] [roadster|gt3rs|classic] [Godot flags...]" >&2; exit 2 ;;
esac
exec "$godot" --path game "$@"
