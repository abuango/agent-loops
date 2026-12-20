#!/bin/bash
# check-loops.sh: opens an issue when a loop has had no successful run for three hours
cd "$HOME/loops" && . ./config.sh || exit 1
[ -f STOP ] && exit 0
for id in $WORKERS supervisor review; do
  if [ -n "$(find "$id.ok" -mmin -180 2>/dev/null)" ]; then
    rm -f "$id.alarm"
  elif [ ! -f "$id.alarm" ]; then
    glab api -X POST "projects/$PROJECT/issues" \
      -f title="$id has had no successful run for 3 hours" >/dev/null && touch "$id.alarm"
  fi
done
