#!/usr/bin/env bash
# Finds what stopped without a word, tries once more, then calls the owner.
# Its log may be public: it prints counts only. The detail goes to the issue or pull request itself.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
exec 3>&1 > /dev/null 2>&1 # nothing below can print by accident
quiet=$(date -u -d "-$MINUTES min" +%FT%TZ) seen=0 retried=0 called=0 blind=0

stuck() { # <number> <labels> <why> <command that tries again>
  if [[ " $2 " != *" retried "* ]] && "${@:4}"; then api "issues/$1/labels" -f 'labels[]=retried' && retried=$((retried + 1)); return; fi
  api "issues/$1/comments" -f body="$(text stuck "$3" "$OWNER")" && call_owner "$1" && called=$((called + 1))
}
reopen() { gh pr close "$1" && gh pr reopen "$1" && gh pr merge "$1" --auto --squash; } # only the App's token starts the checks this way
arm() { # <pull request> <run>. It enters at once, so `land` runs again (with the App, only the first command)
  gh pr merge "$1" --auto --squash && gh run rerun --job "$(gh run view "$2" --json jobs --jq '.jobs[] | select(.name | endswith("/ land")) | .databaseId')"
}
one() { # <title> <body>: a single open issue for a cause that is not one pull request's
  [ -z "$(gh issue list -l needs-owner --json title --jq ".[] | select(.title == \"$1\") | .title")" ] || return
  gh issue create -t "$1" -b "$2" -l needs-owner -a "$OWNER" && called=$((called + 1))
}

for entry in $REPOS; do # owner/name, or owner/name:pt where people read Portuguese
  GH_REPO=${entry%%:*} LINE_LANGUAGE=${entry#*:}
  case $LINE_LANGUAGE in en | pt) ;; "$entry") LINE_LANGUAGE=en ;; *) blind=$((blind + 1)); continue ;; esac
  export GH_REPO OWNER=${GH_REPO%%/*}
  default=$(gh api "repos/{owner}/{repo}" --jq .default_branch) || { blind=$((blind + 1)); continue; }
  on=${HERE_ON:-}
  if [ "$GH_REPO" != "$GITHUB_REPOSITORY" ]; then on=$(api actions/variables/AGENTS_ON --jq .value 2>&1) || [[ $on == *"HTTP 404"* ]] || { blind=$((blind + 1)); continue; }; fi # cannot tell: as if it were off
  seen=$((seen + 1))
  [ "$on" != false ] || continue
  # Held by the daily limit of the author: goes back on the next day, and it is not a failure.
  # -L 100000 below is not a limit: gh wants a number and pages until the list ends.
  held=$(gh issue list -L 100000 -l tomorrow --json number,updatedAt --jq '.[] | "\(.number) \(.updatedAt)"')
  while read -r n at; do
    [ -n "$n" ] && [ "$(date -d "$at" +%s)" -lt "$(date -d "$(today)" +%s)" ] || continue
    api "issues/$n/labels/tomorrow" -X DELETE && gh workflow run author.yml -f issue="$n" && retried=$((retried + 1))
  done <<< "$held"
  # Nobody arms what Dependabot opens. The label `hold` keeps this script away from a pull request left open on purpose.
  for n in $(gh pr list --app dependabot --json number,autoMergeRequest,labels --jq '.[] | select(.autoMergeRequest == null and all(.labels[]; .name != "hold")) | .number'); do gh pr merge "$n" --auto --squash; done
  mute=() dead=()
  prs=$(gh pr list -B "$default" -L 100000 --json number,headRefName,headRefOid,isDraft,labels,mergeable,updatedAt,autoMergeRequest,isCrossRepository \
    --jq '.[] | select(.isCrossRepository | not) | [.number, .headRefOid, .headRefName, .mergeable, (if .isDraft then "draft" else .autoMergeRequest != null end), .updatedAt, ([.labels[].name] | join(" "))] | join("|")')
  while IFS='|' read -r n sha branch mergeable armed at labels; do
    [ -n "$n" ] && [[ $armed != draft && $at < $quiet && " $labels " != *" needs-owner "* && " $labels " != *" hold "* ]] && ! grep -q "^${branch#agent/issue-} " <<< "$held" || continue
    IFS='|' read -r run conclusion < <(api "actions/workflows/pr.yml/runs?event=pull_request&head_sha=$sha" --jq '.workflow_runs[0] | select(.) | "\(.id)|\(.conclusion)"')
    # Not armed and not green: somebody is still working on it. The line arms its own.
    [[ $armed = true || ${conclusion:-} = success || $branch =~ ^(agent/issue|revert)- ]] || continue
    # The list may say UNKNOWN: asking again gets what GitHub has computed since.
    [ "$mergeable" != UNKNOWN ] || mergeable=$(api "pulls/$n" --jq 'if .mergeable == false then "CONFLICTING" else "" end')
    if [ "$mergeable" = CONFLICTING ]; then stuck "$n" retried "$(text stuck-conflict)"
    elif [ -z "${run:-}" ]; then stuck "$n" "$labels" "$(text stuck-no-check)" reopen "$n"
    elif api "issues/$n/comments" --paginate --jq '.[] | select(.user.login == "github-actions[bot]") | .body' | grep "judged:$sha"; then
      if [[ $branch == agent/issue-* ]]; then stuck "$n" "$labels" "$(text stuck-not-fixed)" gh workflow run author.yml -f issue="${branch##*-}"
      elif [[ $at < $(date -u -d "-1 day" +%FT%TZ) ]]; then stuck "$n" retried "$(text stuck-refused)"; fi
    elif [ "$conclusion" = success ] && [ "$armed" = false ]; then stuck "$n" "$labels" "$(text stuck-not-armed)" arm "$n" "$run"
    elif [ "$conclusion" = success ]; then stuck "$n" retried "$(text stuck-green "$(gh pr view "$n" --json mergeStateStatus --jq .mergeStateStatus)")"
    elif [[ " $labels " == *" retried "* ]]; then mute+=("$n")
    else stuck "$n" "$labels" "$(text stuck-undecided "$conclusion")" gh run rerun "$run" --failed; fi
  done <<< "$prs"
  if [ ${#mute[@]} -ge 3 ]; then one "$(text many-checks-title)" "$(text many-checks-body "${mute[*]/#/#}")"
  else for n in "${mute[@]}"; do stuck "$n" retried "$(text stuck-undecided-twice)"; done; fi
  while IFS='|' read -r n at labels; do
    [ -n "$n" ] && [[ $at < $quiet && " $labels " != *" needs-owner "* && " $labels " != *" tomorrow "* ]] && ! grep -q "|agent/issue-$n|" <<< "$prs" || continue
    IFS='|' read -r merged closed < <(gh pr list --head "agent/issue-$n" --state all --json mergedAt,closedAt,isCrossRepository --jq '[.[] | select((.isCrossRepository | not) and .closedAt)] | "\(any(.mergedAt))|\(map(.closedAt) | max // "")"')
    if [ "$merged" = true ]; then gh issue close "$n"; continue; fi
    if [[ -n $closed && $closed > $(api "issues/$n/events" --paginate --jq '.[] | select(.event == "labeled" and .label.name == "agent-ready") | .created_at' | tail -1) ]]; then
      api "issues/$n/labels/agent-ready" -X DELETE && api "issues/$n/comments" -f body="$(text closed-unmerged)"; continue
    fi
    if [[ " $labels " == *" retried "* ]]; then dead+=("$n"); continue; fi
    stuck "$n" "$labels" "$(text stuck-author)" gh workflow run author.yml -f issue="$n"
  done < <(gh issue list -L 100000 -l agent-ready --json number,updatedAt,labels --jq '.[] | [.number, .updatedAt, ([.labels[].name] | join(" "))] | join("|")')
  if [ ${#dead[@]} -ge 3 ]; then one "$(text many-authors-title)" "$(text many-authors-body "${dead[*]/#/#}")"
  else for n in "${dead[@]}"; do stuck "$n" retried "$(text stuck-author-twice)"; done; fi
  if [ "$(api "actions/workflows/after.yml/runs?per_page=1" --jq ".workflow_runs[0] | (.conclusion // \"success\") != \"success\" and .updated_at < \"$quiet\"")" = true ]; then
    one "$(text red-title)" "$(text red-body)"
  fi
done
echo "repositories: $seen, unreachable: $blind, tried again: $retried, owner called: $called" >&3
[ "$blind" = 0 ] # a repository out of reach is a red run, not a quiet one
