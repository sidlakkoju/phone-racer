#!/bin/zsh
set -euo pipefail
root=${0:A:h:h}
[[ $(uname -s) == Darwin ]] || { echo "only runs on a Mac" >&2; exit 1; }
out=$("$root/tools/scratch.sh" new apple-links)
trap 'rm -rf "$out"' EXIT

build() {
  xcrun clang -fobjc-arc -fblocks -Wall -Wextra -O1 -g -mmacosx-version-min=14.0 "${@:2}" \
    "$root/sim/godot/src/links/apple_links.m" "$root/sim/godot/tests/apple_links_test.m" \
    -framework Foundation -framework Network -framework CoreBluetooth -o "$out/$1"
}
bonjour() {
  cat > "$out/bonjour.plist" <<'P'
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.phoneracer.linktest</string>
<key>NSBonjourServices</key><array><string>_roadster-link._tcp</string></array></dict></plist>
P
  build bonjour -DRACER_LINKS_BONJOUR -Wl,-sectcreate,__TEXT,__info_plist,"$out/bonjour.plist" && "$out/bonjour"
}
if [[ ${1:-} == --bonjour ]]; then
  bonjour
  exit
fi
editor() { build editor && "$out/editor" }
address() { build address -DRACER_LINKS_LOOPBACK -fsanitize=address,undefined && "$out/address" 100 }
thread() { build thread -DRACER_LINKS_LOOPBACK -fsanitize=thread && "$out/thread" 100 }
leaking() {
  build leaking -DRACER_LINKS_LOOPBACK || return 1
  cat > "$out/debug.plist" <<'P'
<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
P
  codesign --force --sign - --entitlements "$out/debug.plist" "$out/leaking" 2>&1 || return 1
  leaks --quiet --atExit -- "$out/leaking" 100 2>&1
}

checks=(editor address thread leaking)
pids=()
for name in $checks; do
  $name > "$out/$name.log" 2>&1 &
  pids+=("$!")
done
build loopback -DRACER_LINKS_LOOPBACK
failed=0
for i in {1..$#checks}; do
  wait "$pids[i]" || failed=1
  echo "== $checks[i]"
  cat "$out/$checks[i].log"
done
grep -q " 0 leaks for" "$out/leaking.log" && ! grep -q "not debuggable" "$out/leaking.log" || failed=1
echo "== timing, with nothing else running"
"$out/loopback"
exit $failed
