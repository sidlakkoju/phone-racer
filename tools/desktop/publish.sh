#!/bin/bash
# Only the publication job has write permission. Never execute a release artifact.
set -euo pipefail
export GH_REPO="${GITHUB_REPOSITORY:-sidlakkoju/roadster-racing}"
repo="repos/$GH_REPO"
[[ $GITHUB_SHA =~ ^[a-f0-9]{40}$ ]]
mac=Roadster-Racing-macOS.zip
others=(Roadster-Racing-{Linux-x86_64,Windows-x86_64}.zip)
title="Roadster Racing for desktop"
assets=$(gh api "$repo/releases/tags/desktop" --jq '.assets')
digest() {
  jq -er --arg name "$1" '.[] | select(.name == $name) | .digest | select(test("^sha256:[0-9a-f]{64}$")) | ltrimstr("sha256:")' <<<"$assets"
}

# CI has no signing key. Only the release Mac can promote a new Mac ZIP.
if [[ ${1:-} == --mac-only ]]; then
  desktop_sha=$(gh api "$repo/git/ref/tags/desktop" --jq .object.sha)
  cd "$2"
  [[ $(uname) == Darwin ]]
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  ditto -x -k "$mac" "$work"
  app="$work/Roadster Racing.app"
  codesign --verify --deep --strict "$app"
  codesign --verify -R='anchor apple generic and identifier "com.sidlakkoju.roadsterracing" and certificate leaf[subject.OU] = "P3X24UJSH2"' "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=4 "$app"
  : > SHA256SUMS
  for file in "${others[@]}"; do
    hash=$(digest "$file")
    printf '%s  %s\n' "$hash" "$file" >> SHA256SUMS
  done
  shasum -a 256 "$mac" >> SHA256SUMS
  files=("$mac" SHA256SUMS)
  mac_status="Notarized $GITHUB_SHA"
else
  desktop_sha=$GITHUB_SHA
  cd dist
  for file in "${others[@]}"; do unzip -tq "$file"; done
  sha256sum "${others[@]}" > SHA256SUMS
  hash=$(digest "$mac")
  printf '%s  %s\n' "$hash" "$mac" >> SHA256SUMS
  files=("${others[@]}" SHA256SUMS)
  mac_status=$(jq -er --arg name "$mac" '.[] | select(.name == $name) | (.label // "")' <<<"$assets")
  if [[ ! $mac_status =~ ^Notarized\ [a-f0-9]{40}$ ]]; then
    mac_status="Previous build, notarization unverified"
  fi
fi
notes="Linux and Windows built from $desktop_sha. macOS universal: $mac_status. Unzip the entire archive before launching."

# Builds may finish out of order. Serialize publication and only promote HEAD.
if [[ $(gh api "$repo/commits/main" --jq .sha) != "$GITHUB_SHA" ]]; then
  echo "A newer merge is already on main. Skipping stale builds."
  exit 0
fi
# Finish all large transfers before moving a single permanent download URL.
prefix="next-${GITHUB_RUN_ID:-local-$$}-${GITHUB_RUN_ATTEMPT:-1}"
uploads=()
for file in "${files[@]}"; do
  cp "$file" "$prefix-$file"
  uploads+=("$prefix-$file")
done
gh release upload desktop "${uploads[@]}"
rm -f "${uploads[@]}"
current=$(gh api "$repo/releases/tags/desktop" --jq '.assets')
for file in "${others[@]}" "$mac" SHA256SUMS; do
  before=$(digest "$file")
  after=$(assets="$current" digest "$file")
  [[ $before == "$after" ]] || { echo "Release changed during upload. Retry." >&2; exit 1; }
done
assets=$current
asset_id() {
  jq -er --arg name "$1" '.[] | select(.name == $name) | .id' <<<"$assets"
}
rename() {
  gh api -X PATCH "$repo/releases/assets/$1" -f name="$2" --silent
}
for file in "${files[@]}"; do
  old=$(asset_id "$file")
  new=$(asset_id "$prefix-$file")
  if [[ $file == "$mac" ]]; then
    gh api -X PATCH "$repo/releases/assets/$new" -f label="$mac_status" --silent
  fi
  rename "$old" "previous-$old-$file"
  if ! rename "$new" "$file"; then
    rename "$old" "$file"
    exit 1
  fi
  gh api -X DELETE "$repo/releases/assets/$old" --silent
done
if [[ ${1:-} != --mac-only ]]; then
  gh api -X PATCH "$repo/git/refs/tags/desktop" -f sha="$GITHUB_SHA" -F force=true --silent
fi
gh release edit desktop --title "$title" --notes "$notes"
