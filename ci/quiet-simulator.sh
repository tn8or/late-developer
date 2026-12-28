#!/bin/bash
# Gives the iPhone simulator's own programs the lowest priority, until it is killed, so the tests and the Mac
# itself come first. A new simulator draws its lock screen and three dozen widgets without a graphics card, and
# on a 3-core Mac that left nothing for anything else (LATE-128).
# Usage: ci/quiet-simulator.sh &
# The few that the tested app is started and shown by.
keep='/(SpringBoard|backboardd|runningboardd|launchd_sim|xpcproxy_sim|testmanagerd)$'
seen=" "
while :; do
  for pid in $(ps -Ao pid=,comm= | grep "/RuntimeRoot/" | grep -vE "$keep" | awk '{print $1}'); do
    case "$seen" in *" $pid "*) continue ;; esac
    seen="$seen$pid "
    taskpolicy -b -p "$pid" 2>/dev/null
  done
  sleep 3
done
