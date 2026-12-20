#!/bin/bash
# claim.sh issues/12 or claim.sh merge_requests/34: succeeds if this loop gets it
set -o pipefail
notes="projects/$PROJECT/$1/notes"

# Loop comments from the last 90 minutes, after the last RELEASE
active() {
  glab api "$notes?sort=desc&per_page=100" | jq 'sort_by(.id)
    | map(select(.body | test("^(CLAIM|HEARTBEAT|RELEASE) ")))
    | map(select((.created_at[:19] + "Z" | fromdate) > now - 5400))
    | .[((map(.body | startswith("RELEASE")) | rindex(true)) // -1) + 1:]'
}

[ "$(active | jq length)" = 0 ] || exit 1
mine=$(glab api -X POST "$notes" -f body="CLAIM $LOOP_ID" | jq -e .id) || exit 1
[ "$(active | jq '.[0].id')" = "$mine" ]
