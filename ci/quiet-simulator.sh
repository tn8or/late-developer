#!/bin/bash
# Lets the iPhone simulator's own programs wait for the processors, until it is killed, so the tests and the Mac
# itself come first. A new simulator draws its lock screen and three dozen widgets without a graphics card, and
# on a 3-core Mac that left nothing for anything else (LATE-128).
# Usage: ci/quiet-simulator.sh [tiers|extras] &
mode=${1:-tiers}
# The few that the tested app is started and shown by.
keep='/(SpringBoard|backboardd|runningboardd|launchd_sim|xpcproxy_sim|testmanagerd)$'
# What a test of this app never asks for.
extras='Widget|Poster|chronod|Spotlight|searchd|spotlightknowledge|News|Siri|assistant|photoanalysisd|mediaanalysisd|healthd|homed|passd|Passbook|storekitd|itunes|amsengagementd|icloud|nanotimekit|intelligenceplatformd|ScreenTime|suggestd|proactive|linkd|duetexpertd|biomed|triald|parsec|weatherd|Maps|locationd|routined|contextstored|knowledge|tipsd|familycircled|appstored|akd|IDSBlastDoor|identityservicesd|imagent|apsd|sharingd|rapportd|Calendar|Fitness|Health|Sleep|Safari|Barcode|Music|People|Photos|Relive|managedappdistributiond|provjobd'
seen=" "
while :; do
  ps -Ao pid=,comm= | grep "/RuntimeRoot/" | grep -vE "$keep" | while read -r pid comm; do
    case "$seen" in *" $pid "*) continue ;; esac
    if [ "$mode" = tiers ]; then
      # The lowest of the system's own steps for the processors. "-b" also makes them wait for the disk, and
      # then the simulator took 11 minutes to start instead of 5. "renice" made no difference.
      taskpolicy -t 5 -l 5 -p "$pid" 2>/dev/null
    elif [ "$mode" = all ]; then
      taskpolicy -b -p "$pid" 2>/dev/null
    elif echo "${comm##*/}" | grep -qE "$extras"; then
      taskpolicy -b -p "$pid" 2>/dev/null
    fi
    echo "$pid"
  done > /tmp/quiet.new
  seen="$seen$(tr '\n' ' ' < /tmp/quiet.new)"
  sleep 3
done
