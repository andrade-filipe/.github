#!/usr/bin/env bash
# The one judge. Same command here and in CI. Exit 0 = passed, anything else = failed.
set -euo pipefail
cd "$(dirname "$0")"
# In CI, .github/actions/setup must have run; it brings the three programs, each at one version.
[ -z "${CI:-}" ] || [ -f "$HOME/.line-setup" ] || { echo "the setup action did not run"; exit 2; }
actionlint
shellcheck -S warning line/*.sh test/*.sh check.sh
zizmor -q --offline .github
test/task_test.sh
test/rules_test.sh
python3 -B -m unittest discover -s test -p '*_test.py'
# The project itself, only in the sandbox. -P: a unittest.py planted at the root must not replace the real one.
if compgen -G 'tests/*.py' > /dev/null; then python3 -P -m unittest discover -s tests; fi
