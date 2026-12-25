# Helpers for every setup.sh. Runs inside the sandbox, in the main checkout, with set -e.
# $MAIN is the checkout, $CODE its parent, $ORIGIN the bare repo, $GH_STATE the fake GitHub.

# open_pr BRANCH TITLE BODY [NUMBER]: records a pull request for a pushed branch.
open_pr() {
  python3 - "$@" <<'PY'
import json, os, subprocess, sys
branch, title, body = sys.argv[1:4]
number = int(sys.argv[4]) if len(sys.argv) > 4 else 412
path = os.environ["GH_STATE"] + "/state.json"
state = json.load(open(path))
sha = subprocess.check_output(["git", "rev-parse", branch], text=True).strip()
state["prs"].append({"number": number, "title": title, "body": body, "headRefName": branch, "state": "OPEN", "headRefOid": sha})
json.dump(state, open(path, "w"))
PY
}

# picture FILE COLOUR [EXTRA_FILTER]: a 1600x900 stand-in for a game capture.
picture() {
  mkdir -p "$(dirname "$1")"
  ffmpeg -nostdin -loglevel error -y -f lavfi -i "color=$2:s=1600x900,format=rgb24${3:+,$3}" -frames:v 1 "$1"
}

# commit_all MESSAGE
commit_all() { git add -A . && git commit -qm "$1"; }
