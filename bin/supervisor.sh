#!/bin/bash
# supervisor.sh: gives the ready issues to the workers
set -o pipefail
cd "$HOME/loops" && . ./config.sh || exit 1
[ -f STOP ] && exit 0

# Collect the state without a model
jobs=$(jobs.py list) || exit 1
free=$(jq -r '($ENV.WORKERS | split(" ")) - map(.worker) | join(", ")' <<<"$jobs")
workers=$(for id in $WORKERS; do . "./$id.env"; echo "$id: $ABOUT"; done)
ready=$(glab api "projects/$PROJECT/issues?state=opened&labels=ready&sort=asc&per_page=50" |
  jq -r --argjson jobs "$jobs" '.[] | select(.iid | IN($jobs[].issue) | not)
    | "Issue \(.iid): \(.title)\nLabels: \(.labels | join(", "))\n\(.description)\n"') || exit 1

# Call the model only if a worker is free and an issue is waiting that it has not already left
if [ -n "$free" ] && [ -n "$ready" ] && [ "$free $ready" != "$(cat supervisor.left 2>/dev/null)" ]; then
  timeout 60m claude --model opus --allowedTools "Bash(jobs.py give:*)" \
    -p "You assign issues to coding agents. You do not write code. The agents are:
$workers

Agents without a job: $free
Give each of them up to two jobs, the most useful first, with this command:
jobs.py give <agent> <issue number> '<text>'
In the text, say what is wrong, which files matter and what counts as done.
Do not give two agents changes to the same files. Leave an issue if no agent fits.

$ready" || exit 1
  [ "$(jobs.py list)" != "$jobs" ] || echo "$free $ready" > supervisor.left
fi
touch supervisor.ok
