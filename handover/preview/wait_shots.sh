#!/bin/bash
# Waits for a lane's next publish and unpacks it. Usage: wait_shots.sh OLD_SHA OUTDIR [max minutes] [-b]
# OLD_SHA: git ls-remote origin refs/heads/claude/design-preview-shots   (read it BEFORE pushing; "none" if the branch does not exist)
# One Bash call may last 10 minutes at most: use "9" for the minutes and call it again until the pictures are there.
OLD=$1; DIR=$2; MAX=${3:-9}; B="claude/design-preview-shots${4:-}"
for i in $(seq 1 $((MAX * 2))); do
  NEW=$(timeout 25 git ls-remote origin "refs/heads/$B" 2>/dev/null | cut -f1)
  if [ -n "$NEW" ] && [ "$NEW" != "$OLD" ]; then
    timeout 120 git fetch -q --force origin "$B:refs/remotes/origin/$B" && mkdir -p "$DIR" && git archive "$NEW" shots | tar -x -C "$DIR"
    echo "new shots $NEW"; tail -45 "$DIR/shots/status.txt"; exit 0
  fi
  sleep 30
done
echo "no new pictures after $MAX minutes"
