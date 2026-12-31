#!/usr/bin/env bash
# arm.sh <branch>: its pull request enters by itself once the required checks pass.
set -euo pipefail
# Stand-in for the App: what the job's own token opens starts no check, but a push with the deploy key does. With the App, delete this line.
[ -n "$APP" ] || { git fetch -q origin "$1" && git checkout -q FETCH_HEAD && git -c user.name=line -c user.email=line@users.noreply.github.com commit -q --allow-empty -m "chore: start the checks" && git push -q origin "HEAD:refs/heads/$1"; }
gh pr merge "$1" --auto --squash
