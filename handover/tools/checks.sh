#!/bin/bash
# Every check that runs without a Mac, side by side. Usage: bash handover/tools/checks.sh [base commit]   (about a minute)
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$(git rev-parse --show-toplevel)" || exit 1
PY="${PY:-python3}"; export PY PYTHONUTF8=1 PYTHONDONTWRITEBYTECODE=1; BASE="${1:-$(git merge-base HEAD origin/ios-money-parking)}"; T="$(mktemp -d)"
( "$PY" scripts/check_project.py > "$T/project" 2>&1; echo "exit $?" >> "$T/project" ) &
( "$PY" "$HERE/swift_syntax.py" YueJi/*.swift YueJiTests/*.swift YueJiUITests/*.swift YueJiWidgets/*.swift > "$T/syntax" 2>&1 ) &
( bash "$HERE/scan.sh" "$BASE" > "$T/private" 2>&1 ) &
( mkdir -p "$T/base" && git archive "$BASE" YueJi | tar -x -C "$T/base" && "$PY" "$HERE/names.py" "$T/base" . > "$T/names" 2>&1 ) &
( cd scripts && for t in test_language_templates test_cloud_configuration test_failure_report test_simulator_runner; do "$PY" "$t.py" 2>&1 | tail -3; done > "$T/scripts" 2>&1 ) &
( node --test backend/tests/*.test.mjs 2>&1 | grep -E '^[^ ]+ (tests|pass|fail) |^not ok|failing' > "$T/backend" ) &
wait
for f in project syntax private names scripts backend; do echo "== $f"; tail -25 "$T/$f"; done; rm -rf "$T"
