#!/bin/bash
# Uses of private types from another file, with new files counted in (on a copy of the index).
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$(git rev-parse --show-toplevel)" || exit 1
T="$(mktemp)"; cp "$(git rev-parse --absolute-git-dir)/index" "$T"; export GIT_INDEX_FILE="$T"
git ls-files --others --exclude-standard | grep 'swift$' | xargs -r git add -N 2>/dev/null
"${PY:-python3}" "$HERE/private_scan.py" "${1:-HEAD}" 2>/dev/null | tail -15
rm -f "$T"
