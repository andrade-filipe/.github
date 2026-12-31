#!/usr/bin/env bash
# Turns the author's patch into a pull request. The patch is data: nothing in it runs here.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
out=$RUNNER_TEMP/out && mkdir -p "$out"
say() { jq -r ".$1 // empty" "$out/answer.json"; }
own() { # <title or body>: GitHub closes what "fixes #3" names, in a body or in a commit. Only the line says what this work closes, so there it becomes "fixes issue #3"
  jq -r ".$1 // empty | gsub(\"(?<k>\\\\b(close[sd]?|fix(es|ed)?|resolve[sd]?):?\\\\s*)(?<n>([\\\\w.-]+/[\\\\w.-]+)?#[0-9]|GH-[0-9]|https?://[^ ]+/(issues|pull)/[0-9])\"; \"\\(.k)issue \\(.n)\"; \"gi\")" "$out/answer.json"
}
case $WAIT in
  tomorrow) api "issues/$ISSUE/comments" -f body="$(text deliver-tomorrow)" --silent
    api "issues/$ISSUE/labels" -f 'labels[]=tomorrow' --silent; exit 0 ;;
esac
jq -e . <<< "$ANSWER" > "$out/answer.json"
if grep -q 'sk-ant' "$out/answer.json"; then echo "a login is in the answer: nothing is published"; exit 1; fi
ask=$(say question)
if [ -z "$ask" ] && [ ! -s "$out/change.patch" ]; then ask=$(text deliver-nothing); fi
if [ -z "$ask" ]; then
  git apply --index "$out/change.patch"
  # -z: git puts quotes around a name with an accent, and the line would not start with .github
  if git diff --cached -z --name-only --no-renames | obeyed > "$out/owned"; then ask=$(text deliver-owned "$(tr '\n' ' ' < "$out/owned")"); fi
fi
if [ -n "$ask" ]; then
  # task.sh finds this comment by its first line, whatever the language.
  printf '<!-- line-question -->\n**%s:** %s\n\n**%s:** %s\n\n%s\n' "$(text question)" "$ask" "$(text recommendation)" "$(say recommendation)" "$(text deliver-ask "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID")" > "$out/ask.md"
  api "issues/$ISSUE/comments" -F body=@"$out/ask.md" --silent
  call_owner "$ISSUE"
  exit 0
fi
export GIT_AUTHOR_NAME=line-author GIT_AUTHOR_EMAIL=line-author@users.noreply.github.com GIT_COMMITTER_NAME=line-author GIT_COMMITTER_EMAIL=line-author@users.noreply.github.com
git commit -qm "$(own title)"
pr=$(gh pr list --head "$BRANCH" --state open --json number,isCrossRepository --jq 'first(.[] | select(.isCrossRepository | not) | .number) // empty')
[ -z "$pr" ] || api "issues/$pr/labels/needs-owner" -X DELETE --silent 2> /dev/null || true # before the push: guard.sh counts the rounds from here
again=(); [ -n "$pr" ] || again=(--force) # without an open pull request, what is in this branch is from an attempt that ended
git push -q "${again[@]}" origin "HEAD:refs/heads/$BRANCH"
printf '%s\n\nCloses #%s\n' "$(own body)" "$ISSUE" > "$out/body.md"
if [ -z "$pr" ]; then
  gh pr create --head "$BRANCH" --title "$(own title)" --body-file "$out/body.md"
  gh pr merge "$BRANCH" --auto --squash # it enters by itself once the required checks pass
fi
