#!/bin/bash
# install.sh: copies the scripts to ~/loops and starts them with launchd
set -euo pipefail
cd "$(dirname "$0")"
[ -f config.sh ] || { cp config.example.sh config.sh; echo "Edit config.sh, then run this again"; exit 1; }
. ./config.sh
for tool in glab jq timeout claude; do
  command -v "$tool" >/dev/null || { echo "Install $tool first"; exit 1; }
done
mkdir -p "$HOME/loops/trees" "$HOME/Library/LaunchAgents"
cp bin/* loops/*.env config.sh "$HOME/loops/"

start() {  # start <name> <seconds> <script> [argument]
  local label="local.agent-loops.$1" file="$HOME/Library/LaunchAgents/local.agent-loops.$1.plist"
  cat > "$file" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$HOME/loops/$3</string><string>${4:-}</string></array>
  <key>StartInterval</key><integer>$2</integer>
  <key>StandardOutPath</key><string>$HOME/loops/$1.log</string>
  <key>StandardErrorPath</key><string>$HOME/loops/$1.log</string>
</dict>
</plist>
PLIST
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$file" 2>/dev/null ||
    { sleep 5; launchctl bootstrap "gui/$(id -u)" "$file"; }  # the old copy may still be stopping
}

for id in $WORKERS; do start "$id" 300 loop.sh "$id"; done
start supervisor 900 supervisor.sh
start review 900 review.sh
start check 3600 check-loops.sh
[ -z "$MODEL" ] || start llama 60 llama-server.sh
echo "Started: $WORKERS supervisor review check${MODEL:+ llama}"
