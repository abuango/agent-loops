#!/bin/bash
# loop.sh <loop-id>: does one issue, then exits
set -o pipefail
export LOOP_ID="$1"
cd "$HOME/loops" && . ./config.sh || exit 1
set -a; . "./$LOOP_ID.env" || exit 1; set +a
[ -f STOP ] && exit 0

# Take a job from the supervisor. Read the GitLab queue only if the supervisor has stopped
if job=$(jobs.py next "$LOOP_ID"); then
  issues=${job%% *} note=${job#* }
  trap 'jobs.py done "$LOOP_ID"' EXIT
elif [ -n "$(find supervisor.ok -mmin -75 2>/dev/null)" ]; then
  touch "$LOOP_ID.ok"; exit 0
else
  issues=$(glab api "projects/$PROJECT/issues?state=opened&labels=ready&sort=asc&per_page=100" |
    jq --arg skip "$LOOP_SKIP" '.[] | select(.labels | index($skip) | not) | .iid') || exit 1
fi

# Claim the issue
for n in $issues; do
  claim.sh "issues/$n" && issue=$n && break
done
[ -n "$issue" ] || { touch "$LOOP_ID.ok"; exit 0; }
url="projects/$PROJECT/issues/$issue"
comment() { glab api -X POST "$url/notes" -f body="$1 $LOOP_ID" >/dev/null 2>&1; }

# Keep the claim while this script runs. However it ends, stop the agent and release the claim
while sleep 1200; do comment HEARTBEAT; done & disown
heartbeat=$!
finish() {
  kill "$heartbeat" $pid 2>/dev/null; wait $pid
  comment RELEASE
  [ -z "$job" ] || jobs.py done "$LOOP_ID"
}
trap finish EXIT

# Continue in the worktree or the branch of an earlier run if there is one
branch="loop/$issue" tree="$HOME/loops/trees/$issue"
git -C "$REPO" fetch -q origin || exit 1
[ -d "$tree" ] ||
  git -C "$REPO" worktree add -q --detach "$tree" "origin/$branch" 2>/dev/null ||
  git -C "$REPO" worktree add -q --detach "$tree" origin/HEAD || exit 1
cd "$tree" || exit 1
TMPDIR=$(mktemp -d) && export TMPDIR

agent=(claude --permission-mode bypassPermissions --settings "$HOME/loops/claude-settings.json")
[ "$LOOP_ENGINE" = agy ] && agent=(agy --dangerously-skip-permissions)
timeout "${LOOP_TIMEOUT:-90m}" "${agent[@]}" --model "$LOOP_MODEL" \
  -p "Do GitLab issue #$issue in this repository. $note
If $branch has an open merge request, do what its latest review asks for.
Run the tests. After each commit, run 'git push origin HEAD:refs/heads/$branch'.
If there is no merge request, open one from $branch with 'Closes #$issue' in the description.
Keep temporary files in $TMPDIR. Do not wait for CI or for a review. $LOOP_RULES" &
pid=$!
wait $pid || exit 1

# Remove the ready label, unless the agent handed the issue on to another worker
handed_on=$(glab api "$url" | jq --arg skip "$LOOP_SKIP" '.labels | index($skip) != null') || exit 1
[ "$handed_on" = true ] || glab api -X PUT "$url" -f remove_labels=ready >/dev/null || exit 1
touch "$HOME/loops/$LOOP_ID.ok"
