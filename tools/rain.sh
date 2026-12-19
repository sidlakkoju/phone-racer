#!/usr/bin/env bash
# Run from a built, imported checkout. Keep the experiment out of saved settings.
set -euo pipefail
cd "$(dirname "$0")/.."
export PHONE_RACER_NO_SAVE=1 PHONE_RACER_MENU=0
export PHONE_RACER_BENCH=res://tools/rain/rain.gd
export CONTACT_SHADOW=0.93 GFX_TIER=default GFX_AA=taa GFX_SCALE=1
export GFX_SET="ssr=1,ssr_steps=80,ssao_quality=2,shadow_distance=95,shadow_soft_quality=2,aniso_detail=1,car_probe=1,car_probe_distance=95"
case "${1:-drive}" in
  drive) ;;
  onboard) export RAIN_ONBOARD=1 ;;
  film) export RAIN_FILM=1 PHONE_RACER_PORT=0 ;;
  bench) export CAR=2 PHONE_RACER_PORT=0
    shift
    exec godot --path game --script res://tests/race_fps.gd "$@" ;;
  *) echo "Usage: tools/rain.sh [drive|onboard|film|bench] [Godot flags...]" >&2; exit 2 ;;
esac
if (( $# )); then shift; fi
exec godot --path game "$@"
