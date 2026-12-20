export PATH="$HOME/loops:$HOME/.local/bin:/opt/homebrew/bin:$PATH"
export PROJECT="group%2Fproject"       # GitLab project path, with / written as %2F
export REPO="$HOME/code/project"       # your clone of that project
export WORKERS="loop-1"                # add loop-2 and loop-3 after you set them up

# Local model, only for loops that use llama-server. Leave MODEL empty to skip it
export MODEL=""                        # path to the first .gguf file
export CHAT_TEMPLATE=""                # path to the template from patch-template.py
