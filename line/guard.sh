#!/usr/bin/env bash
# The rules without a model. `why` waits for the owner; `split` (size) goes back to the author. The owner's approval of this commit overrides both.
set -euo pipefail
export LC_ALL=C # bytes: a diff may bring an image or another encoding, and grep must not give up on it
. "$(dirname "$0")/lib.sh"
[ "$AGENTS_ON" = true ] || { echo "agents are switched off"; exit 1; }
# Green against another branch would stay green after a change of target, and nothing would run again.
[ "$BASE_REF" = "$DEFAULT" ] || { echo "the target is $BASE_REF, not the default branch $DEFAULT"; exit 1; }

# A round is a push to this pull request that ended red. The count comes from GitHub, not from the agent.
# What the job's own token opens leaves an empty red run, with no job in it: not a round. Nor is a draft.
# The count starts again when this pull request leaves the owner's list, by the owner or by the line itself.
since=$(api "issues/$PR/events" --paginate --jq ".[] | select(.event == \"unlabeled\" and .label.name == \"needs-owner\" and (.actor.login | IN(\"$OWNER\", \"github-actions[bot]\", \"${APP_BOT:-$OWNER}\"))) | .created_at" | tail -1)
round=$(api "actions/workflows/pr.yml/runs" -X GET -f branch="$BRANCH" -f event=pull_request -f status=failure -f created=">=${since:-$CREATED}" --jq "[.workflow_runs[] | select(.id != $GITHUB_RUN_ID and .actor.login != \"github-actions[bot]\" and (.display_title | startswith(\"draft #\") | not)) | .head_sha] | unique | length + 1")
echo "round=$round" | tee -a "$GITHUB_OUTPUT"

