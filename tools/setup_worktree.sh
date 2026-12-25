#!/bin/zsh
# Makes a fresh checkout ready to run: the native library and Godot's import cache.
#
#   tools/setup_worktree.sh
#
# Run it after `git worktree add`, or again after a rebase. It starts from the import
# cache the last run kept (~/.cache/phone-racer/import, PHONE_RACER_CACHE moves it) and
# then runs Godot's import, which checks every file and reimports what differs, so an
# old cache costs time, never correctness. An existing game/.godot is used as it is.
# PHONE_RACER_NO_CACHE=1 builds and imports from nothing.
set -euo pipefail
root=${0:A:h:h}
source "$root/tools/godot.sh"
godot=$(racer_godot)
export PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1

"$root/tools/build_native.sh"

# Copy-on-write where the filesystem has it (Btrfs, XFS, APFS), so a copy is instant
# and shares its blocks.
clone() {
  if [[ $(uname -s) == Darwin ]]; then
    cp -Rpc "$1" "$2" 2>/dev/null || { rm -rf "$2"; cp -Rp "$1" "$2" }
  else
    cp -a --reflink=auto "$1" "$2"
  fi
}

cache="$root/game/.godot"
store="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}/import/$("$godot" --version)"
seeded=
if [[ ! -e "$cache" && -z ${PHONE_RACER_NO_CACHE:-} && -d "$store/current" ]]; then
  # Through a temporary name: a half-copied cache must not look like a finished one.
  part="$root/game/.godot.part.$$"
  trap 'rm -rf "$part"' EXIT
  if clone "$store/current" "$part"; then
    mv "$part" "$cache"
    seeded=1
  else
    rm -rf "$part"
  fi
fi

mkdir -p "$cache"
log="$cache/setup_import.log"
"$godot" --headless --path "$root/game" --import > "$log" 2>&1 \
  || { code=$?; tail -20 "$log" >&2; echo "import failed (exit $code; 137 is usually out of memory), see $log" >&2; exit 1 }
if grep -q "SCRIPT ERROR" "$log"; then
  grep -A2 "SCRIPT ERROR" "$log" | head -12 >&2
  echo "the import reported script errors, see $log" >&2
  exit 1
fi
echo "assets imported${seeded:+ (from the shared import cache)}"

# Keep this import for the next checkout. Readers copy from `current`, so it is
# replaced by renames and the one before it is removed afterwards.
if [[ -z ${PHONE_RACER_NO_CACHE:-} ]]; then
  mkdir -p "$store"
  rm -rf "$store"/lock(N/mm+10)  # left by a run that was killed
  if mkdir "$store/lock" 2>/dev/null; then
    trap 'rm -rf "$store/lock"' EXIT
    clone "$cache" "$store/lock/new"
    [[ -d "$store/current" ]] && mv "$store/current" "$store/lock/old"
    mv "$store/lock/new" "$store/current"
  fi
fi
