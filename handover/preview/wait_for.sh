#!/bin/bash
# Waits until a lane has published a line from ITS OWN build, so a cancelled run's last publish is not mistaken for it.
# Usage: wait_for.sh SOURCE_SHA(7) "words in status.txt" OUTDIR [-b] [minutes]    e.g. wait_for.sh 88be598 "walk exit" /tmp/w
B="${LANE_PREFIX-claude/}design-preview-shots$( [ "$4" = -b ] && echo -b )"; LAST=
for i in $(seq 1 $((${5:-90} * 2))); do
  NEW=$(timeout 25 git ls-remote origin "refs/heads/$B" 2>/dev/null | cut -f1)
  if [ -n "$NEW" ] && [ "$NEW" != "$LAST" ]; then
    LAST=$NEW; timeout 120 git fetch -q --force origin "$B:refs/remotes/origin/$B" || LAST=
    S=$(git show "$NEW:shots/status.txt" 2>/dev/null)
    if grep -q "$1" <<< "$S" && grep -q -E "$2|BUILD FAILED" <<< "$S"; then rm -rf "$3"; mkdir -p "$3"; git archive "$NEW" shots | tar -x -C "$3"; echo "$S"; exit 0; fi
  fi
  sleep 30
done
echo "nothing yet"
