#!/bin/zsh
# Builds the web engine: Godot's web export template without the parts of the
# engine the game doesn't use (tools/web/engine.profile.json), so the browser
# downloads and compiles less. See "The web engine" in tools/web/README.md.
#
#   tools/web/build_engine.sh             build it, and record it in tools/web/engine.lock
#   tools/web/build_engine.sh --publish   and upload it as the release build_web.sh fetches
#
# Takes about 15 minutes on 16 cores. Needs the Emscripten tools/build_web.sh uses
# and Node with tools/web's packages (npm ci) for the class list. Set GODOT_SRC
# to use a Godot checkout of the tag that is already there.
set -euo pipefail

# SHA-256 of stdin: sha256sum on Linux, shasum on macOS.
sha256() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-64; }
root=${0:A:h:h:h}
godot_tag=4.7.2-stable
em_version=4.0.20
profile="$root/tools/web/engine.profile.json"
cache=${XDG_CACHE_HOME:-$HOME/.cache}/phone-racer

emsdk=${EMSDK:-$HOME/.local/emsdk}
if [[ ! -x "$emsdk/emsdk" ]]; then
  echo "Installing Emscripten $em_version in $emsdk"
  git clone -q --depth 1 --branch "$em_version" https://github.com/emscripten-core/emsdk.git "$emsdk"
fi
if [[ ! -d "$emsdk/upstream/emscripten" ]] || ! grep -q "$em_version" "$emsdk/upstream/emscripten/emscripten-version.txt" 2>/dev/null; then
  "$emsdk/emsdk" install $em_version >/dev/null
  "$emsdk/emsdk" activate $em_version >/dev/null
fi
source "$emsdk/emsdk_env.sh" >/dev/null 2>&1

src=${GODOT_SRC:-$cache/godot-$godot_tag}
if [[ ! -f "$src/SConstruct" ]]; then
  echo "Fetching Godot $godot_tag"
  git clone -q --depth 1 --branch $godot_tag https://github.com/godotengine/godot.git "$src"
fi
[[ $(git -C "$src" describe --tags --exact-match 2>/dev/null) == $godot_tag ]] || { echo "$src is not Godot $godot_tag" >&2; exit 1; }
[[ -z $(git -C "$src" status --porcelain --untracked-files=no) ]] || { echo "$src has local changes" >&2; exit 1; }
if [[ ! -x "$cache/scons/bin/scons" ]]; then
  python3 -m venv "$cache/scons"
  "$cache/scons/bin/pip" install -q scons==4.9.1
fi

# The official template's flags (production=yes: thin LTO and -Os on the web) and
# the profile: its disabled_build_options turn modules and engine parts off, and
# its disabled_classes leave classes out of ClassDB, so the linker drops their code.
(cd "$src" && "$cache/scons/bin/scons" -j${JOBS:-$(nproc)} platform=web target=template_release \
  dlink_enabled=yes threads=no production=yes optimize=size build_profile="$profile")

built="$src/bin/godot.web.template_release.wasm32.nothreads.dlink.zip"
sha=$(sha256 < "$built")
engine="$cache/web-engine/$sha/web_dlink_nothreads_release.zip"
mkdir -p "${engine:h}"
cp "$built" "$engine"
cat > "$root/tools/web/engine.lock" <<EOF
# The web engine tools/build_web.sh exports with. Written by tools/web/build_engine.sh.
sha256 $sha
profile $(sha256 < "$profile")
godot $godot_tag
emscripten $em_version
EOF
node "$root/tools/web/engine_classes.mjs" "$engine"
unzip -l "$engine" | grep wasm
echo "web engine ${sha[1,12]} in $engine"

if [[ ${1:-} == --publish ]]; then
  tag=web-engine-${sha[1,12]}
  if gh release view $tag >/dev/null 2>&1; then
    echo "release $tag is already up"
  else
    gh release create $tag "$engine" --prerelease --title "Web engine ${sha[1,12]}" --notes \
      "Godot $godot_tag web export template (dlink, no threads, release) built by tools/web/build_engine.sh with Emscripten $em_version from tools/web/engine.profile.json $(sha256 < "$profile" | cut -c1-12). SHA-256 $sha. tools/build_web.sh downloads it."
  fi
fi
