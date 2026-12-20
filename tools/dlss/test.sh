#!/bin/zsh
# Requires an RTX GPU, a window large enough for 1080p and the imported game.
set -euo pipefail
here=${0:A:h}
out=${1:-$(mktemp -d)}
out=${out:A}
for mode in fsr2 dlss; do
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
echo "Captures and logs in $out"
