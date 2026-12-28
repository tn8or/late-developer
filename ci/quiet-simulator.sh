#!/bin/bash
# Gives the iPhone simulator's own programs the lowest priority, until it is killed, so the tests and the Mac
# itself come first. A new simulator draws its lock screen and three dozen widgets without a graphics card. On
# GitHub's 3-core Macs that took every processor, the load went to 300 to 600, and now and then the Mac stopped
# answering. With this the load stays under 100 (LATE-128).
# The price: the simulator takes 11 minutes to start instead of 5.
# These made no difference: renice, taskpolicy -t 5 -l 5, and the lowest priority for widgets and posters only.
# Usage: ci/quiet-simulator.sh &
# The few that the tested app is started, shown and drawn by. Without the last three, a view that a test drew
# came back black in two runs of six.
keep='/(SpringBoard|backboardd|runningboardd|launchd_sim|xpcproxy_sim|testmanagerd|SimMetalHost|SimRenderServer|MTLCompilerService)$'
seen=" "
while :; do
  for pid in $(ps -Ao pid=,comm= | grep "/RuntimeRoot/" | grep -vE "$keep" | awk '{print $1}'); do
    case "$seen" in *" $pid "*) continue ;; esac
    seen="$seen$pid "
    taskpolicy -b -p "$pid" 2>/dev/null
  done
  sleep 3
done
