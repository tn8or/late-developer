#!/bin/bash
# Boots the simulator and waits until it has settled. A new one keeps a small CI machine so busy with setting
# itself up that Xcode can't find it, and tests stand still.
# Usage: UDID=... ci/boot-simulator.sh
set -u
xcrun simctl bootstatus "$UDID" -b >/dev/null
SECONDS=0
while [ $SECONDS -lt 480 ]; do
  load=$(sysctl -n vm.loadavg | awk '{print int($2)}')
  echo "$(date +%T) load $load"
  [ "$load" -lt 15 ] && exit 0
  ps -Ao pcpu,rss,comm -r | sed -n 2,6p | cut -c1-150
  sleep 20
done
echo "Still busy after $SECONDS seconds. Going on anyway."
