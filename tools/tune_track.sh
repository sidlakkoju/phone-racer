#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
cd "$root/sim"
"$root/tools/heavy.py" --gb 4 cargo build --release -p racer_tune
WORK=${WORK:-$root/logs/tune} INSTALL=${INSTALL:-1} "$root/tools/heavy.py" --gb 1 ./target/release/racer_tune pipeline
echo "validate with a race batch, for example: cd game && LEVEL=3 CARS=7 LAPS=4 godot --headless --fixed-fps 120 --path . --script res://tests/race_batch.gd"
