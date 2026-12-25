#!/bin/zsh
# Builds the native library into game/bin.
#
# A finished build is kept in ~/.cache/phone-racer/native (PHONE_RACER_CACHE moves
# it), keyed by every input: the files in sim/, the Rust toolchain, the platform and
# the build's environment. Another checkout with the same inputs copies the library
# instead of compiling it. PHONE_RACER_NO_CACHE=1 always runs cargo.
set -euo pipefail
root=${0:A:h:h}
cd "$root/sim"
case "$(uname -s)" in
  Darwin) lib=libracer_godot.dylib ;;
  Linux) lib=libracer_godot.so ;;
  *) echo "unsupported platform: $(uname -s)" >&2; exit 1 ;;
esac

digest() { if (( $+commands[sha256sum] )); then sha256sum; else shasum -a 256; fi }
key() {
  {
    print -r -- "$(rustc -vV) $(uname -sm)"
    env | LC_ALL=C grep -E '^(CARGO_(PROFILE|BUILD|TARGET|ENCODED)|RUST(C|FLAGS|UP_TOOLCHAIN)|CC|CFLAGS|MACOSX_DEPLOYMENT_TARGET)' \
      | grep -vE '^CARGO_(TARGET_DIR|BUILD_JOBS|BUILD_TARGET_DIR)=' | LC_ALL=C sort || true
    cat "$root/tools/build_native.sh" "${CARGO_HOME:-$HOME/.cargo}"/config{,.toml}(N)
    find . -path ./target -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do
      print -r -- "$f $(wc -c < "$f")"
      cat "$f"
    done
  } | digest | cut -c1-32
}

install_library() {
  mkdir -p "$root/game/bin"
  # Replace the file, never write into it: a running game may have it mapped.
  cp "$1" "$root/game/bin/.$lib.$$"
  mv -f "$root/game/bin/.$lib.$$" "$root/game/bin/$lib"
}

store="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}/native"
if [[ -z ${PHONE_RACER_NO_CACHE:-} ]]; then
  entry="$store/$(key)"
  if [[ -f "$entry/$lib" ]]; then
    install_library "$entry/$lib"
    touch "$entry"
    cat "$entry/warnings" >&2
    echo "native library installed in game/bin/$lib (cached build)"
    exit 0
  fi
fi

log=$(mktemp)
trap 'rm -f "$log"' EXIT
"$root/tools/heavy.py" --gb 4 cargo build --release -p racer_godot -p racer_tune 2>&1 | tee "$log" >&2
built="${CARGO_TARGET_DIR:-target}/release/$lib"
install_library "$built"
echo "native library installed in game/bin/$lib"

# Keep it, unless a source changed while cargo ran. Written aside and renamed, so
# another checkout never sees half an entry.
if [[ -z ${PHONE_RACER_NO_CACHE:-} && "$store/$(key)" == "$entry" ]]; then
  mkdir -p "$store"
  part=$(mktemp -d "$store/.part.XXXXXX")
  cp "$built" "$part/$lib"
  # Everything but progress and waiting lines, to repeat when the entry is used.
  grep -vE '^ *(heavy:|Compiling|Finished|Fresh|Downloading|Downloaded|Updating|Locking|Blocking|Adding) ' "$log" > "$part/warnings" || true
  if [[ -e "$entry" ]]; then rm -rf "$part"; else mv "$part" "$entry"; fi
  rm -rf "$store"/*(N/om[13,-1])
fi
