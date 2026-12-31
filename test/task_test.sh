#!/usr/bin/env bash
# task_test.sh: who may wake the author, with GitHub replaced by files. No network, no secret.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd) dir=$(mktemp -d) bad=0
mkdir "$dir/bin" "$dir/repo"
cat > "$dir/bin/gh" <<'E'
#!/usr/bin/env bash
# Answers `gh api <path>` from $FAKE/<path, / as _>.json, with the real jq. What it does not know is empty.
filter=. path= page=
while [ $# -gt 0 ]; do case $1 in --jq) filter=$2; shift ;; -f) [[ $2 != query=* ]] || page=$(grep -oE '(first|last):[0-9]+' <<< "$2"); shift ;; -H | -F | -X) shift ;; api | --paginate | --silent) ;; *) [ -n "$path" ] || path=$1 ;; esac; shift; done
path=${path#repos/\{owner\}/\{repo\}/} file=$FAKE/$(tr '/' '_' <<< "${path%%\?*}")
if [ -n "$page" ] && [ -f "$file.json" ]; then # one page of the edits, newest first, as GitHub gives them
  jq --arg end "${page%:*}" --argjson n "${page#*:}" '.data.repository.issue.userContentEdits |= {pageInfo: {hasNextPage: (length > $n)}, nodes: (if $end == "first" then .[:$n] else .[-$n:] end)}' "$file.json" | jq -r "$filter"; [ ! -f "$FAKE/late.json" ] || cp "$FAKE/late.json" "$FAKE/issues_7.json"; exit
fi
if [ -f "$file.raw" ]; then cat "$file.raw"; elif [ -f "$file.json" ]; then jq -r "$filter" "$file.json"; elif [[ $path == contents/* ]]; then echo "HTTP 404" >&2; exit 1; fi
E
chmod +x "$dir/bin/gh"

try() { # <name> <0 accepted, 1 refused> <who opened> <who labelled> <first line of the body> <label in the card>
  local fake=$dir/$1; mkdir "$fake"; [ -z "${edits:-}" ] || echo "$edits" > "$fake/graphql.json"
  jq -n --arg u "$3" --arg b "$5"$'\n'"Do it." '{state: "open", title: "t", body: $b, user: {login: $u}, labels: [{name: "agent-ready"}]}' > "$fake/issues_7.json"
  jq -n --arg w "$4" '[{event: "labeled", label: {name: "agent-ready"}, actor: {login: $w}, created_at: "2026-12-30T10:00:00Z"}]' > "$fake/issues_7_events.json"
  echo '[{"user":{"login":"github-actions[bot]"},"body":"ORDER FROM THE ROBOT"}]' > "$fake/issues_7_comments.json"
  echo '{"workflow_runs":[]}' > "$fake/actions_workflows_author.yml_runs.json"; echo '[]' > "$fake/issues.json"
  printf -- '---\ndoes: x\n%s\n---\n```sh\necho "label: agent-ready"\n```\nlabel: agent-ready\n' "$6" > "$fake/contents_automations_chain.md.raw"
  [ -z "${late:-}" ] || jq --arg b "$late" '.body = $b' "$fake/issues_7.json" > "$fake/late.json"
  (cd "$dir/repo" && { [ -d .git ] || { git init -q . && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m t; }; } &&
    FAKE=$fake PATH=$dir/bin:$PATH OWNER=owner STARTERS='["robot"]' ISSUE=7 BRANCH=agent/issue-7 GH_REPO=owner/repo MAX_PER_DAY=6 GITHUB_OUTPUT=$fake/out bash "$here/line/task.sh" > "$fake/log" 2>&1)
  local got=$? word=refused; [ "$got" != 0 ] || word=accepted
  if { [ "$got" = 0 ] && [ "$2" = 0 ] && ! grep -q 'ORDER FROM' "$dir/repo/.facts/task.md" && grep -q 'Do it' "$dir/repo/.facts/task.md"; } || { [ "$got" != 0 ] && [ "$2" = 1 ] && grep -q "${why:-nobody allowed}" "$fake/log"; }; then echo "people: $1: $word, as it should"
  else echo "people: $1: $word, WRONG: $(tail -2 "$fake/log" | tr '\n' ' ')"; bad=1; fi
}
bot='github-actions[bot]' mark='<!-- auto:chain -->'
try owner-asks 0 stranger owner "Hello" ""
try stranger-asks 1 stranger stranger "Hello" ""
try card-asks 0 "$bot" "$bot" "$mark" "label: agent-ready"
try person-copies-the-mark 1 stranger "$bot" "$mark" "label: agent-ready"
try card-without-label 1 "$bot" "$bot" "$mark" "writes: issue"
try card-that-does-not-exist 1 "$bot" "$bot" "<!-- auto:ghost -->" "label: agent-ready"
try mark-not-first 1 "$bot" "$bot" "text $mark" "label: agent-ready"

# Who wrote the text the author will obey. The label came at 10:00; the edits are listed from the newest.
edits() { jq -n --argjson before "$1" --argjson after "$2" --arg who "$3" 'def e($n; $at; $w): [range($n) | {editedAt: "2026-12-30T\($at):00:00Z", editor: {login: $w}}]; {data: {repository: {issue: {userContentEdits: (e($after; "11"; $who) + e($before; "09"; "stranger"))}}}}'; }
why='label it again'
edits=$(edits 51 0 "")      try stranger-edited-51-times-before-the-label 0 stranger owner "Hello" ""
edits=$(edits 51 1 stranger) try stranger-edited-51-times-and-once-after-it 1 stranger owner "Hello" ""
edits=$(edits 1 100 owner)  try more-edits-after-the-label-than-one-page-shows 1 stranger owner "Hello" ""
edits=$(edits 0 0 "") late="ORDER FROM A STRANGER" try edited-right-after-the-edits-were-checked 0 stranger owner "Hello" ""
unset edits why late

# Whose approval frees a commit. With the brake on, GitHub itself would take the robot's.
frees() { # <name> <0 frees, 1 does not> <reviews>
  local fake=$dir/$1; mkdir "$fake"; echo "$3" > "$fake/pulls_7_reviews.json"
  (. "$here/line/lib.sh"; FAKE=$fake PATH=$dir/bin:$PATH OWNER=owner PR=7 HEAD=abc approved) && got=0 || got=1
  if [ "$got" = "$2" ]; then echo "people: $1: as it should"; else echo "people: $1: WRONG"; bad=1; fi
}
review() { echo "{\"user\":{\"login\":\"$1\"},\"commit_id\":\"$2\",\"state\":\"$3\"}"; }
frees owner-approves 0 "[$(review owner abc APPROVED)]"
frees robot-approves 1 "[$(review robot abc APPROVED)]"
frees owner-approved-another-commit 1 "[$(review owner old APPROVED)]"
frees owner-took-it-back 1 "[$(review owner abc APPROVED),$(review owner abc CHANGES_REQUESTED)]"
exit $bad
