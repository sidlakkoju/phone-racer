# Sourced by Bash and Zsh. Keep the editor, CI and export templates in sync.
RACER_GODOT_VERSION=4.8
RACER_EM_VERSION=6.0.12

racer_godot() {
  local editor=${1:-${GODOT:-}} version
  local cached="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}/godot-$RACER_GODOT_VERSION/Godot.app/Contents/MacOS/Godot"
  if [[ -z $editor ]]; then
    if [[ -x "$cached" ]]; then
      editor=$cached
    elif command -v godot >/dev/null; then
      editor=godot
    elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
      editor=/Applications/Godot.app/Contents/MacOS/Godot
    else
      echo "Install Godot $RACER_GODOT_VERSION stable or set GODOT to its executable." >&2
      return 1
    fi
  fi
  # Export scripts change directories after resolving the editor.
  if [[ $editor == */* && $editor != /* ]]; then
    editor=$PWD/$editor
  fi
  version=$("$editor" --version) || return 1
  case "$version" in
    "$RACER_GODOT_VERSION.stable"|"$RACER_GODOT_VERSION.stable."*) ;;
    *)
      echo "Expected Godot $RACER_GODOT_VERSION stable. Found $version at $editor. Set GODOT to the matching editor." >&2
      return 1 ;;
  esac
  printf '%s\n' "$editor"
}
