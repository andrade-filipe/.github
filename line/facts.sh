#!/usr/bin/env bash
# What the reviewer reads, taken from the exact commit under judgement. Fails when there is nothing to judge.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
[ "$AGENTS_ON" = true ] || { echo "agents are switched off"; exit 1; }
[ "$CHECK" = success ] || { echo "check is red: no model is called"; exit 1; }
[ "$DRAFT" != true ] || { echo "draft: the reviewer waits until it is ready"; exit 1; }
if approved; then printf 'approved=true\nsettled=true\n' >> "$GITHUB_OUTPUT"; exit 0; fi
[ -n "$ROUND" ] || { echo "guard did not finish: its own log says why"; exit 1; }
[ "$ROUND" -le 3 ] || { echo "three rounds are over: only the owner's approval counts now"; exit 1; }
if [ -n "$UPDATE" ]; then # Dependabot: its runs have no login for the model, so a rule answers
  [ "$GUARD" = success ] || { [ -n "$BRAKE" ] && [ -z "$OTHER" ]; } || { echo "guard is red"; exit 1; }
  others=$(api "pulls/$PR/commits" --paginate --jq '.[] | select(.author.login != "dependabot[bot]" or (.commit.verification.verified | not)) | .sha')
  files=$(git diff --name-only --no-renames "$BASE...$HEAD" | grep -vE '(^|/)(Cargo\.(toml|lock)|package(-lock)?\.json|pnpm-lock\.yaml|yarn\.lock|pyproject\.toml|uv\.lock|requirements[^/]*\.txt|go\.(mod|sum))$' || true)
  d=ask; if [[ -z $others$files && $UPDATE =~ semver-(patch|minor)$ ]]; then d=approve; fi
  jq -nr --arg d $d --arg s "$(text rule-summary "$UPDATE")" --arg q "$(text rule-question)" --arg r "$(text rule-recommendation)" '"settled=true\nrule=" + ({decision: $d, summary: $s, findings: [], question: $q, recommendation: $r} | tojson)' >> "$GITHUB_OUTPUT"
  exit 0
fi
rm -rf .facts && mkdir .facts
api "pulls/$PR" --jq '"# " + .title + "\n\n" + (.body // "")' > .facts/pull-request.md
[ -z "$RENAMED" ] || printf '\n\nTests that disappeared or changed name (check that each one still exists): %s\n' "$RENAMED" >> .facts/pull-request.md
mutants=$(api "issues/$PR/comments" --paginate --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | startswith("<!-- mutants-in-diff -->"))) | .body') # when it has already arrived
[ -z "$mutants" ] || printf '\n\nMutation test of the changed lines. A mutant that survived is behaviour that no test checks:\n%s\n' "$mutants" >> .facts/pull-request.md
[ "${UNDO:-0}" = 0 ] || echo "The line compared the two changes: this pull request is the exact undo of a recent merge." > .facts/exact-undo.md
git diff --no-renames "$BASE...$HEAD" > .facts/change.diff
