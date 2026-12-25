#!/usr/bin/env bash
# Python with Pillow and NumPy, which the system Python lacks on both machines.
#
#   tools/py.sh script.py args...     or  -c '...'  or a script on stdin
#
# The first run makes a virtual environment in ~/.cache/phone-racer. Later runs reuse it.
set -euo pipefail

cache=${PHONE_RACER_CACHE:-$HOME/.cache/phone-racer}
# One per Python version, because an upgrade leaves the old packages behind.
env=$cache/py-$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')
if ! "$env/bin/python" -c 'import PIL, numpy' 2> /dev/null; then
  mkdir -p "$cache"
  # Built aside and moved into place, so agents starting together can't see half of it.
  new=$(mktemp -d "$cache/py.XXXXXX")
  if ! { python3 -m venv "$new" && "$new/bin/python" -m pip install --quiet --disable-pip-version-check pillow numpy; } >&2; then
    rm -rf "$new"
    exit 1
  fi
  if ! perl -e 'exit !rename shift, shift' "$new" "$env"; then
    if "$env/bin/python" -c 'import PIL, numpy' 2> /dev/null; then
      rm -rf "$new"  # another agent was faster
    else
      rm -rf "$env"
      mv "$new" "$env"
    fi
  fi
fi
exec "$env/bin/python" "$@"
