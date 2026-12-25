#!/bin/bash
# Remove the Zeus lab from this Mac:  bash zeus/lab/uninstall.sh [--delete-data]
# Without --delete-data the folder ~/zeus-lab stays (logs, cached model, results not yet pushed).
set -euo pipefail
LAB="${ZEUS_LAB_HOME:-$HOME/zeus-lab}"
PLIST="$HOME/Library/LaunchAgents/com.helius.zeus-lab.plist"
launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
echo "The lab no longer starts by itself."
if [ "${1:-}" = "--delete-data" ]; then
  if [ -f "$LAB/.zeus-lab" ] && [ "$LAB" != "$HOME" ] && [ "$LAB" != "/" ]; then rm -rf "$LAB"; echo "Deleted $LAB."; else echo "Not deleting $LAB: it is not a lab folder."; fi
else
  echo "$LAB is still there; run again with --delete-data to remove it."
fi
