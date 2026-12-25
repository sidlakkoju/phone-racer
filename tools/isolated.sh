#!/bin/bash
# Runs a command with an empty Godot user folder that keeps compiled shaders.
#
#   tools/isolated.sh godot --path game --script res://tests/menu_shots.gd
#
# A test that needs clean settings and saves often gets them from
# XDG_DATA_HOME=$(mktemp -d). That also empties the shader cache, so Godot compiles
# every shader again on all cores, and on Linux leaves the result in /tmp, which is
# usually RAM. This gives the command its own user folder on disk, copies the compiled
# shaders in, keeps any new ones for the next run, and deletes the folder at the end.
# KEEP=1 leaves the folder in place and prints its path.
#
# Linux only: Godot on macOS doesn't read XDG_DATA_HOME.
set -uo pipefail
(( $# )) || { sed -n '4s/^# *//p' "$0" >&2; exit 2; }
[[ $(uname -s) == Linux ]] || { echo "isolated.sh needs Linux" >&2; exit 2; }

user="godot/app_userdata/Phone Racer"
cache="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}"
shared="$cache/shaders"
mkdir -p "$cache/scratch" "$shared"
# A killed run can leave its folder behind; tools/scratch.sh clean deletes it.
data=$(mktemp -d "$cache/scratch/profile.XXXXXX") || exit 1
own="$data/$user"
mkdir -p "$own"

# Start from the shaders normal runs of the game have already compiled.
if [[ -z $(ls -A "$shared") ]]; then
  from="${XDG_DATA_HOME:-$HOME/.local/share}/$user/shader_cache"
  [[ -d $from ]] && cp -a --reflink=auto "$from/." "$shared/"
fi
cp -a --reflink=auto "$shared" "$own/shader_cache"
touch "$data/started"

finish() {
  # A temporary name and a rename, so a run starting now never copies half a file.
  if [[ -d $own/shader_cache ]]; then
    (cd "$own/shader_cache" && find . -type f -newer "$data/started" -print0) | while IFS= read -r -d '' f; do
      mkdir -p "$shared/${f%/*}"
      cp --reflink=auto "$own/shader_cache/$f" "$shared/$f.$$" && mv -f "$shared/$f.$$" "$shared/$f"
    done
  fi
  find "$shared" -type f -mtime +30 -delete
  if [[ -n ${KEEP:-} ]]; then echo "isolated: kept $data" >&2; else rm -rf "$data"; fi
}
trap finish EXIT

# In the background so the traps run at once. That would otherwise cut off its input,
# and makes it ignore INT, so Ctrl-C stops it with TERM.
XDG_DATA_HOME=$data "$@" <&0 &
child=$!
trap 'kill "$child" 2>/dev/null; wait "$child"; exit 143' TERM HUP
trap 'kill "$child" 2>/dev/null; wait "$child"; exit 130' INT
wait "$child"
