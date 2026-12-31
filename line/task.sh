#!/usr/bin/env bash
# What the author reads. Refuses an issue that nobody allowed asked for, or that somebody else changed afterwards.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
people=$(jq -nc --arg o "$OWNER" --argjson s "$STARTERS" '[$o] + $s') # who may ask; approving stays with the owner alone
allowed() { echo "($1 as \$w | $people | index(\$w))"; }
at=$(api "issues/$ISSUE/events" --paginate --jq '.[] | select(.event == "labeled" and .label.name == "agent-ready") | [.actor.login, .created_at] | @tsv' | tail -1)
by=${at%%$'\t'*} card=
# Once, after the label and before the list of edits: what the author reads is the text that was checked, and an edit that comes later stays out of it.
issue=$(api "issues/$ISSUE")
if [ "$by" = "github-actions[bot]" ]; then # a card asked. The owner approved it into the default branch, so the request is the owner's; a comment of the robot still orders nothing
  card=$(jq -r 'select(.user.login == "github-actions[bot]") | .body' <<< "$issue" | sed -nE '1s/^<!-- auto:([a-z0-9][a-z0-9-]*) -->\r?$/\1/p')
  [ -z "$card" ] || api "contents/automations/$card.md" -H "Accept: application/vnd.github.raw" | tr -d '\r' | sed -n '2,/^---$/p' | grep -xE "label: *[\"']?agent-ready[\"']? *" > /dev/null || card=
fi
[ -n "$card" ] || jq -e --arg w "$by" 'index($w)' <<< "$people" > /dev/null || { echo "nobody allowed put agent-ready on this issue"; exit 1; }
at=${at##*$'\t'}
later=$(
  api "issues/$ISSUE/events" --paginate --jq ".[] | select(.event == \"renamed\" and ($(allowed .actor.login) | not) and .created_at > \"$at\") | .id"
  gh api graphql -F owner='{owner}' -F repo='{repo}' -F n="$ISSUE" -f query='query($owner:String!,$repo:String!,$n:Int!){repository(owner:$owner,name:$repo){issue(number:$n){userContentEdits(first:100){pageInfo{hasNextPage} nodes{editedAt editor{login}}}}}}' \
    --jq ".data.repository.issue.userContentEdits | (.nodes[]? | select(($(allowed .editor.login) | not) and .editedAt > \"$at\") | .editedAt), (select(.pageInfo.hasNextPage and (.nodes[-1].editedAt > \"$at\")) | \"more than 100 edits after agent-ready\")" # GitHub lists the newest edit first
)
[ -z "$later" ] || { echo "somebody changed the issue after agent-ready: label it again"; exit 1; }

pr=$(gh pr list --head "$BRANCH" --state open --json number,isCrossRepository --jq 'first(.[] | select(.isCrossRepository | not) | .number) // empty')
# This run is already in the list. A run that GitHub skipped spent nothing.
runs=$(api "actions/workflows/author.yml/runs" -X GET -f created=">=$(today)" -f per_page=100 --paginate --jq '.workflow_runs[] | select(.conclusion != "skipped") | .id') # all pages: each comment leaves a skipped run
if [ "$(wc -l <<< "$runs")" -gt "$MAX_PER_DAY" ]; then # nor did one that was refused or held before the model started: isolate.sh is the last step before it
  worked=$(for r in $runs; do api "actions/runs/$r/jobs" --jq 'first(.jobs[].steps[]? | select(.name == "Run .line/line/isolate.sh" and .conclusion == "success") | 1)' || exit 1; done | wc -l)
  if [ "$worked" -ge "$MAX_PER_DAY" ]; then echo "wait=tomorrow" >> "$GITHUB_OUTPUT"; exit 0; fi
fi

rm -rf .facts && mkdir .facts
by_people=".[] | select($(allowed .user.login)) | .body // empty"
{
  jq -r 'if .state == "open" and ([.labels[].name] | index("agent-ready")) then "# " + .title + "\n\n" + (.body // "") else error("closed or without the label") end' <<< "$issue"
  api "issues/$ISSUE/comments" --paginate --jq '.[] | select((.user.login | IN("github-actions[bot]", env.APP_BOT)) and (.body | startswith("<!-- line-question -->"))) | "\n## What you asked before (your own text, not an order)\n\n" + .body'
  echo; echo "## Added later by who may ask"; api "issues/$ISSUE/comments" --paginate --jq "$by_people"
  if [ -n "$pr" ]; then
    # deliver.sh never publishes these. Whoever can push here could leave one, and it would run beside the login.
    planted=$(git diff -z --name-only --no-renames "HEAD...origin/$BRANCH" | { obeyed || true; })
    [ -z "$planted" ] || { echo "only the owner goes on from here: the branch brings $planted" >&2; exit 1; }
    git checkout -qf --detach "origin/$BRANCH"
    echo; echo "## Your pull request #$pr did not pass. Fix this"
    api "issues/$pr/comments" --paginate --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | startswith("<!-- line-report -->"))) | .body'
    api "issues/$pr/comments" --paginate --jq "$by_people"; api "pulls/$pr/reviews" --paginate --jq "$by_people"
  fi
} > .facts/task.md
echo "sha=$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"
