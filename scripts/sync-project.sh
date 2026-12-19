#!/usr/bin/env bash
# Adds every open issue and pull request of the given repos to a user-level Project, if missing.
# Idempotent and additive: never removes or archives an item, never edits issues.
#
# Usage: scripts/sync-project.sh <project-number> <owner> <repo> [repo...]
#   e.g. scripts/sync-project.sh 5 andrade-filipe relativist .github
# Needs: gh >= 2.108 with a token that has `project` and read access to the repos.
set -u
num="${1:?project number}"; owner="${2:?owner}"; shift 2
[ "$#" -gt 0 ] || { echo "no repos given" >&2; exit 2; }

have=$(gh project item-list "$num" --owner "$owner" --limit 5000 --format json \
  --jq '.items[].content.url // empty') || exit 1

added=0; kept=0
for repo in "$@"; do
  urls=$( { gh issue list -R "$owner/$repo" --state open --limit 1000 --json url --jq '.[].url';
            gh pr list    -R "$owner/$repo" --state open --limit 1000 --json url --jq '.[].url'; } ) || exit 1
  for url in $urls; do
    if printf '%s\n' "$have" | grep -Fxq "$url"; then kept=$((kept + 1)); continue; fi
    gh project item-add "$num" --owner "$owner" --url "$url" >/dev/null || exit 1
    echo "added $url"; added=$((added + 1))
  done
done
echo "project $num: $added added, $kept already there"
