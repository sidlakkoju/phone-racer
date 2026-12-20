#!/bin/zsh
set -euo pipefail
root=${0:A:h:h:h}
source "$root/tools/godot.sh"
godot=$(racer_godot)
"$root/tools/env/fetch_env_assets.sh"
cd "$root/sim"
cargo build --release -p racer_envbake
baked="$root/art/env/source/hdri/baked"
./target/release/env_bake "$root/art/env/source/hdri/kloofendal_48d_partly_cloudy_puresky_16k.hdr" "$baked" sunny 16384 10
./target/release/env_bake --cut-sun "$root/art/env/source/hdri/qwantani_sunset_puresky_16k.hdr" "$baked" golden 16384 10
./target/release/env_bake "$root/art/env/source/hdri/kloppenheim_02_puresky_16k.hdr" "$baked" night 16384 10
cd "$root"
for name in sunny golden night; do
  "$godot" --script tools/env/import_sky.gd -- "$baked" $name game/env/hd/sky game/env/sky
done
cd "$root/game"
"$godot" --headless --path . --script ../tools/env/pack_surfaces.gd
"$godot" --headless --import --path .
echo "environment assets built in game/env/hd"
