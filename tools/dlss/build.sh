#!/bin/zsh
# Build the experimental Linux Vulkan player outside the game checkout.
# PHONE_RACER_DLSS_JOBS controls parallelism. Extra arguments go to SCons.
set -euo pipefail
here=${0:A:h}
cache=${PHONE_RACER_DLSS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/phone-racer/dlss}
jobs=${PHONE_RACER_DLSS_JOBS:-4}
sdk_version=310.9.16

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo "The DLSS experiment requires Linux x86_64." >&2
  exit 1
fi
if [[ $jobs != <1-> ]]; then
  echo "PHONE_RACER_DLSS_JOBS must be a positive integer." >&2
  exit 1
fi
mkdir -p "$cache/runtime" "$cache/ngx-cache"
cache=${cache:A}
engine="$cache/engine"
sdk="$cache/sdk"

clone_pinned() {
  local dir=$1 repo=$2 tag=$3 revision=$4
  shift 4
  if [[ ! -e "$dir" ]]; then
    git clone --depth 1 --branch "$tag" "$@" "https://github.com/$repo.git" "$dir"
  fi
  if [[ ! -d "$dir/.git" || $(git -C "$dir" rev-parse HEAD) != "$revision" ]]; then
    echo "Expected $repo $revision in $dir. Choose a fresh PHONE_RACER_DLSS_CACHE." >&2
    exit 1
  fi
}

clone_pinned "$engine" godotengine/godot 4.8-stable 6b1d9928daae3867beddb1110a99468b4b09cf34
clone_pinned "$sdk" NVIDIA/DLSS "v$sdk_version" 9981c6350dc58c0ce21f024fd65e31e851c31689 --filter=blob:none --sparse
lib="$sdk/lib/Linux_x86_64"
if [[ ! -f "$lib/rel/libnvidia-ngx-dlss.so.$sdk_version" || ! -f "$lib/rel/libnvidia-ngx-dlssg.so.$sdk_version" ]]; then
  git -C "$sdk" sparse-checkout set include lib/Linux_x86_64
fi
for name in dlss dlssg; do
  runtime="libnvidia-ngx-$name.so.$sdk_version"
  ln -sfn "$lib/rel/$runtime" "$cache/runtime/$runtime"
  ln -sfn "$runtime" "$cache/runtime/libnvidia-ngx-$name.so"
done

# Preserve object files between invocations and refuse a conflicting engine patch.
patches=(godot-4.8 frame-generation live-settings direct-present)
# Find the most recent applied stage. Later stages can change context lines
# of earlier ones, so checking the earlier stages first is unreliable.
for ((i=${#patches}; i>0; --i)); do
  if git -C "$engine" apply --reverse --check "$here/$patches[i].patch" 2>/dev/null; then
    break
  fi
done
for ((i=i+1; i<=${#patches}; ++i)); do
  git -C "$engine" apply "$here/$patches[i].patch"
done
for src in "$here"/{ngx_bridge,racer_dlss,fg_ngx,fg_present,frame_generation}.{cpp,h}; do
  dest="$engine/drivers/vulkan/${src:t}"
  cmp -s "$src" "$dest" || cp "$src" "$dest"
done

venv="$cache/.venv"
if [[ ! -x "$venv/bin/python" ]]; then
  uv venv --python 3.13 "$venv"
fi
uv pip install --python "$venv/bin/python" 'scons==4.11.1' 'zstandard==0.26.0'
export PATH="$venv/bin:$PATH"
export PHONE_RACER_NGX_SDK="$sdk"
cd "$engine"
exec nice -n 6 scons platform=linuxbsd target=template_release arch=x86_64 \
  optimize=speed use_llvm=yes linker=lld lto=none debug_symbols=no \
  vulkan=yes use_volk=yes opengl3=yes wayland=no \
  accesskit=no \
  disable_path_overrides=no -j"$jobs" "$@"
