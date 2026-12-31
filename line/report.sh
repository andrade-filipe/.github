#!/usr/bin/env bash
# One comment, always the same one: why this commit did not pass and who moves next.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
late=; [ "$CHECK" != cancelled ] || { CHECK=failure late=" $(text report-late)"; }
decision=$(jq -r '.decision // empty' <<< "${ANSWER:-null}")
next=$(text report-undecided)
[ "$BASE_REF" = "$DEFAULT" ] || next=$(text report-target)
issue=$(sed -nE 's|^agent/issue-([0-9]+)$|\1|p' <<< "$BRANCH")
judged=
if [ -n "$WHY" ] || [ "$decision" = ask ]; then next=owner
elif [ "$CHECK" = failure ] || [ "$decision" = reject ] || [ -n "$SPLIT" ]; then
  judged="<!-- judged:$HEAD -->"
  if [ "$ROUND" -ge 3 ]; then next=owner
  elif [ -n "$issue" ]; then next=$(text report-author)
  else next=$(text report-opener); fi
elif [ "$ROUND" -gt 3 ] || { [ -n "$BRAKE" ] && [ "$decision" = approve ]; }; then next=owner; fi # green in everything else: only now it is the owner's turn
{
  echo "<!-- line-report -->$judged"
  text report-head "${HEAD:0:7}" "$ROUND" "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
  [ -z "$BRAKE" ] || { echo; text report-brake; }
  [ -z "$WHY" ] || printf '\n**guard:** %s\n' "$WHY"
  [ -z "$SPLIT" ] || { echo; text report-split "$SPLIT"; }
  if [ "$CHECK" = failure ]; then
    echo; text report-check "$late"; echo '~~~~text'
    job=$(api "actions/runs/$GITHUB_RUN_ID/jobs" --jq 'first(.jobs[] | select(.name | endswith("/ check")) | .id)')
    api "actions/jobs/$job/logs" --allow-escape-sequences | cut -c30- | sed '/^Post job cleanup/,$d; s/~~~~//g; s/\x1b\[[0-9;]*[A-Za-z]//g' | clip 28000 end || text report-no-log
    printf '\n~~~~\n'
  fi
  jq -r --arg q "$(text question)" --arg r "$(text recommendation)" 'select(.decision and .decision != "approve") | "\n**review:** \(.summary)", (.findings[]? | "- \(.)"), (select(.decision == "ask") | "\n**\($q):** \(.question)\n\n**\($r):** \(.recommendation)")' <<< "${ANSWER:-null}" | clip 26000 # with the guard's 8000, under the 65536 of a comment
  if [ "$next" = owner ]; then echo; text report-owner "$OWNER" "${issue:+$(text report-retry "$issue")}"
  else printf '\n%s\n' "$next"; fi
} > body.md
if grep -q 'sk-ant' body.md; then echo "<!-- line-report -->$judged $(text report-login "$OWNER" "$GITHUB_RUN_ID")" > body.md; next=owner; fi

old=$(api "issues/$PR/comments" --paginate --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | startswith("<!-- line-report -->"))) | .id' | tail -1)
if [ -n "$old" ]; then api "issues/comments/$old" -X PATCH -F body=@body.md --silent; else api "issues/$PR/comments" -F body=@body.md --silent; fi
if [ "$next" = owner ]; then call_owner "$PR"
elif [ -n "$issue" ] && [ -n "$judged" ]; then gh workflow run author.yml -f issue="$issue"; fi
