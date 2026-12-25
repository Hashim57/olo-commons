#!/bin/bash
# Install the Zeus lab on this Apple Silicon Mac. Run once, from any clone of the repo:
#   bash zeus/lab/install.sh
# It makes ~/zeus-lab (the only folder the lab ever writes to or deletes from), clones the repo there,
# and asks launchd to run zeus-lab.sh every 30 minutes. Remove it again with zeus/lab/uninstall.sh.
set -euo pipefail
[ "$(uname -s)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ] || { echo "The lab needs a Mac with Apple Silicon."; exit 1; }
LAB="${ZEUS_LAB_HOME:-$HOME/zeus-lab}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$LAB" "$HOME/Library/LaunchAgents"
touch "$LAB/.zeus-lab"
[ -d "$LAB/olo-commons/.git" ] || git clone -q --depth 1 https://github.com/Hashim57/olo-commons "$LAB/olo-commons"
[ -f "$LAB/config" ] || printf 'HOURS=0-7\nMIN_IDLE_MIN=15\nMIN_FREE_GB=20\nMAX_MINUTES=150\nPAUSE_WHEN_ACTIVE=1\n' > "$LAB/config"
PLIST="$HOME/Library/LaunchAgents/com.helius.zeus-lab.plist"
sed "s|__HOME__|$HOME|g; s|__LAB__|$LAB|g" "$HERE/com.helius.zeus-lab.plist" > "$PLIST"
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"
MEM_GB=$(( $(sysctl -n hw.memsize) / 1073741824 ))
echo "Installed. This Mac: $(sysctl -n machdep.cpu.brand_string), ${MEM_GB} GB memory, $(df -h "$LAB" | awk 'NR==2 {print $4}') free."
echo "Runs start between the hours in $LAB/config, on mains power, after 15 idle minutes, at most once a day."
echo "One more step so results can be pushed: run this once and sign in to GitHub if asked:"
echo "  git -C $LAB/olo-commons push --dry-run origin HEAD:refs/heads/lab"
