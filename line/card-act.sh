#!/usr/bin/env bash
# The only step of a card that writes, and it has no model. One card, one thing: a comment, an issue or nothing.
# Needs CARD, ERROR, DOES, ASKS, WRITES, LABEL, PROMPT, NUMBER, PR, REHEARSAL, OWNER, GH_TOKEN, GH_REPO.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
f=$RUNNER_TEMP/in/facts.txt a=$RUNNER_TEMP/in/answer.json
say() { echo "$CARD: $*" | tee -a "$GITHUB_STEP_SUMMARY"; }
comment() { gh api "repos/$GH_REPO/issues/$1/comments" -F "body=@$2" --silent; }
rehearse() { # <what happened> [body]: every rehearsal shows on the pull request, the silent ones too
  [ -n "$PR" ] || return 0
  { text card-rehearsal "$CARD" "${NUMBER:+$(text card-about "$NUMBER")}" "$1"; echo; cat "${2:-/dev/null}"; } > rehearsal.md
  comment "$PR" rehearsal.md
}
stop() { say "$1"; rehearse "$1"; exit "${2:-0}"; }

[ -f "$f" ] || stop "$(text card-not-run "${ERROR:-$(text card-script)}")"
[ -s "$f" ] || stop "$(text card-empty)"
if [ -z "$PROMPT" ]; then jq -n --arg t "$DOES" --rawfile b "$f" '{silent: false, title: $t, body: $b, owner: false}' > "$a"; fi
jq -e .title "$a" > /dev/null 2>&1 || stop "$(text card-no-answer)" 1
[ "$(jq -r .silent "$a")" != true ] || stop "$(text card-silent)"

safe='gsub("&(?=#|commat)"; "&amp;") | gsub("@"; "@\u200b")' # no text of a model or of a stranger notifies anybody
title=$(jq -r ".title | $safe | gsub(\"\\\\s+\"; \" \") | .[:200]" "$a")
{ echo "<!-- auto:$CARD -->"
  jq -r --arg cut "$(text cut-body)" ".body | $safe | if length > 60000 then .[:60000] + \"\\n\\n\" + \$cut else . end" "$a"
  printf '\n<sub>%s</sub>\n' "$(text card-foot "$CARD" "$GITHUB_SERVER_URL/$GH_REPO/actions/runs/$GITHUB_RUN_ID")"; } > body.md
! grep -q 'sk-ant' body.md || stop "$(text card-login)" 1
{ echo "## $title"; cat body.md; } | tee -a "$GITHUB_STEP_SUMMARY"
owner=false
[ "$ASKS" = never ] || owner=$(jq -r .owner "$a")
if [ "$REHEARSAL" != false ]; then
  { echo "## $title"; cat body.md; } > shown.md
  rehearse "$(text card-would "$WRITES" "$([ "$owner" != true ] || text card-calls)")" shown.md
  exit 0
fi

case $WRITES in
  summary) exit 0 ;;
  comment) [ -n "$NUMBER" ] || stop "$(text card-no-number)"; to=$NUMBER; comment "$to" body.md ;;
  issue) # one open issue per card, rewritten in place; never one that a person opened
    gh label create "auto:$CARD" --color C5DEF5 2> /dev/null || true
    to=$(gh api "repos/$GH_REPO/issues?state=open&labels=auto:$CARD" --jq 'first(.[] | select((.pull_request | not) and .user.login == "github-actions[bot]") | .number)')
    if [ -n "$to" ]; then
      ! gh api "repos/$GH_REPO/issues/$to" --jq '.labels[].name' | grep -x agent-ready > /dev/null || stop "$(text card-busy "$to")"
      gh api "repos/$GH_REPO/issues/$to" -X PATCH -f "title=$title" -F body=@body.md --silent
      LABEL= # the label that chains goes on once: a rewrite does not wake anybody
    else to=$(gh issue create --title "$title" --body-file body.md --label "auto:$CARD"); to=${to##*/}; fi
    say "$(text card-wrote "$to")" ;;
esac
if [ "$owner" = true ]; then # waiting for a decision: nothing chains
  gh api "repos/$GH_REPO/issues/$to/labels" -f 'labels[]=needs-owner' --silent
  gh api "repos/$GH_REPO/issues/$to/assignees" -f "assignees[]=$OWNER" --silent
elif [ -n "$LABEL" ]; then
  gh label create "$LABEL" 2> /dev/null || true
  gh api "repos/$GH_REPO/issues/$to/labels" -f "labels[]=$LABEL" --silent
  # What the token of the job does starts no workflow: the author has to be called.
  [ "$LABEL" != agent-ready ] || gh workflow run author.yml -f "issue=$to"
fi
