#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
grips=(${=GRIPS:-0.8 1.0 1.15 1.55 1.7})
car=${CAR:-gt3rs}
export CAR=$car
base=${BASE:-$root/game/ai/$car/track_tune.tres}
seed_for() {
  local g=$1 best=$base best_d=99 f
  for f in $out/track_tune_g*.tres(N); do
    local fg=${${f:t:r}#track_tune_g}
    local d=$(( fg > g ? fg - g : g - fg ))
    if (( d < best_d )); then best_d=$d; best=$f; fi
  done
  local bg=${BASE_GRIP:-1.3}
  local d0=$(( g > bg ? g - bg : bg - g ))
  (( d0 <= best_d )) && best=$base
  echo $best
}
work=${WORK:-$root/logs/tune_grip}
out=$root/game/ai/$car/grip
mkdir -p "$work" "$out"
cd "$root/sim"
"$root/tools/heavy.py" --gb 4 cargo build --release -p racer_tune
tuner=./target/release/racer_tune

for g in $grips; do
  echo "== tyre grip $g"
  start=$(seed_for $g)
  echo "starting from ${start:t}"
  GRIP=$g WORK=$work NAME=g${g}_line START=$start OUT=$work/g${g}_line.tres KNOTS=40 GENS=${LINE_GENS:-50} SEED=11 \
    $tuner stage | grep -E "done"
  GRIP=$g WORK=$work NAME=g${g}_robust START=$work/g${g}_line.tres OUT=$work/g${g}.tres KNOTS=40 GENS=${ROBUST_GENS:-50} \
    EVAL_LAPS=3 EVAL_SEEDS=4 NOISE=0.005 OFF_PENALTY=4 TRAFFIC=4 SEED=12 $tuner stage | grep -E "done"
  checks=$(GRIP=$g WORK=$work START=$work/g${g}.tres SEEDS=10 LAPS=3 $tuner verify | grep -E "VERIFY")
  echo "$checks" | tail -3
  if echo "$checks" | grep -qE "off [1-9]|spins [1-9]|resets [1-9]"; then
    echo "grip $g: verification laps not clean, not installed"
    continue
  fi
  GRIP=$g WORK=$work START=$work/g${g}.tres OUT=$out/track_tune_g${g}.tres $tuner levels | grep -E "CALIBRATED"
done
echo "grip table in game/ai/$car/grip (the base tune game/ai/$car/track_tune.tres covers its own grip)"
