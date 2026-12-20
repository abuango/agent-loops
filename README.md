# Agent loops

Scripts that let coding agents take issues from a GitLab project, do them and open merge requests. The scripts need macOS. The example setup has a Claude Opus worker, a worker on a local Qwen model and a Gemini worker in Antigravity.

These are shortened versions of the scripts I run. The tests use a fake GitLab and fake agents. I also ran the supervisor and the reviewer once with real models on a small example. Try the scripts on a test project first.

## How it works

| Script | Started every | What it does |
|---|---|---|
| `supervisor.sh` | 15 minutes | Gives the issues labelled `ready` to the workers that have no job |
| `loop.sh` | 5 minutes, for each worker | Claims one issue, runs the agent in a git worktree and exits |
| `review.sh` | 15 minutes | Reviews new commits on the workers' merge requests, at most three times for each one |
| `check-loops.sh` | hour | Opens an issue when a script has had no successful run for three hours |

The scripts are started by `launchd`, the job scheduler in macOS. `jobs.py` holds the supervisor's jobs, and `claim.sh` uses comments on the issue so that two workers can't take the same one. You merge the merge requests yourself.

## Before you start

The workers run any command without asking, including commands that delete files or push code.

- Use a separate GitLab account that can reach only the projects the workers need, and protect `main`.
- Let only people you trust write issues and comments, because the agents follow what they read there.

## Install

1. Install the tools with `brew install glab jq coreutils`, and [Claude Code](https://code.claude.com/docs).
2. Sign in to both with `glab auth login` and `claude`.
3. Run `./install.sh` once to create `config.sh`, and fill it in.
4. Edit the files in `loops/`. Each one describes a worker, and `WORKERS` in `config.sh` lists the ones to start. Begin with `loop-1`. Add `loop-2` after you set up the local model, and `loop-3` if you have Antigravity's `agy` command.
5. Run `./install.sh` again. It copies the scripts to `~/loops` and starts them.
6. Add the `ready` label to an issue, and follow the work in `~/loops/*.log`.

Run `touch ~/loops/STOP` to stop every worker after its current issue, and delete that file to continue. To stop one worker at once, run `launchctl bootout gui/$(id -u)/local.agent-loops.loop-2`. It releases its issue, and `launchd` starts it again at your next login unless you delete its file in `~/Library/LaunchAgents`. Do this before you install a new version, because the installer ends any run in progress.

A worker that fails leaves the `ready` label on the issue, so the issue is tried again. Remove the label from an issue that keeps failing.

Each issue keeps its worktree in `~/loops/trees`, and you can remove it with `git worktree remove` after the merge request is merged. That command also deletes files that git ignores, such as `.env`, so copy anything you need first.

## Local model

`loops/loop-2.env` connects Claude Code to `llama-server` on the same Mac. The settings are for Qwen4-35B-A3B on a Mac with 64 GB of memory.

1. Install llama.cpp and download the model.
2. Save the chat template from the model's page as `template.jinja`, and run `llama/patch-template.py < template.jinja > patched.jinja`. Without this change, the server returns an error when Claude Code loads a tool.
3. Set `MODEL` and `CHAT_TEMPLATE` in `config.sh` and run `./install.sh`.

After the second summary of one session, `loop-compact-guard.sh` tells this worker to push its work, label the issue `large` and stop. Only the workers without `LOOP_SKIP=large` take it after that.

## Remove

```bash
for file in ~/Library/LaunchAgents/local.agent-loops.*.plist; do
  launchctl bootout "gui/$(id -u)" "$file"; rm "$file"
done
```

## Tests

Run `test/run.sh` on a Mac that has `jq` and `git`.
