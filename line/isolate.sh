#!/usr/bin/env bash
# Before the model: what isolates its commands is installed and really isolates, or the job stops here.
set -euo pipefail
sudo apt-get update -qq && sudo apt-get install -y -qq --no-install-recommends bubblewrap socat > /dev/null
if [ -f /proc/sys/kernel/apparmor_restrict_unprivileged_userns ]; then sudo sysctl -qw kernel.apparmor_restrict_unprivileged_userns=0; fi
# Ubuntu 26.04 lets bwrap start, but its profile forbids the second isolation that Claude Code makes inside, and every command would fail.
for profile in /etc/apparmor.d/bwrap*; do if [ -f "$profile" ]; then sudo apparmor_parser -R "$profile"; fi; done
seen=$(bwrap --ro-bind / / --unshare-user --unshare-pid --proc /proc unshare --user --map-root-user bash -c 'touch "$HOME/.isolate" 2> /dev/null && echo open; ls /proc | grep -c "^[0-9]"')
[[ $seen =~ ^[1-9]$ ]] || { echo "the isolation does not isolate: $seen"; exit 1; }
echo "isolation works: a command inside sees $seen processes"
