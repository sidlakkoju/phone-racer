#!/bin/zsh
set -uo pipefail

root=${0:A:h:h}
game="$root/game"
work=${WORK:-$root/logs/tune}
islands=${ISLANDS:-4}
mkdir -p "$work"
cd "$game"

run_islands() {
  local stage=$1 start=$2 seed_base=$3
  shift 3
  for i in $(seq 1 $islands); do
    (env "$@" SEED=$((seed_base + i)) START=$start OUT="$work/${stage}_island$i.tres" LOG="$work/${stage}_island$i.log" \
      godot --headless --fixed-fps 120 --path . --script res://tests/ai_tune.gd > /dev/null 2>&1) &
  done
  wait
}

best_of() {
  local stage=$1 best="" best_lap=999
  for i in $(seq 1 $islands); do
    local lap=$(grep -o "overall [0-9.]*" "$work/${stage}_island$i.log" | tail -1 | awk '{print $2}')
    if [[ -n "$lap" ]] && (( lap < best_lap )); then best_lap=$lap; best="$work/${stage}_island$i.tres"; fi
  done
  echo "$best"
}

report() {
  echo "   best: $1 $(grep -o 'overall [0-9.]*' ${1%.tres}.log | tail -1)"
}

echo "1/7 geometry check and racing line seed"
godot --headless --path . --script res://tests/ai_line_build.gd | grep -E "tightest|best lambda|save"

echo "2/7 evolution: conservative margins, 28 line knots"
run_islands s1 "" 0 LINE_EDGE=1.2 LINE_CURB=0.2 POP=12 ELITE=4 GENS=40
s1=$(best_of s1); report $s1

echo "3/7 evolution: full road width"
run_islands s2 "$s1" 10 LINE_EDGE=0.95 LINE_CURB=0.45 POP=12 ELITE=4 GENS=40
s2=$(best_of s2); report $s2

echo "4/7 evolution: kerbs to their outer edge, 40 line knots"
run_islands s3 "$s2" 20 LINE_EDGE=0.9 LINE_CURB=0.55 KNOTS=40 POP=16 ELITE=5 GENS=60
s3=$(best_of s3); report $s3

echo "5/7 evolution: robust fitness (worst of two laps, pace noise, heavy grass penalty)"
run_islands s4 "$s3" 30 KNOTS=40 EVAL_LAPS=2 NOISE=0.005 OFF_PENALTY=3 POP=16 ELITE=5 GENS=40
s4=$(best_of s4); report $s4

echo "6/7 skill level calibration"
cp "$s4" "$work/track_tune.tres"
MODE=levels START="$work/track_tune.tres" LOG="$work/levels.log" godot --headless --fixed-fps 120 --path . --script res://tests/ai_tune.gd | grep -E "LEVEL|CALIBRATED"

echo "7/7 install"
if [[ -f "$game/ai/track_tune.tres" ]]; then cp "$game/ai/track_tune.tres" "$work/previous_track_tune.tres"; fi
cp "$work/track_tune.tres" "$game/ai/track_tune.tres"
echo "installed game/ai/track_tune.tres (previous copy in $work)"
echo "validate with a race batch, for example: cd game && LEVEL=3 CARS=7 LAPS=4 godot --headless --fixed-fps 120 --path . --script res://tests/ai_test.gd"
