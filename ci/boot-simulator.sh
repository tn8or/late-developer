#!/bin/bash
# TEMPORARY: only shows what keeps the machine busy after the simulator has booted, and stops there.
sysctl -n hw.ncpu hw.memsize; sysctl vm.swapusage vm.loadavg
xcrun simctl list runtimes | head; xcrun simctl list devices | grep "$UDID"
xcrun simctl bootstatus "$UDID" -b | tail -3
SECONDS=0
while [ $SECONDS -lt 300 ]; do
  echo "== $(date +%T) $(sysctl -n vm.loadavg) $(sysctl -n vm.swapusage)"
  ps -Ao pcpu,rss,state,comm -r | sed -n 2,14p | sed 's#/.*/##' | cut -c1-100
  echo "states: $(ps -Ao state | cut -c1 | sort | uniq -c | tr '\n' ' ')"
  sleep 30
done
exit 1
