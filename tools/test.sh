#!/bin/bash
# Runs headless game tests side by side and reports one line for each.
#
#   tools/test.sh                          garage_test, rewind_test and menu_test
#   tools/test.sh rims_test touch_test     these instead
#   tools/test.sh --also rims_test         the three plus these
#
# JOBS sets how many run at once. By default that is as many as the free memory and
# the processor allow, up to 8. TIMEOUT is the limit for one test in seconds (300).
# Each test gets PHONE_RACER_PORT=0, PHONE_RACER_NO_SAVE=1 and, on Linux, a user://
# folder of its own, so tests can't see each other's files or your saved ones.
#
# Exits 1 if any test failed: a non-zero exit, a timeout, a FAIL line, a script error
# or a test that printed nothing. Logs are in logs/tests/.
set -uo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/tools/godot.sh"
godot=$(racer_godot) || exit 1

tests=(garage_test rewind_test menu_test)
case ${1:-} in
  --also) shift; tests+=("$@") ;;
  -*) sed -n '4,6s/^# *//p' "$0" >&2; exit 2 ;;
  ?*) tests=("$@") ;;
esac
for i in "${!tests[@]}"; do
  t=${tests[$i]##*/}
  tests[$i]=${t%.gd}
  [[ -f $root/game/tests/${tests[$i]}.gd ]] || { echo "no test called ${tests[$i]} in game/tests" >&2; exit 2; }
done
[[ -d $root/game/.godot/imported ]] || { echo "import the project first: $godot --headless --path game --import" >&2; exit 2; }

# About 1 GB and two processor threads a test.
if [[ -z ${JOBS:-} ]]; then
  JOBS=$(( $(getconf _NPROCESSORS_ONLN) / 2 ))
  if [[ -r /proc/meminfo ]]; then
    free=$(awk '/^MemAvailable/ { print int($2 / 1048576) }' /proc/meminfo)
    (( free < JOBS )) && JOBS=$free
  fi
  (( JOBS > 8 )) && JOBS=8
  (( JOBS < 1 )) && JOBS=1
fi

logs="$root/logs/tests"
mkdir -p "$logs"
# On disk, not in /tmp, which is RAM on Linux.
users=$(mktemp -d "$logs/users.XXXXXX") || exit 1
trap 'rm -rf "$users"' EXIT
trap 'exit 130' INT TERM

run() {
  local t=$1 log="$logs/$1.log" started=$SECONDS rc why= detail
  local limit=
  command -v timeout >/dev/null && limit="timeout -k 5 ${TIMEOUT:-300}"
  if [[ $(uname -s) == Linux ]]; then
    mkdir -p "$users/$t"
    export XDG_DATA_HOME="$users/$t"
  fi
  PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 $limit "$godot" --headless --fixed-fps 120 \
    --path "$root/game" --script "res://tests/$t.gd" > "$log" 2>&1
  rc=$?
  if (( rc == 124 || rc == 137 )); then why="timed out or was killed (exit $rc)"
  elif (( rc != 0 )); then why="exit $rc"
  elif grep -q "SCRIPT ERROR" "$log"; then why="script error"
  elif grep -qE '(^|[^A-Za-z])FAIL(ED)?([^A-Za-z]|$)' "$log"; then why="FAIL"
  elif ! grep -vqE '^(Initialize godot-rust|Godot Engine|WARNING|ERROR|   at:|[[:space:]]*$)' "$log"; then why="no output"
  fi
  if [[ -n $why ]]; then
    # Printed in one go, so tests that fail together don't mix their lines.
    detail=$(grep -E 'FAIL|SCRIPT ERROR' "$log" | head -5 | sed 's/^/        /')
    printf 'FAIL  %-28s %3ds  %s, see %s\n%s' "$t" $(( SECONDS - started )) "$why" \
      "logs/tests/$t.log" "${detail:+$detail$'\n'}"
    return 1
  fi
  printf 'PASS  %-28s %3ds\n' "$t" $(( SECONDS - started ))
}

# xargs rather than `wait -n`, which macOS's bash doesn't have. Every test runs even
# when one fails.
export -f run
export godot root logs users
[[ -n ${TIMEOUT:-} ]] && export TIMEOUT
printf '%s\n' "${tests[@]}" | xargs -P "$JOBS" -I{} bash -c 'run "$1"' _ {}
rc=$?
if (( rc == 0 )); then verdict="all passed"; else verdict="some failed"; fi
echo "${#tests[@]} tests, $verdict, ${SECONDS}s with $JOBS at a time"
(( rc == 0 ))
