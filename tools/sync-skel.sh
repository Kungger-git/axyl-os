#!/usr/bin/env bash
# Copy the shared desktop configuration from master into this branch.
#
# skel/ is owned by master: it is the same desktop on every platform, and the
# Pi branch must not carry local edits or they will be lost on the next sync.
#
#   ./tools/sync-skel.sh          # sync, refuse if skel/ has local changes
#   ./tools/sync-skel.sh --force  # discard local changes and sync
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

FORCE=0
[[ ${1:-} == --force ]] && FORCE=1

if [[ -n "$(git status --porcelain -- skel)" ]]; then
    if (( ! FORCE )); then
        echo "skel/ has uncommitted changes:" >&2
        git status --short -- skel >&2
        echo "" >&2
        echo "Move them to master, or re-run with --force to discard them." >&2
        exit 1
    fi
    echo "Discarding local changes under skel/" >&2
fi

git fetch --quiet origin master
rm -rf skel
git checkout --quiet origin/master -- skel/

echo "skel/ synced from origin/master ($(git rev-parse --short origin/master))"
git status --short -- skel || true
