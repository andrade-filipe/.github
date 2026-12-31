#!/usr/bin/env bash
# Puts the tree that the model left over a clean checkout and writes the patch. Nothing in the tree runs here.
set -euo pipefail
# The same names that `write` leaves out of the tar stay as they were.
find . -mindepth 1 \( -path ./.line -o -name .git -o -name node_modules -o -name target \) -prune -o ! -type d -exec rm -f {} +
find . -mindepth 1 -type d ! -path './.git*' ! -path './.line*' -empty -delete
# "data" refuses a path or a link that leaves this folder, and devices.
python3 -I -c 'import sys, tarfile; tarfile.open(sys.argv[1]).extractall(".", filter="data")' "$RUNNER_TEMP/in/tree.tar"
git add -A -- . ':(exclude).line'
# The isolation leaves an empty file wherever it guards a name that does not exist (.npmrc, package.json...). They are not the model's work.
git diff --cached --raw --diff-filter=A HEAD | awk -F'\t' '$1 ~ / e69de29/ && $2 !~ /\/|^(\.nojekyll|\.gitkeep|__init__\.py)$/ { print $2 }' | xargs -rd '\n' git rm -q --cached --
mkdir -p "$RUNNER_TEMP/out" && git diff --cached --binary --no-renames HEAD > "$RUNNER_TEMP/out/change.patch"
if grep -q 'sk-ant-[a-z]*[0-9]' "$RUNNER_TEMP/out/change.patch"; then echo "a login is in the patch: nothing is published"; exit 1; fi
