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

if exists "Week"; then echo "keep    Week"; else
  start=$(date -d 'next monday' +%F)
  gh api graphql -f query='
    mutation($pid: ID!, $start: Date!) {
      createProjectV2Field(input: {projectId: $pid, dataType: ITERATION, name: "Week",
        iterationConfiguration: {startDate: $start, duration: 7, iterations: []}}) {
        projectV2Field { ... on ProjectV2IterationField { name } }
      }
    }' -f pid="$pid" -f start="$start" >/dev/null && echo "created Week (iteration, 7 days from $start)"
fi

gh project field-list "$num" --owner "$owner" --limit 100 --format json \
  --jq '.fields[] | select(.name | IN("Status","Horizon","Area","Week","AI cost")) | "\(.name)\t\(.type)"'
