#!/usr/bin/env bash
# Runs a headless Godot script or test and fails if anything went wrong.
#
#   tools/gd.sh logs/probe.gd                       any script, inside or outside the repo
#   tools/gd.sh stint_plan_test                     a test by name, from game/tests/
#   GD_TIMEOUT=300 tools/gd.sh ai_test              the default is 120 seconds per script
#
# tools/test.sh runs the standard tests side by side, but doesn't import new classes.
#
# Compared with calling godot yourself:
# - the exit code is 1 for a SCRIPT ERROR too. Godot reports those and still exits 0.
# - it imports first when a class or an asset is new, moved or changed, and puts back
#   the .import files that rewrites.
# - it leaves the phone's UDP port and your saved settings alone, and it can't hang.
set -uo pipefail

if (($# == 0)); then
  sed -n '2,15s/^# \{0,1\}//p' "$0" >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tools/godot.sh"
godot=$(racer_godot) || exit 1
export PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1

# Godot looks classes up in this cache, and only --import refreshes it.
cache=$root/game/.godot/global_script_class_cache.cfg
if ! compgen -G "$root/game/bin/libracer_godot.*" > /dev/null || [[ ! -s $cache ]]; then
  echo "This checkout has no native library or import cache. Run tools/setup_worktree.sh first." >&2
  exit 1
fi

mkdir -p "$root/logs"
work=$(mktemp -d "$root/logs/gd.XXXXXX")
child= locked= biggest_file=unlimited
cleanup() {
  [[ -n $child ]] && kill "$child" 2> /dev/null
  [[ -n $locked ]] && rmdir "$lock"
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# Runs a command for at most $1 seconds with its output in $work/log. macOS has no timeout
# command.
limited() {
  local seconds=$1
  shift
  (
    ulimit -f "$biggest_file"
    exec perl -e 'alarm shift; exec @ARGV or exit 127' "$seconds" "$@"
  ) > "$work/log" 2>&1 &
  child=$!
  wait "$child" 2> /dev/null
  local code=$?
  child=
  return "$code"
}

stamp=$root/game/.godot/gd-sh-imported
why_import() {
  local file line name
  while IFS=: read -r file line; do
    name=$(sed -E 's/^class_name +([A-Za-z0-9_]+).*/\1/' <<< "$line")
    if ! grep -q "&\"$name\"" "$cache"; then
      echo "$name in $file is new"
      return
    elif ! grep -qF "\"res://$file\"" "$cache"; then
      echo "$name moved to $file"
      return
    fi
  done < <(cd "$root/game" && grep -rEo --include='*.gd' '^class_name +[A-Za-z0-9_]+' scripts tools tests 2> /dev/null)
  # An asset is behind if it changed after the last import. A checkout sets the time to now.
  local since=$cache
  [[ $stamp -nt $cache ]] && since=$stamp
  file=$(cd "$root/game" && git ls-files -co --exclude-standard -- '*.png' '*.jpg' '*.webp' '*.svg' '*.exr' '*.hdr' '*.glb' '*.gltf' '*.obj' '*.wav' '*.ogg' '*.mp3' '*.ttf' '*.otf' '*.csv' |
    while IFS= read -r f; do [[ $f -nt $since ]] && echo "$f" && break; done)
  [[ -n $file ]] && echo "$file changed"
}

if [[ -n $(why_import) ]]; then
  # One import at a time in a checkout, or the second takes the first's changes for yours.
  lock=$root/logs/gd-import.lock
  tries=0
  until mkdir "$lock" 2> /dev/null; do
    if ((++tries > 900)); then
      echo "Another import has held $lock for 15 minutes. Delete it if nothing is importing." >&2
      exit 1
    fi
    sleep 1
  done
  locked=1
  why=$(why_import)
  if [[ -n $why ]]; then
    echo "Importing first: $why" >&2
    before=$(git -C "$root" diff --name-only)
    if ! limited 900 "$root/tools/heavy.py" --gb 3 --wait 600 "$godot" --headless --path "$root/game" --import; then
      tail -n 5 "$work/log" >&2
      echo "The import failed." >&2
      exit 1
    fi
    touch "$stamp"
    while IFS= read -r file; do
      if [[ $file == *.import ]] && ! grep -qxF "$file" <<< "$before"; then
        git -C "$root" checkout --quiet -- "$file"
      fi
    done < <(git -C "$root" diff --name-only)
  fi
  rmdir "$lock"
  locked=
fi

# An error on every frame writes 20 MB a second, so a script stops at 50 MB.
biggest_file=51200
failed=0
for script in "$@"; do
  if [[ -f $script ]]; then
    path=$(cd "$(dirname "$script")" && pwd)/$(basename "$script")
  elif [[ -f $root/game/tests/${script%.gd}.gd ]]; then
    path=res://tests/${script%.gd}.gd
  elif [[ $script == res://* ]]; then
    path=$script
  else
    echo "No script $script, here or in game/tests/." >&2
    failed=1
    continue
  fi
  limited "${GD_TIMEOUT:-120}" "$godot" --headless --fixed-fps 120 --path "$root/game" --script "$path"
  code=$?
  # The same error every frame says nothing new: show each once, with its count.
  grep -vE '^(Godot Engine v|Initialize godot-rust|$)' "$work/log" | awk '
    /SCRIPT ERROR|^ERROR/ { key = $0; if (seen[key]++) { skip = 1; next } }
    /^   +(at:|GDScript backtrace|\[)/ { if (skip) next }
    { skip = 0; print }
    END { for (k in seen) if (seen[k] > 1) print "(" seen[k] " times) " k }'
  errors=$(grep -c 'SCRIPT ERROR' "$work/log")
  name=$(basename "$path" .gd)
  if ((code == 142)); then
    echo "== $name FAILED: still running after ${GD_TIMEOUT:-120} s. A script has to call quit()."
    failed=1
  elif ((code == 153)); then
    echo "== $name FAILED: stopped after 50 MB of output, $errors script errors"
    failed=1
  elif ((code != 0)); then
    echo "== $name FAILED: exit code $code, $errors script errors"
    failed=1
  elif ((errors)); then
    echo "== $name FAILED: $errors script errors, although Godot exited with 0"
    failed=1
  elif [[ $path == */tests/* ]] && grep -qE '(^|[^A-Za-z])FAIL(ED)?([^A-Za-z]|$)' "$work/log"; then
    echo "== $name FAILED: it printed FAIL, although Godot exited with 0"
    failed=1
  else
    echo "== $name passed"
  fi
done
exit "$failed"
