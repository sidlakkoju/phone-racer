#!/bin/bash
# Temporary folders on disk, for builds, captures and test profiles.
#
#   dir=$(tools/scratch.sh new rain-shots)   make a folder and print its path
#   tools/scratch.sh list                    what is using space here and in /tmp
#   tools/scratch.sh clean [days]            delete folders here idle for 3 days (or [days])
#
# On most Linux systems /tmp is a tmpfs: its files live in RAM and swap until someone
# deletes them, and count against the memory limit of whoever wrote them. Folders here
# are in ~/.cache/phone-racer/scratch (PHONE_RACER_CACHE moves it). `clean` only ever
# deletes from there. It never touches /tmp, where files may belong to anyone.
set -euo pipefail
home="${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}/scratch"

# True if anything in the folder, or the folder itself, changed in the last $2 days.
recent() { [[ -n $(find "$1" -mtime "-$2" -print 2>/dev/null | head -1) ]]; }

# Sizes of the given folders, largest first. du fails on files it can't read; list the rest.
largest() { { du -xsh "$@" 2>/dev/null || true; } | sort -rh | sed -n '1,20p'; }

case ${1:-} in
  new)
    name=${2:-scratch}
    [[ $name =~ ^[A-Za-z0-9._-]+$ ]] || { echo "use letters, digits, dots and dashes in the name" >&2; exit 2; }
    mkdir -p "$home"
    mktemp -d "$home/$name.XXXXXX"
    ;;
  list)
    shopt -s nullglob
    dirs=("$home"/*/)
    if (( ${#dirs[@]} )); then
      echo "On disk, $home:"
      largest "${dirs[@]}"
    fi
    if [[ $(uname -s) == Linux && $(findmnt -no FSTYPE /tmp) == tmpfs ]]; then
      echo "In RAM, /tmp ($(df -h --output=used /tmp | tail -1 | tr -d ' ') used):"
      mapfile -d '' -t files < <(find /tmp -mindepth 1 -maxdepth 1 -user "$(id -un)" -print0)
      if (( ${#files[@]} )); then largest "${files[@]}"; fi
    fi
    ;;
  clean)
    days=${2:-3}
    [[ $days =~ ^[0-9]+$ && $days -gt 0 ]] || { echo "days must be a whole number above 0" >&2; exit 2; }
    [[ -d $home ]] || exit 0
    for dir in "$home"/*/; do
      dir=${dir%/}
      [[ -d $dir && ! -L $dir ]] || continue
      recent "$dir" "$days" && continue
      if [[ -n $(find "$dir" -name .git -print -quit) ]]; then
        echo "kept $dir: it has a git checkout, which may hold unsaved work"
        continue
      fi
      size=$(du -sh "$dir" | cut -f1)
      rm -rf "$dir"
      echo "deleted $dir ($size)"
    done
    ;;
  *) sed -n '4,6s/^# *//p' "$0" >&2; exit 2 ;;
esac
