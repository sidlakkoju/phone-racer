#!/bin/bash
# Only the publication job has write permission. Never execute a release artifact.
set -euo pipefail
repo="repos/$GITHUB_REPOSITORY"
cd dist
zips=(Roadster-Racing-{Linux-x86_64,Windows-x86_64,macOS}.zip)
for file in "${zips[@]}"; do unzip -tq "$file"; done
sha256sum "${zips[@]}" > SHA256SUMS
files=("${zips[@]}" SHA256SUMS)
title="Roadster Racing for desktop"
notes="Built from $GITHUB_SHA. Unzip the entire archive before launching. The macOS universal app is ad-hoc signed and has not been notarized."

# Builds may finish out of order. Serialize publication and only promote HEAD.
if [[ $(gh api "$repo/commits/main" --jq .sha) != "$GITHUB_SHA" ]]; then
  echo "A newer merge is already on main. Skipping stale builds."
  exit 0
fi
if ! gh release view desktop >/dev/null; then
  gh release create desktop "${files[@]}" --title "$title" --notes "$notes" --target "$GITHUB_SHA"
  exit 0
fi

# Finish all large transfers before moving a single permanent download URL.
prefix="next-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
for file in "${files[@]}"; do mv "$file" "$prefix-$file"; done
gh release upload desktop "$prefix"-*
assets=$(gh api "$repo/releases/tags/desktop" --jq '.assets')
asset_id() {
  jq -er --arg name "$1" '.[] | select(.name == $name) | .id' <<<"$assets"
}
rename() {
  gh api -X PATCH "$repo/releases/assets/$1" -f name="$2" --silent
}
for file in "${files[@]}"; do
  old=$(asset_id "$file")
  new=$(asset_id "$prefix-$file")
  rename "$old" "previous-$old-$file"
  if ! rename "$new" "$file"; then
    rename "$old" "$file"
    exit 1
  fi
  gh api -X DELETE "$repo/releases/assets/$old" --silent
done
gh api -X PATCH "$repo/git/refs/tags/desktop" -f sha="$GITHUB_SHA" -F force=true --silent
gh release edit desktop --title "$title" --notes "$notes"