why=() split=
reason() { # <key> [value...]; the last value is a list, one item per line. The log gets the whole list; the comment gets its start
  echo "whole reason: $(text "$@" | tr '\r\n' '  ')"
  [ $# = 1 ] || set -- "${@:1:$#-1}" "$(few <<< "${!#}")"
  why+=("$(text "$@")")
}
# Attributes come from the base, so a pull request cannot declare its own files as generated.
locks=(Cargo.lock package-lock.json npm-shrinkwrap.json pnpm-lock.yaml yarn.lock bun.lock poetry.lock uv.lock go.sum)
diff() { git -c core.quotePath=false --attr-source="$BASE" diff --no-renames --no-ext-diff --no-color "$@" "$BASE...$HEAD" -- . ':(exclude,attr:linguist-generated)' "${locks[@]/#/:(exclude,glob)**/}"; }
lines_with() { diff --text -U0 | sed -nE "s/^\\$1[[:space:]]*//p" | { grep -aP "$2" || true; } | sort; }
reverse() { git diff "$1" "$2" | git patch-id --verbatim | cut -d' ' -f1; }

declared='^((async\s+)?def test|#\[([\w:]+::)*test|func Test|(it|test|describe)(\.\w+)*\s*\()'
silenced='\bimport\b.*\b(skip(If|Unless)?|expectedFailure|xfail)\b|@unittest\.(skip|expectedFailure)|pytest\.(mark\.)?(skip|xfail)|skipTest\(|SkipTest|#\[.*\bignore\b|\b(it|test|describe|suite)\.(skip|only|todo|fixme)\b|\b(xit|xtest|xdescribe)\(|\bt\.Skip'
mine=$(reverse "$(git merge-base "$BASE" "$HEAD")" "$HEAD")
undo=$(for c in $(git rev-list -5 --first-parent "$BASE"); do reverse "$c" "$c^" 2> /dev/null || true; done | { grep -cxF "$mine" || true; })
echo "undo=$undo" >> "$GITHUB_OUTPUT" # the reviewer hears it from here, never from a title
if [ "$undo" = 0 ]; then # an exact undo of a recent merge may be big and may take its tests with it
  # Both numbers ask the same thing, "can the reviewer read all of it with attention?", and neither is measured
  # above 459 lines. The first counts code; tests, documents and patches count only in the second.
  read -r code total < <(diff --numstat | awk -F'\t' '{ t += $1 + $2 } $3 !~ /(^|[\/_.-])(tests?|specs?)([\/_.-]|$)|\.(md|patch|diff)$/ { c += $1 + $2 } END { print c + 0, t + 0 }')
  [ "$code" -le "$MAX_LINES" ] || split=$(text guard-code "$code" "$MAX_LINES")
  [ "$total" -le "$MAX_TOTAL" ] || split="${split:+$split; }$(text guard-total "$total" "$MAX_TOTAL")"
  # A renamed test is the reviewer's business; fewer tests than before is the owner's.
  balance=$(($(lines_with + "$declared" | wc -l) - $(lines_with - "$declared" | wc -l)))
  gone=$(comm -23 <(lines_with - "$declared") <(lines_with + "$declared"))
  files=$(diff --name-status | awk -F'\t' '$2 ~ /(^|[\/_.-])(tests?|specs?)([\/_.-]|$)/ { n += ($1 == "A") - ($1 == "D") } END { print n + 0 }')
  if [ "$balance" -lt 0 ]; then reason guard-fewer $((-balance)) "$gone"
  elif [ "$files" -lt 0 ]; then reason guard-test-file
  elif [ -n "$gone" ]; then
    printf 'whole list of renamed tests: %s\n' "$(tr '\r\n' '  ' <<< "$gone")"
    echo "renamed=$(clip 8000 <<< "$gone" | tr '\r\n' '  ')" >> "$GITHUB_OUTPUT"
  fi
  # One line of a Cargo.toml leaves the tests of a whole crate out, and `check.sh` stays green.
  crate=$(git diff --text -U0 --no-renames --no-ext-diff --no-color "$BASE...$HEAD" -- '*Cargo.toml' | sed -nE 's/^\+[[:space:]]*//p' | { grep -aE '\b(test|doctest|autotests)[[:space:]]*=[[:space:]]*false' || true; })
  quiet=$(lines_with + "$silenced"; echo "$crate") && quiet=$(sed '/^$/d' <<< "$quiet")
  [ -z "$quiet" ] || reason guard-silenced "$quiet"
fi
tests=("${why[@]}") why=() # they go last: what follows is graver, and the owner reads from the top

# In CODEOWNERS, a line that starts with / is a path; any other is a file name that counts in every folder.
owned=$(git show "$BASE:.github/CODEOWNERS" | awk '/^[^#[:space:]]/ { print $1 }')
names=$(git diff -z --name-only --no-renames "$BASE...$HEAD" | tr '\0' '\n')
touched=$({ awk -v owned="$owned" 'BEGIN { n = split(owned, o, "\n") } { m = split($0, p, "/"); for (i = 1; i <= n; i++) if (index("/" $0, o[i]) == 1 || p[m] == o[i]) { print; next } }' <<< "$names"; obeyed <<< "$names" || true; } | sort -u | awk '/^\.github\/workflows\// { print; next } { rest = rest $0 "\n" } END { printf "%s", rest }') # workflows first: a long list must not hide one
[ -z "$touched" ] || reason guard-owned "$touched"
[ -z "$touched" ] || [ "$AUTHOR" != "$OWNER" ] || reason guard-own-pr

# One null byte makes git call a file binary: no lines in the count and nothing for the reviewer to read.
hidden=$(git -c core.quotePath=false --attr-source="$BASE" diff --numstat --no-renames "$BASE...$HEAD" | awk -F'\t' '$1 == "-" && $3 !~ /\.(png|jpe?g|gif|webp|avif|ico|pdf|woff2?|ttf|otf|mp[34]|zip|gz)$/ { print $3 }')
[ -z "$hidden" ] || reason guard-hidden "$hidden"

cd "$(mktemp -d)" # gitleaks reads its settings from the current folder, and those must not be the pull request's
curl -sSfL https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz -o g.tgz
echo "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb  g.tgz" | sha256sum -c --quiet && tar xzf g.tgz gitleaks
added=$(git --git-dir="$GITHUB_WORKSPACE/.git" diff --text -U0 --no-renames --no-color "$BASE...$HEAD" | { grep -a '^+' | tr -d '\0' || true; }) # no file is left out; without -a, one image in the change would hide all the rest
# gitleaks 8.30 knows sk-ant-api03-, but not the subscription login, sk-ant-oat01-
{ ./gitleaks stdin --no-banner --redact --ignore-gitleaks-allow <<< "$added" && ! grep -aq 'sk-ant-[a-z]*[0-9]' <<< "$added"; } || reason guard-secret
why+=("${tests[@]}")

# The brake (freio.sh). GitHub would take the approval of any account that can write; here only the owner's counts.
brake=$(api "rules/branches/$DEFAULT" --jq '[.[] | select(.type == "pull_request") | .parameters.required_approving_review_count] | max // 0')

[ ${#why[@]} -gt 0 ] || [ -n "$split" ] || [ "$brake" != 0 ] || { echo "guard: ok"; exit 0; }
if approved; then echo "the owner approved this commit in spite of: ${why[*]} $split brake=$brake"; exit 0; fi
printf 'split=%s\nbrake=%s\n' "$split" "${brake#0}" | tee -a "$GITHUB_OUTPUT"
# This goes on in a variable (Linux takes 128 KiB) and into the comment (GitHub takes 65536 characters): `few` cut each list on its own.
[ ${#why[@]} = 0 ] || echo "why=$(printf '%s; ' "${why[@]}" | tr '\r\n' '  ')" | tee -a "$GITHUB_OUTPUT"
exit 1
