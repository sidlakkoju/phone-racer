#!/bin/zsh
set -euo pipefail

root=${0:A:h:h}
if [[ -n "${BLENDER:-}" ]]; then
  blender=$BLENDER
elif [[ -x /Applications/Blender.app/Contents/MacOS/Blender ]]; then
  blender=/Applications/Blender.app/Contents/MacOS/Blender
else
  blender=blender
fi
models="$root/controller/PhoneRacer/Models"
stage="$root/controller/build/phone_export"
godot_out="$stage/godot"
usdz_out="$stage/models"
log="$stage/export.log"
tools="$root/tools/phone_assets"

rm -rf "$stage"
mkdir -p "$godot_out" "$usdz_out"
: > "$log"

convert() {
  "$blender" -b --factory-startup --python-exit-code 1 -P "$tools/glb_to_usdz.py" -- "$@" >> "$log" 2>&1 || {
    echo "Blender conversion failed for $1 (see $log)" >&2
    exit 1
  }
  grep PHONE_ASSET "$log" | tail -1
}

if [[ -f "$root/game/tools/export_phone_assets.gd" ]]; then
  source "$root/tools/godot.sh"
  godot_bin=$(racer_godot)
  echo "Exporting tracks and catalog from Godot"
  (cd "$root/game" && OUT="$godot_out" "$godot_bin" --headless --path . --script res://tools/export_phone_assets.gd "OUT=$godot_out" >> "$log" 2>&1) || {
    echo "Godot export failed (see $log)" >&2
    exit 1
  }
  if grep -q "SCRIPT ERROR" "$log" || [[ ! -f "$godot_out/catalog.json" ]] || [[ -z "$(print -l "$godot_out"/track_*.glb(N))" ]]; then
    echo "Godot export produced errors or no tracks (see $log)" >&2
    exit 1
  fi
else
  echo "game/tools/export_phone_assets.gd not found: exporting cars only, without tracks or catalog" >&2
fi

python3 "$tools/car_sources.py" "$root/game" "$godot_out/catalog.json" > "$stage/cars.json"
for car in $(python3 -c 'import json,sys; print(" ".join(c["id"] for c in json.load(open(sys.argv[1]))))' "$stage/cars.json"); do
  source=$(python3 -c 'import json,sys; print(next(c["source"] for c in json.load(open(sys.argv[1])) if c["id"] == sys.argv[2]))' "$stage/cars.json" "$car")
  if [[ -n "$source" ]]; then
    convert "$source" "$usdz_out/car_$car.usdz" --max-tris 100000000
  else
    standin=($(python3 -c 'import json,sys; s=next(c["standin"] for c in json.load(open(sys.argv[1])) if c["id"] == sys.argv[2]); print(s["length"], s["width"], s["wheelbase"], s["track"], s["wheel_radius"], s["wheel_width"], *s["color"])' "$stage/cars.json" "$car"))
    "$blender" -b --factory-startup --python-exit-code 1 -P "$tools/make_standin.py" -- "$usdz_out/car_$car.usdz" \
      --length $standin[1] --width $standin[2] --wheelbase $standin[3] --track $standin[4] \
      --wheel-radius $standin[5] --wheel-width $standin[6] --color $standin[7] $standin[8] $standin[9] >> "$log" 2>&1 || {
      echo "Blender stand-in failed for $car (see $log)" >&2
      exit 1
    }
    grep PHONE_ASSET "$log" | tail -1
  fi
done

for glb in "$godot_out"/track_*.glb(N); do
  name=${glb:t:r}
  convert "$glb" "$usdz_out/$name.usdz" --max-tris 160000 --min-object-tris 2000 --sharp-angle 50
done

if [[ -f "$godot_out/catalog.json" ]]; then
  cp "$godot_out/catalog.json" "$usdz_out/catalog.json"
elif [[ -f "$models/catalog.json" ]]; then
  cp "$models/catalog.json" "$usdz_out/catalog.json"
fi

mkdir -p "$models"
rsync -a --delete --exclude .stamp "$usdz_out/" "$models/"
touch "$models/.stamp"
du -sh "$models"
echo "phone models written to controller/PhoneRacer/Models"
