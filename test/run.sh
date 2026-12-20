#!/bin/bash
# Tests the scripts with a fake GitLab, fake agents and a temporary home folder
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T=$(mktemp -d "$ROOT/test/run.XXXXXX")
fails=0
export HOME="$T/home" FAKE_DB="$T/db.json"
L="$HOME/loops"
mkdir -p "$HOME/.local/bin" "$HOME/code"
cp "$ROOT"/test/bin/* "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"

is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fails=$((fails + 1)); fi; }
db() { jq -nc "$1" > "$FAKE_DB"; }
q() { jq -c "$1" "$FAKE_DB"; }
at() { date -u -v-"$1"M +%Y-%m-%dT%H:%M:%S.000Z; }
age() { touch -t "$(date -v-"$2"M +%Y%m%d%H%M)" "$L/$1"; }
has() { [ -e "$L/$1" ] && echo yes || echo no; }
ahead() { git -C "$T/origin.git" rev-list --count "main..loop/$1"; }
issue() { echo "\"$1\":{title:\"t$1\",description:\"d$1\",labels:[\"ready\"${2:+,\"$2\"}]}"; }

# install
cp -R "$ROOT/bin" "$ROOT/loops" "$ROOT/install.sh" "$ROOT/config.example.sh" "$T/"
"$T/install.sh" >/dev/null; is "install asks for a config first" "$?$(has config.sh)" 1no
sed -i "" 's/^export WORKERS=.*/export WORKERS="loop-1 loop-2 loop-3"/' "$T/config.sh"
"$T/install.sh" >/dev/null; is "install succeeds" $? 0
is "six jobs started" "$(grep -c bootstrap "$HOME/launchctl.log")" 6
is "valid launchd files" "$(plutil -lint -s "$HOME"/Library/LaunchAgents/*.plist && echo yes)" yes
export PATH="$L:$PATH" PROJECT="group%2Fproject" WORKERS="loop-1 loop-2 loop-3"

# claims
race() {
  export FAKE_DB="$T/race.$1.json"; db '{}'
  for id in a b c d; do (LOOP_ID=$id claim.sh issues/1 && echo "$id" >> "$T/won.$1") & done; wait
}
for batch in 0 5 10 15 20; do for i in 1 2 3 4 5; do (race $((batch + i))) & done; wait; done
is "25 races of 4 loops have one winner each" "$(cat "$T"/won.* | wc -l | tr -d ' ')$(ls "$T"/won.* | wc -l | tr -d ' ')" 2525
db "{notes:{\"issues/1\":[{id:1,body:\"CLAIM x\",created_at:\"$(at 100)\"}]}}"
LOOP_ID=a claim.sh issues/1; is "a claim expires after 90 minutes" $? 0
db "{notes:{\"issues/1\":[{id:1,body:\"CLAIM x\",created_at:\"$(at 100)\"},{id:2,body:\"HEARTBEAT x\",created_at:\"$(at 30)\"}]}}"
LOOP_ID=a claim.sh issues/1; is "a heartbeat keeps the claim" "$?$(q '.notes["issues/1"] | length')" 12
db "{notes:{\"merge_requests/3\":[{id:1,body:\"CLAIM x\",created_at:\"$(at 20)\"},{id:2,body:\"RELEASE x\",created_at:\"$(at 10)\"}]}}"
LOOP_ID=a claim.sh merge_requests/3; is "a released merge request is free" $? 0
GLAB_DOWN=1 LOOP_ID=a claim.sh issues/9 2>/dev/null; is "no claim while GitLab is down" $? 1

# worker
git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$HOME/code/project" 2>/dev/null
(cd "$HOME/code/project" && git checkout -q -B main && echo a > a && git add a &&
  git -c user.name=test -c user.email=test@example.com commit -qm a && git push -q origin main && git remote set-head origin main)
