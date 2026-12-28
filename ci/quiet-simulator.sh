#!/bin/bash
# Lets the iPhone simulator's own programs wait for the processors, until it is killed, so the tests and the Mac
# itself come first. A new simulator draws its lock screen and three dozen widgets without a graphics card, and
# on a 3-core Mac that left nothing for anything else (LATE-128).
# Only for the processors. "taskpolicy -b" also makes them wait for the disk, and then the simulator took
# 11 minutes to start instead of 5.
# Usage: ci/quiet-simulator.sh &
# The few that the tested app is started and shown by.
keep='/(SpringBoard|backboardd|runningboardd|launchd_sim|xpcproxy_sim|testmanagerd)$'
seen=" "
while :; do
  for pid in $(ps -Ao pid=,comm= | grep "/RuntimeRoot/" | grep -vE "$keep" | awk '{print $1}'); do
    case "$seen" in *" $pid "*) continue ;; esac
    seen="$seen$pid "
    renice 20 -p "$pid" >/dev/null 2>&1
  done
  sleep 3
done
