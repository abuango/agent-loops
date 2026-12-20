#!/bin/bash
# Runs after every summary. Does nothing unless the loop sets LOOP_MAX_COMPACTIONS
[ -n "$LOOP_MAX_COMPACTIONS" ] || exit 0
file="$TMPDIR/$(jq -r .session_id).count"
count=$(( $(cat "$file" 2>/dev/null || echo 0) + 1 ))
echo "$count" > "$file"
[ "$count" -lt "$LOOP_MAX_COMPACTIONS" ] || echo "This task is too large for your context.
Commit and push your work, comment on the issue with what is done and what is left,
add the label 'large' to the issue, and stop."
