#!/usr/bin/env bash
# freio.sh <owner/repo> on|off: with the brake on, every pull request waits for an approval. Only the owner runs it.
# It writes the whole ruleset back with one number changed, and never switches it off.
set -euo pipefail
case ${2:-} in on) n=1 ;; off) n=0 ;; *) echo "freio.sh <owner/repo> on|off"; exit 2 ;; esac
rules="repos/$1/rulesets" id=$(gh api "repos/$1/rulesets" --jq '.[] | select(.name == "line") | .id')
gh api "$rules/$id" | jq --argjson n "$n" '{name, target, enforcement, conditions, bypass_actors, rules}
  | (.rules[] | select(.type == "pull_request") | .parameters.required_approving_review_count) = $n' |
  gh api -X PUT "$rules/$id" --input - --jq '"\(.enforcement), approvals: \(.rules[] | select(.type == "pull_request") | .parameters.required_approving_review_count)"'
# What was already green was judged before this: the guard judges it again.
gh pr list -R "$1" -L 100000 --json number,headRefOid --jq '.[] | "\(.number) \(.headRefOid)"' | while read -r n sha; do
  run=$(gh api "repos/$1/actions/workflows/pr.yml/runs?event=pull_request&head_sha=$sha" --jq '.workflow_runs[0].id // empty'); [ -n "$run" ] || continue
  gh run rerun -R "$1" --job "$(gh run view "$run" -R "$1" --json jobs --jq '.jobs[] | select(.name | endswith("/ guard")) | .databaseId')" < /dev/null 2> /dev/null &&
    echo "#$n: the guard runs again" || echo "#$n: could not run the guard again; look at this pull request"
done
