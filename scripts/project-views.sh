#!/usr/bin/env bash
# Creates the standard views (with their filters) on a user-level GitHub Project. Idempotent: a view
# that already exists (same name) is left as it is. Grouping and sorting are not settable through the
# API; set them in the UI once (noted per view below).
#
# Usage: scripts/project-views.sh <project-number> [owner] [set]
#   set = all (default: the 7 views of the "All" project) | roadmap (Roadmap + Now, for a public roadmap)
# Needs: gh >= 2.108 with the `project` scope, and the fields from project-schema.sh.
set -u
num="${1:?project number}"
owner="${2:-andrade-filipe}"
set_name="${3:-all}"

pid=$(gh project view "$num" --owner "$owner" --format json --jq .id) || exit 1
have=$(gh api graphql -f query='query($id: ID!) { node(id: $id) { ... on ProjectV2 { views(first: 50) { nodes { name } } } } }' \
  -f id="$pid" --jq '.data.node.views.nodes[].name')

view() { # name, layout, filter, note
  if printf '%s\n' "$have" | grep -Fxq "$1"; then echo "keep    $1"; return; fi
  vid=$(gh api graphql -f query='mutation($p: ID!, $n: String!, $l: ProjectV2ViewLayout!) {
      createProjectV2View(input: {projectId: $p, name: $n, layout: $l}) { projectV2View { id } } }' \
    -f p="$pid" -f n="$1" -f l="$2" --jq '.data.createProjectV2View.projectV2View.id') || return 1
  gh api graphql -f query='mutation($v: ID!, $f: String!) {
      updateProjectV2View(input: {viewId: $v, filter: $f}) { projectV2View { name } } }' \
    -f v="$vid" -f f="$3" >/dev/null && echo "created $1 [$2] filter: $3${4:+  (UI: $4)}"
}

if [ "$set_name" = "roadmap" ]; then
  view "Roadmap" ROADMAP_LAYOUT "is:open -horizon:Someday" "date fields: Week"
  view "Now"     BOARD_LAYOUT   "horizon:Now is:open"
else
  view "Now"          BOARD_LAYOUT   "horizon:Now is:open"                          "columns by Status"
  view "Agent queue"  TABLE_LAYOUT   "label:agent-ready -label:agent-wip is:open"
  view "Needs me"     TABLE_LAYOUT   "label:needs-clarification,agent-blocked is:open"
  view "Triage"       TABLE_LAYOUT   "label:needs-triage is:open"
  view "By project"   TABLE_LAYOUT   "is:open"                                      "group by Repository"
  view "Stalled"      TABLE_LAYOUT   "is:open updated:<@today-14d"                  "sort by Updated"
  view "Roadmap"      ROADMAP_LAYOUT "is:open -horizon:Someday"                     "date fields: Week"
fi
