#!/bin/bash
# Boots the simulator and waits until it has settled. After its first start it launches hundreds of system
# processes and widgets, which on a CI machine with 3 cores takes many minutes. Until then tests stand still.
# Usage: UDID=... ci/boot-simulator.sh
set -u
xcrun simctl bootstatus "$UDID" -b >/dev/null
SECONDS=0 calm=0
while [ $SECONDS -lt 780 ]; do
  # How many processes want a core right now. The load average lags minutes behind.
  busy=$(ps -Ao state | grep -c '^R')
  echo "$(date +%T) $busy busy"
  if [ "$busy" -lt 12 ]; then calm=$((calm + 1)); else calm=0; fi
  [ $calm -ge 3 ] && exit 0
  sleep 10
done
echo "Still busy after $SECONDS seconds. Going on anyway."