db "{issues:{$(issue 7)}}"; loop.sh loop-1
is "a worker does an issue" "$?$(ahead 7)$(has loop-1.ok)$(q '.issues["7"].labels')" '01yes[]'
is "it claims and releases" "$(q '[.notes["issues/7"][].body]')" '["CLAIM loop-1","RELEASE loop-1"]'
is "it passes the model and the hook settings" "$(grep -cxE 'opus|.*claude-settings.json' "$HOME/agent.args")" 2
db "{issues:{$(issue 7)}}"; loop.sh loop-2; is "another loop continues the work" "$?$(ahead 7)" 02
is "the local loop uses the local model" "$(grep -cx qwen4 "$HOME/agent.args")" 1
db "{issues:{$(issue 9)}}"; loop.sh loop-3; is "Antigravity does an issue" "$?$(ahead 9)$(head -1 "$HOME/agent.args")" 01agy
is "Antigravity gets its extra rules" "$(grep -c 'as a draft' "$HOME/agent.args")" 1
db "{issues:{$(issue 10 large)}}"; loop.sh loop-2; is "the local loop skips large issues" "$?$(q '.notes')" '0{}'
db "{issues:{$(issue 8)}}"; age loop-1.ok 200; CLAUDE_FAIL=1 loop.sh loop-1
is "a failed agent is a failed run" "$?$(find "$L/loop-1.ok" -mmin -180 | wc -l | tr -d ' ')$(q '.issues["8"].labels')$(has trees/8/unfinished.txt)" '10["ready"]yes'
is "a failed agent releases its claim" "$(q '[.notes["issues/8"][].body]')" '["CLAIM loop-1","RELEASE loop-1"]'
GLAB_DOWN=1 loop.sh loop-1 2>/dev/null; is "a GitLab failure is a failed run" $? 1
db "{issues:{$(issue 11)}}"; age loop-1.ok 200; GLAB_FAIL=PUT loop.sh loop-1
is "a label that cannot be removed is a failed run" "$?$(find "$L/loop-1.ok" -mmin -180 | wc -l | tr -d ' ')" 10
db "{issues:{$(issue 12)}}"; AGENT_LABEL=12 loop.sh loop-2; is "an issue that is handed on stays ready" "$?$(q '.issues["12"].labels')" '0["large","ready"]'
loop.sh loop-1; is "a stronger worker finishes it" "$?$(q '.issues["12"].labels')" '0["large"]'
db "{issues:{$(issue 13)}}"; FAST=1 AGENT_SLEEP=2 loop.sh loop-1 2>/dev/null
is "a long run keeps its claim" "$(q '[.notes["issues/13"][].body] | (map(select(. == "HEARTBEAT loop-1")) | length > 1) and .[-1] == "RELEASE loop-1"')" true

# queue and supervisor
jobs.py give loop-1 21 "Fix the parser; it's in a.py"; jobs.py give loop-1 22 second
jobs.py give loop-2 21 x 2>/dev/null; is "an issue gets one worker" "$?$(jobs.py list | jq length)" 12
jobs.py give loop-9 23 x 2>/dev/null; is "an unknown worker is refused" "$?$(jobs.py list | jq length)" 12
cp "$L/jobs.json" "$T/jobs.json"; (for i in $(seq 40 59); do jobs.py give loop-3 "$i" x & done; wait); is "parallel writes are kept" "$(jobs.py list | jq length)" 22
cp "$T/jobs.json" "$L/jobs.json"
db "{issues:{$(issue 5),$(issue 21),$(issue 22)}}"; loop.sh loop-1
is "a worker does its first job" "$?$(grep -c "Fix the parser; it's in a.py" "$HOME/agent.args")$(jobs.py list | jq -c 'map(select(.worker=="loop-1").issue)')" '01[22]'
touch "$L/supervisor.ok"; loop.sh loop-3; is "a worker waits for the supervisor" "$?$(q '.notes["issues/5"]')" 0null
age supervisor.ok 120; loop.sh loop-3; is "it reads GitLab if the supervisor has stopped" "$?$(q '.issues["5"].labels')" '0[]'
: > "$HOME/agent.args"; db '{issues:{}}'; supervisor.sh; is "no model call without ready issues" "$?$(wc -c < "$HOME/agent.args" | tr -d ' ')" 00
db "{issues:{$(issue 22),$(issue 32)}}"; supervisor.sh >/dev/null
is "the supervisor sees free workers and open issues" "$?$(grep -c 'without a job: loop-2, loop-3$' "$HOME/agent.args")$(grep -c '^Issue 32' "$HOME/agent.args")$(grep -c '^Issue 22' "$HOME/agent.args")" 0110
is "the supervisor knows each worker" "$(grep -cE '^loop-[123]: .+' "$HOME/agent.args")" 3
: > "$HOME/agent.args"; supervisor.sh; is "an issue the model left is not offered again" "$?$(wc -c < "$HOME/agent.args" | tr -d ' ')" 00
jobs.py give loop-2 32 b; jobs.py give loop-3 33 c; : > "$HOME/agent.args"; supervisor.sh; is "no model call when all have jobs" "$?$(wc -c < "$HOME/agent.args" | tr -d ' ')" 00

