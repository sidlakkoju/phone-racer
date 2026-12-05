#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
src="$root/art/env/source"
mkdir -p "$src/hdri" "$src/surfaces"

polyhaven_hdri() {
  local id=$1 res=$2
  local url=$(curl -fsS "https://api.polyhaven.com/files/$id" | python3 -c "import json,sys; print(json.load(sys.stdin)['hdri']['$res']['hdr']['url'])")
  [[ -f "$src/hdri/${url:t}" ]] || curl -fsS -o "$src/hdri/${url:t}" "$url"
  echo "${url:t} $(stat -f %z "$src/hdri/${url:t}")"
}

polyhaven_tex() {
  local id=$1 res=$2
  mkdir -p "$src/surfaces/$id"
  for map in Diffuse nor_gl arm Displacement; do
    local url=$(curl -fsS "https://api.polyhaven.com/files/$id" | python3 -c "import json,sys; print(json.load(sys.stdin)['$map']['$res']['jpg']['url'])")
    [[ -f "$src/surfaces/$id/${url:t}" ]] || curl -fsS -o "$src/surfaces/$id/${url:t}" "$url"
    echo "$id/${url:t} $(stat -f %z "$src/surfaces/$id/${url:t}")"
  done
}

ambientcg_tex() {
  local id=$1 res=$2
  mkdir -p "$src/surfaces/$id"
  local zip="$src/surfaces/$id/${id}_${res}.zip"
  [[ -f "$zip" ]] || curl -fsSL -o "$zip" "https://ambientcg.com/get?file=${id}_${res}.zip"
  (cd "$src/surfaces/$id" && unzip -oq "$zip")
  echo "$id/${zip:t} $(stat -f %z "$zip")"
}

polyhaven_hdri kloofendal_48d_partly_cloudy_puresky 16k
polyhaven_hdri qwantani_sunset_puresky 16k
polyhaven_hdri kloppenheim_02_puresky 16k
polyhaven_tex asphalt_track 4k
polyhaven_tex asphalt_pit_lane 4k
polyhaven_tex grass_ground 2k
polyhaven_tex aerial_rocks_02 2k
polyhaven_tex forest_ground_06 2k
ambientcg_tex Grass004 2K-JPG
ambientcg_tex Grass001 2K-JPG
ambientcg_tex Gravel023 2K-JPG
ambientcg_tex Carpet010 2K-JPG
