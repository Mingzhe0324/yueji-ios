#!/bin/bash
# Replaces this lane's design-preview-shots branch with this run's screenshots (one commit, no history).
SOURCE=$(git log -1 --format='%h %s')
{ echo "source: $SOURCE"; echo "published: $(date -u)"; } >> shots/status.txt
export GIT_INDEX_FILE=/tmp/shots.index; rm -f "$GIT_INDEX_FILE"
git add -f shots
TREE=$(git write-tree)
COMMIT=$(git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" commit-tree "$TREE" -m "Screenshots of $SOURCE")
NAME="${GITHUB_REF_NAME:-design-preview}"
git push -q --force origin "$COMMIT:refs/heads/${NAME/design-preview/design-preview-shots}"
