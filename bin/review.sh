#!/bin/bash
# review.sh: reviews each loop merge request that has new commits, at most three times
set -o pipefail
cd "$HOME/loops" && . ./config.sh || exit 1
[ -f STOP ] && exit 0
tree="$HOME/loops/trees/review"  # one worktree for all reviews, so copies do not pile up
git -C "$REPO" fetch -q origin || exit 1
[ -d "$tree" ] || git -C "$REPO" worktree add -q --detach "$tree" origin/HEAD || exit 1

list=$(glab api "projects/$PROJECT/merge_requests?state=opened&per_page=100" |
  jq -r '.[] | select(.source_branch | test("^loop/[0-9]+$"))
    | "\(.iid) \(.sha) \(.source_branch[5:])"') || exit 1
while read -r mr sha issue; do
  [ -n "$mr" ] || continue
  url="projects/$PROJECT/merge_requests/$mr"
  # An issue that still has the ready label is not finished
  working=$(glab api "projects/$PROJECT/issues/$issue" | jq '.labels | index("ready") != null') || exit 1
  [ "$working" = false ] || continue
  todo=$(glab api "$url/notes?per_page=100" | jq --arg sha "$sha" '
    map(.body | select(startswith("REVIEW "))) | length < 3 and all(contains($sha) | not)') || exit 1
  [ "$todo" = true ] || continue
  about=$(glab api "$url" | jq -r '.title + "\n" + .description') || exit 1
  git -C "$tree" checkout -q --detach "$sha" || exit 1

  review=$(cd "$tree" && timeout 30m claude --model sonnet \
    --allowedTools "Read,Grep,Glob,Bash(git diff:*),Bash(git log:*)" \
    -p "Review the change in 'git diff origin/HEAD...HEAD' against this description:
$about
Read the code around the change. Check that every test the description names exists.
List the defects with file and line. End with the line VERDICT: approve or VERDICT: changes." \
    </dev/null) || exit 1
  if grep -qi 'VERDICT:[* ]*changes' <<<"$review"; then
    glab api -X PUT "projects/$PROJECT/issues/$issue" -f add_labels=ready >/dev/null || exit 1
  fi
  glab api -X POST "$url/notes" -f body="REVIEW $sha

$review" >/dev/null || exit 1
done <<<"$list"
touch review.ok
