#!/usr/bin/env bash
# Which cards run now, and whether this is a rehearsal. Needs EVENT_NAME, EVENT, MERGED, PR, REF, AGENTS_ON, GH_TOKEN, GH_REPO.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
[ "$AGENTS_ON" = true ] || { echo "agents are switched off"; exit 1; }
if [ -n "$PR" ]; then
  [[ $PR =~ ^[0-9]+$ ]] && gh api "repos/$GH_REPO/pulls/$PR" --silent || { echo "pr is not a pull request: $PR"; exit 1; }
fi
NUMBER=
[ -z "$MERGED" ] || NUMBER=$(gh api "repos/$GH_REPO/commits/$MERGED/pulls" --jq 'first(.[] | select(.merged_at) | .number)')
export NUMBER
python3 -B "$(dirname "$0")/cards.py" 2> notes >> "$GITHUB_OUTPUT" || { cat notes; exit 1; }
tee -a "$GITHUB_STEP_SUMMARY" < notes
# The branch decides what is a rehearsal, never the card.
rehearsal=true
[ -n "$PR" ] || [ "$REF" != "refs/heads/$(gh api "repos/$GH_REPO" --jq .default_branch)" ] || rehearsal=false
printf 'pr=%s\nrehearsal=%s\ncut=%s\n' "$PR" "$rehearsal" "$(text cut-facts)" >> "$GITHUB_OUTPUT"