# review
git -C "$HOME/code/project" fetch -q; sha=$(git -C "$T/origin.git" rev-parse loop/7)
mr="merge_requests:{\"3\":{title:\"T\",description:\"D\",sha:\"$sha\",source_branch:\"loop/7\"},\"4\":{title:\"T\",description:\"D\",sha:\"$sha\",source_branch:\"feature\"}},issues:{\"7\":{title:\"t\",description:\"d\",labels:[]}}"
db "{$mr}"; CLAUDE_OUT=$'a.py:1 is wrong\nVERDICT: changes' review.sh
is "a review asks for changes" "$?$(q '.notes["merge_requests/3"][0].body | startswith("REVIEW ")')$(q '.issues["7"].labels')$(has review.ok)" '0true["ready"]yes'
is "other branches are left alone" "$(q '.notes["merge_requests/4"]')" null
CLAUDE_OUT='VERDICT: approve' review.sh; is "a commit is reviewed once" "$(q '.notes["merge_requests/3"] | length')" 1
db "{$mr}"; CLAUDE_OUT='VERDICT: approve' review.sh; is "an approval does not reopen the issue" "$(q '.issues["7"].labels')" '[]'
db "{$mr,notes:{\"merge_requests/3\":[{id:1,body:\"REVIEW a\"},{id:2,body:\"REVIEW b\"},{id:3,body:\"REVIEW c\"}]}}"
CLAUDE_OUT=x review.sh; is "three reviews are the limit" "$(q '.notes["merge_requests/3"] | length')" 3
GLAB_DOWN=1 review.sh 2>/dev/null; is "a GitLab failure is a failed review run" $? 1
db "{$mr}"; GLAB_FAIL=PUT CLAUDE_OUT='VERDICT: changes' review.sh; is "a review that cannot reopen the issue is tried again" "$?$(q '.notes["merge_requests/3"]')" 1null
CLAUDE_OUT='**VERDICT: changes**' review.sh; is "a verdict in bold counts" "$(q '.issues["7"].labels')" '["ready"]'
db "{$mr} | .issues[\"7\"].labels = [\"ready\"]"; CLAUDE_OUT=x review.sh; is "unfinished work is not reviewed" "$?$(q '.notes')" '0{}'

# alarm, summary limit, template, stop
db '{}'; touch "$L"/{loop-1,loop-2,supervisor,review}.ok; age loop-3.ok 240; check-loops.sh; check-loops.sh
is "one alarm for the silent loop" "$(q .opened)" '["loop-3 has had no successful run for 3 hours"]'
touch "$L/loop-3.ok"; check-loops.sh; is "the alarm clears" "$(has loop-3.alarm)" no
guard() { echo '{"session_id":"s"}' | TMPDIR="$T" LOOP_MAX_COMPACTIONS=$1 loop-compact-guard.sh | wc -l | tr -d ' '; }
is "the summary limit speaks at the second summary" "$(guard '')$(guard 2)$(guard 2)" 003
printf "    {%%- else -%%}\n        {{- raise_exception('Unexpected content part type ' ~ x) -}}\n" > "$T/t.jinja"
is "the template gets one new branch" "$("$ROOT/llama/patch-template.py" < "$T/t.jinja" | grep -c tool_reference)" 1
echo other | "$ROOT/llama/patch-template.py" 2>/dev/null; is "an unknown template is refused" $? 1
db "{issues:{$(issue 60)}}"; touch "$L/STOP"; loop.sh loop-3; supervisor.sh; review.sh; is "STOP stops everything" "$(q .notes)" null
for file in "$ROOT"/install.sh "$ROOT"/bin/*.sh; do /bin/bash -n "$file" || fails=$((fails + 1)); done
echo "failures: $fails"
exit "$fails"
