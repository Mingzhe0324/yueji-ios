#!/bin/bash
# Every check that runs without a Mac, side by side, each with its time. Usage: bash handover/tools/checks.sh [base commit] [quick]   (about 5 seconds)
# A line for each check; what it said in full is in the folder named at the end. `quick` leaves out the second half.
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$(git rev-parse --show-toplevel)" || exit 1
export PY="${PY:-python3}" PYTHONUTF8=1 PYTHONDONTWRITEBYTECODE=1 PYTHONIOENCODING=utf-8
BASE="${1:-$(git merge-base HEAD origin/ios-money-parking)}"; T="$(mktemp -d)"
one() { # name, command...
  local name="$1"; shift; local t0=$(date +%s)
  "$@" > "$T/$name.txt" 2>&1; local code=$?
  echo "$name exit $code $(( $(date +%s) - t0 ))s | $(tail -1 "$T/$name.txt" | cut -c1-150)"
}
names() { mkdir -p "$T/base" && git archive "$BASE" YueJi | tar -x -C "$T/base" && "$PY" "$HERE/names.py" "$T/base" . | grep 'never seen before' || echo "no new names"; }
# The app's files in four parts of equal size, so that no part waits for another.
ls -S YueJi/*.swift YueJiTests/*.swift YueJiUITests/*.swift YueJiWidgets/*.swift > "$T/files.txt"
for part in 0 1 2 3; do
  awk -v p=$part '{ r = (NR-1) % 8; q = r < 4 ? r : 7 - r; if (q == p) print }' "$T/files.txt" > "$T/part$part.txt"
  one "syntax$part" "$PY" "$HERE/swift_syntax.py" $(cat "$T/part$part.txt") &
done
one project "$PY" scripts/check_project.py &
one parity node scripts/audit_android_parity.mjs &
one nested "$PY" "$HERE/nested.py" . &
one leftovers "$PY" "$HERE/leftovers.py" . "$BASE" &
wait
if [ "$2" != quick ]; then
  one backend node --test backend/tests/*.test.mjs &
  one private bash "$HERE/scan.sh" "$BASE" &
  one names names &
  for t in test_language_templates test_cloud_configuration test_failure_report; do one $t "$PY" scripts/$t.py & done
  wait
  echo "Now alone, because it measures time: $PY scripts/test_simulator_runner.py"
fi
echo "in full: $T"
