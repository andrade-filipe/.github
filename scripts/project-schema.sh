#!/usr/bin/env bash
# Creates the shared Project field schema on a user-level GitHub Project. Idempotent: a field that
# already exists (same name) is left as it is; nothing is ever deleted or renamed.
#
# Usage: scripts/project-schema.sh <project-number> [owner]     (owner defaults to andrade-filipe)
# Needs: gh >= 2.108 authenticated with the `project` scope.
#
# Fields (design §7.1): view metadata lives in the Project; type, priority and effort live in issue
# types / issue fields. `Status` is GitHub's built-in field and is kept as created.
#   Horizon  single select  Now, Next, Later, Someday
#   Area     single select  core, protocol, cli, ci, docs, harness
#   Week     iteration      1-week iterations starting on a Monday
#   AI cost  number         USD spent by agent runs on the item
set -u
num="${1:?project number}"
owner="${2:-andrade-filipe}"

pid=$(gh project view "$num" --owner "$owner" --format json --jq .id) || exit 1
have=$(gh project field-list "$num" --owner "$owner" --limit 100 --format json --jq '.fields[].name')

exists() { printf '%s\n' "$have" | grep -Fxq "$1"; }

select_field() { # name, comma-separated options
  if exists "$1"; then echo "keep    $1"; return; fi
  gh project field-create "$num" --owner "$owner" --name "$1" --data-type SINGLE_SELECT \
    --single-select-options "$2" >/dev/null && echo "created $1 (single select: $2)"
}

if exists "AI cost"; then echo "keep    AI cost"; else
  gh project field-create "$num" --owner "$owner" --name "AI cost" --data-type NUMBER >/dev/null \
    && echo "created AI cost (number)"
fi
select_field "Horizon" "Now,Next,Later,Someday"
select_field "Area" "core,protocol,cli,ci,docs,harness"

# Week: 1-week iterations from the next Monday. An empty `iterations` list creates the field
# with NO iterations (nothing to pick), so WEEKS iterations are listed explicitly.
WEEKS=${WEEKS:-8}
week_config() { # $1 = start date -> iteration config JSON
  local s=$1 i its=()
  for ((i = 0; i < WEEKS; i++)); do
    its+=("{\"title\":\"Week $((i + 1))\",\"startDate\":\"$(date -d "$s + $((7 * i)) days" +%F)\",\"duration\":7}")
  done
  local IFS=,
  printf '{"startDate":"%s","duration":7,"iterations":[%s]}' "$s" "${its[*]}"
}
week_count() {
  gh api graphql -f query='query($pid: ID!) { node(id: $pid) { ... on ProjectV2 {
      field(name: "Week") { ... on ProjectV2IterationField { configuration { iterations { id } } } } } } }' \
    -f pid="$pid" --jq '.data.node.field.configuration.iterations | length'
}
start=$(date -d 'next monday' +%F)
if exists "Week"; then
  count=$(week_count) || { echo "error: could not read Week iterations; nothing changed" >&2; exit 1; }
  case "$count" in ''|*[!0-9]*) echo "error: unexpected Week iteration count '$count'; nothing changed" >&2; exit 1 ;; esac
  if [ "$count" -gt 0 ]; then echo "keep    Week"; else
    fid=$(gh project field-list "$num" --owner "$owner" --format json --jq '.fields[] | select(.name=="Week") | .id')
    printf '{"query":"mutation($f: ID!, $c: ProjectV2IterationFieldConfigurationInput!) { updateProjectV2Field(input: {fieldId: $f, iterationConfiguration: $c}) { projectV2Field { ... on ProjectV2IterationField { name } } } }","variables":{"f":"%s","c":%s}}' \
      "$fid" "$(week_config "$start")" | gh api graphql --input - >/dev/null \
      && echo "updated Week ($WEEKS iterations from $start)"
  fi
else
  printf '{"query":"mutation($p: ID!, $c: ProjectV2IterationFieldConfigurationInput!) { createProjectV2Field(input: {projectId: $p, dataType: ITERATION, name: \\"Week\\", iterationConfiguration: $c}) { projectV2Field { ... on ProjectV2IterationField { name } } } }","variables":{"p":"%s","c":%s}}' \
    "$pid" "$(week_config "$start")" | gh api graphql --input - >/dev/null \
    && echo "created Week ($WEEKS iterations from $start)"
fi

gh project field-list "$num" --owner "$owner" --limit 100 --format json \
  --jq '.fields[] | select(.name | IN("Status","Horizon","Area","Week","AI cost")) | "\(.name)\t\(.type)"'
