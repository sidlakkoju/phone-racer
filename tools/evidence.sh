#!/usr/bin/env bash
# Adds images to this branch's evidence branch and prints the Markdown for the PR.
#
#   tools/evidence.sh shots/*.png
#
# The images go to evidence/<current branch>, which is never merged. Images already
# there stay, and a file with the same name is replaced. Your checkout, index and
# branch are not touched.
set -euo pipefail

if (($# == 0)); then
  sed -n '2,8s/^# \{0,1\}//p' "$0" >&2
  exit 2
fi
branch=$(git branch --show-current)
if [[ -z $branch || $branch == main ]]; then
  echo "Check out the pull request's branch first (now on '${branch:-a detached commit}')." >&2
  exit 1
fi
ref="refs/heads/evidence/$branch"
twice=$(for file in "$@"; do basename "$file"; done | sort | uniq -d)
if [[ -n $twice ]]; then
  echo "Two files are called $twice, and only one would be kept. Rename them first. Nothing was pushed." >&2
  exit 1
fi

parent=$(git ls-remote origin "$ref" | cut -f1)
if [[ -n $parent ]]; then
  git fetch --quiet origin "$ref"
fi
index=$(mktemp -d)
trap 'rm -rf "$index"' EXIT
export GIT_INDEX_FILE="$index/index"
if [[ -n $parent ]]; then
  git read-tree "$parent"
fi
for file in "$@"; do
  if [[ ! -s $file ]]; then
    echo "$file is missing or empty. Nothing was pushed." >&2
    exit 1
  fi
  git update-index --add --cacheinfo "100644,$(git hash-object -w "$file"),$(basename "$file")"
done
commit=$(git commit-tree "$(git write-tree)" ${parent:+-p "$parent"} -m "Evidence for $branch")
git push --quiet origin "${commit}:${ref}"

repo=$(git config --get remote.origin.url | sed -E 's#^.*github\.com[:/]##; s#\.git$##')
encoded() { perl -e '$_ = shift; s/([^A-Za-z0-9._\/-])/sprintf "%%%02X", ord $1/ge; print' "$1"; }
echo "Pushed to evidence/$branch. For the PR description, with a real caption each:"
for file in "$@"; do
  name=$(basename "$file")
  echo "![${name%.*}](https://raw.githubusercontent.com/$repo/evidence/$(encoded "$branch/$name"))"
done
