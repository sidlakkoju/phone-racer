#!/bin/zsh
# Builds, imports and launches the game so you can test a change.
#
#   tools/play.sh                 the checkout this script is in
#   tools/play.sh <branch>        a branch, local or on origin
#   tools/play.sh <PR number>     a pull request's head, e.g. tools/play.sh 17
#
# A branch or PR is checked out (detached) in a separate play worktree next
# to this checkout, ../<repo>-play, so your own checkout, its uncommitted
# changes and other agents' worktrees are left alone. Anything changed
# inside the play worktree is thrown away on the next run.
#
# Your menu settings (game/tuning/race.tres: car, graphics tier, lighting)
# are copied into the play worktree so the game opens the way you left it.
#
# Extra arguments after the branch go to Godot, e.g. tools/play.sh main --fullscreen.
# Set GODOT to use a specific Godot binary.
set -euo pipefail

root=${0:A:h:h}

if [[ -n ${GODOT:-} ]]; then
  godot=$GODOT
elif command -v godot >/dev/null; then
  godot=godot
elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
  godot=/Applications/Godot.app/Contents/MacOS/Godot
else
  echo "Godot not found: put godot on PATH or set GODOT" >&2
  exit 1
fi

case "$(uname -s)" in
  Darwin) lib=libracer_godot.dylib ;;
  Linux) lib=libracer_godot.so ;;
  *) echo "unsupported platform: $(uname -s)" >&2; exit 1 ;;
esac

dir=$root
if (( $# > 0 )) && [[ $1 != -* ]]; then
  want=$1
  shift
  git -C "$root" fetch --quiet origin
  if [[ $want == <-> ]]; then
    git -C "$root" fetch --quiet origin "pull/$want/head"
    ref=$(git -C "$root" rev-parse FETCH_HEAD)
    label="PR #$want"
  elif git -C "$root" rev-parse --verify --quiet "origin/$want^{commit}" >/dev/null; then
    ref=$(git -C "$root" rev-parse "origin/$want")
    label="origin/$want"
  elif git -C "$root" rev-parse --verify --quiet "$want^{commit}" >/dev/null; then
    ref=$(git -C "$root" rev-parse "$want")
    label=$want
  else
    echo "no branch, commit or PR called '$want'" >&2
    exit 1
  fi
  dir="${root:h}/${root:t}-play"
  if [[ -e $dir/.git ]]; then
    git -C "$dir" checkout --quiet --force --detach "$ref"
    git -C "$dir" clean --quiet -fd
  else
    git -C "$root" worktree add --quiet --detach "$dir" "$ref"
  fi
  if [[ -f $root/game/tuning/race.tres ]]; then
    cp "$root/game/tuning/race.tres" "$dir/game/tuning/race.tres"
  fi
  echo "Playing $label ($(git -C "$dir" log -1 --format='%h %s')) in $dir"
else
  echo "Playing this checkout ($(git -C "$root" log -1 --format='%h %s'))"
fi

# Share one Cargo target directory with this checkout, so a branch only
# recompiles what it changed.
echo "Building the native library"
(cd "$dir/sim" && CARGO_TARGET_DIR="$root/sim/target" cargo build --release --quiet -p racer_godot)
mkdir -p "$dir/game/bin"
rm -f "$dir/game/bin/$lib"
cp "$root/sim/target/release/$lib" "$dir/game/bin/$lib"

# Running the game without the editor doesn't re-import changed models,
# textures or script classes, so do it here.
echo "Importing assets"
log="$dir/game/.godot/play_import.log"
mkdir -p "$dir/game/.godot"
"$godot" --headless --path "$dir/game" --import >"$log" 2>&1 || true
if grep -q "SCRIPT ERROR" "$log"; then
  echo "The import reported script errors (full log: $log):" >&2
  grep "SCRIPT ERROR" "$log" | head -5 >&2
fi

echo "Launching"
exec "$godot" --path "$dir/game" "$@"
