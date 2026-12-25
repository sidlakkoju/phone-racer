#!/bin/zsh
# Requires an RTX GPU, a window large enough for 1080p and the imported game.
set -euo pipefail
here=${0:A:h}
mkdir -p "$here/../../logs"
out=${1:-$(mktemp -d "$here/../../logs/dlss-test.XXXXXX")}
out=${out:A}
modes=(fsr2 dlss)
if [[ ${TEST_DLSSG:-0} == 1 ]]; then modes+=(2x); fi
for mode in "${modes[@]}"; do
  mkdir -p "$out/$mode"
  DLSS_SHOTS="$out/$mode" PHONE_RACER_PORT=0 GFX_TIER=path "$here/run.sh" "$mode" \
    --audio-driver Dummy --windowed --resolution 1920x1080 --fixed-fps 60 \
    --script res://tools/desktop/dlss_test.gd 2>&1 | tee "$out/$mode.log"
  grep -q 'Upscale scene failures 0' "$out/$mode.log"
  grep -q 'rim mean absolute luminance change' "$out/$mode.log"
  if grep -Eq '^ERROR:|SCRIPT ERROR|SHADER ERROR|^FAIL ' "$out/$mode.log"; then exit 1; fi
done
# A working fallback must never be mistaken for a successful NGX test.
for size in 1920x1080 1440x810; do
  grep -Eq "^\\[DLSS\\] Super Resolution Quality dispatched .* -> $size$" "$out/dlss.log" || {
    echo "Missing DLSS dispatch for $size. Check $out/dlss.log for a fallback." >&2
    exit 1
  }
done
if [[ ${TEST_DLSSG:-0} == 1 ]]; then
  grep -Fq '[DLSS-G] Presenting interpolated and rendered frames' "$out/2x.log"
  for size in 1920x1080 1440x810; do
    grep -Fq "[DLSS-G] 2x initialized at $size " "$out/2x.log"
  done
  mkdir -p "$out/settings"
  DLSS_SHOTS="$out/settings" PHONE_RACER_PORT=0 GFX_TIER=path "$here/run.sh" native \
    --audio-driver Dummy --windowed --resolution 1920x1080 --fixed-fps 60 \
    --script res://tools/desktop/graphics_panel_test.gd 2>&1 | tee "$out/settings.log"
  grep -q 'Graphics panel failures 0' "$out/settings.log"
  if grep -Eq '^ERROR:|SCRIPT ERROR|SHADER ERROR|^FAIL ' "$out/settings.log"; then exit 1; fi
fi
echo "Captures and logs in $out"
