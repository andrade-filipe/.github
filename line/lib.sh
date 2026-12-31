# shellcheck shell=bash
# Shared by the scripts here. Needs GH_TOKEN, GH_REPO and OWNER.
case ${LINE_LANGUAGE:=en} in en | pt) ;; *) echo "language is en or pt, not $LINE_LANGUAGE" >&2; exit 1 ;; esac
TEXTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/text.tsv
api() { gh api "repos/{owner}/{repo}/$1" "${@:2}"; }

today() { date -u -d '3 hours ago' +%FT00:00:00-03:00; } # midnight in Brasília

text() { # <key> [value for each %s]: what people read, in the language of the repository
  local column=2 form; [ "$LINE_LANGUAGE" != pt ] || column=3
  form=$(awk -F'\t' -v k="$1" -v c=$column '$1 == k { print $c; found = 1 } END { exit !found }' "$TEXTS") || { echo "text.tsv has no $1" >&2; return 1; }
  # shellcheck disable=SC2059
  printf -- "$form\n" "${@:2}"
}

# A GitHub comment takes 65536 characters. What does not fit is cut, and the text says so.
clip() { # <characters> [end]: keeps the start of stdin, or its end
  local t; t=$(cat)
  if [ "${#t}" -le "$1" ]; then printf '%s\n' "$t"
  elif [ "${2:-}" = end ]; then text cut-end; printf '%s\n' "${t: -$1}"
  else printf '%s\n' "${t:0:$1}"; text cut-start; fi
}

few() { # <items on stdin, one per line>: on one line, the first 1800 characters and how many items are left
  awk -v more="$(text cut-more %s)" '{ gsub(/\r/, " ") }
    NR == 1 { out = length($0) > 1800 ? substr($0, 1, 1800) "..." : $0; next }
    left || length(out) + length($0) > 1800 { left++; next }
    { out = out ", " $0 }
    END { print out (left ? ", " sprintf(more, left) : "") }'
}

call_owner() { # <issue or pull request number>
  api "issues/$1/labels" -f 'labels[]=needs-owner' --silent
  api "issues/$1/assignees" -f "assignees[]=$OWNER" --silent
}

obeyed() { # <names on stdin, from git -z>: those that GitHub, Claude Code or this line obey just because they are in the folder
  tr '\0' '\n' | grep -iE '(^|/)(\.github|\.claude|\.husky)(/|$)|(^|/)\.mcp\.json$|^\.(claude\.json|ripgreprc|gitmodules)$|^\.(line|facts)(/|$)'
}

approved() { # the owner's last word on exactly this commit
  api "pulls/$PR/reviews" --paginate --jq ".[] | select(.user.login == \"$OWNER\" and .commit_id == \"$HEAD\" and .state != \"COMMENTED\") | .state" |
    tail -1 | grep -qx APPROVED
}
