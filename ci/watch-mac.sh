#!/bin/bash
# Says every few seconds what the Mac is busy with and short of, until it is killed. Written to find out why
# GitHub's Macs stopped answering during the iPhone tests (LATE-128), and kept for the next slow or frozen run:
# start it in the same step as what is to be measured.
# Usage: ci/watch-mac.sh [seconds between looks] &
every=${1:-15}
echo "watch: $(sysctl -n hw.ncpu) cores, $(( $(sysctl -n hw.memsize) / 1048576 )) MB, $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
echo "watch: swap $(sysctl -n vm.swap_enabled 2>/dev/null), compressor mode $(sysctl -n vm.compressor_mode 2>/dev/null), $(df -h /System/Volumes/VM 2>/dev/null | tail -1)"
page=$(sysctl -n hw.pagesize)
# The last part of a program's path, which may hold spaces.
name='{ $1=$1; n=split($0, s, "/"); print s[n] }'
SECONDS=0
while :; do
  mem=$(vm_stat | awk -v p="$page" '
    /Pages free/ {f=$3} /Pages active/ {a=$3} /Pages inactive/ {i=$3} /Pages wired/ {w=$4} /File-backed/ {fb=$3}
    /Anonymous pages/ {an=$3} /occupied by compressor/ {c=$5} /Pageins/ {pi=$2} /Swapins/ {si=$2} /Swapouts/ {so=$2}
    /Decompressions/ {d=$2}
    END {printf "free %d active %d inactive %d wired %d files %d anonymous %d compressor %d MB, pageins %d decompressions %d swapins %d swapouts %d", f*p/1048576, a*p/1048576, i*p/1048576, w*p/1048576, fb*p/1048576, an*p/1048576, c*p/1048576, pi, d, si, so}')
  echo "watch ${SECONDS}s: load $(sysctl -n vm.loadavg), pressure $(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null), $mem, swap $(sysctl -n vm.swapusage | sed 's/  */ /g'), $(ps -A | wc -l | tr -d ' ') processes, $(pgrep -x launchd_sim | wc -l | tr -d ' ') simulators"
  # Over one second: how much of the processors is the programs', the system's, and unused.
  top -l 2 -n 0 -s 1 2>/dev/null | grep "CPU usage" | tail -1 | sed 's/^/watch    /'
  # The busiest, with the processor time each has used in all and its memory in MB.
  ps -Ao pcpu,time,rss,comm -r | sed 1d | head -8 | while read -r cpu time rss comm; do
    printf "watch    %5s%% %9s %5d MB %s\n" "$cpu" "$time" $((rss / 1024)) "$(echo "$comm" | awk "$name")"
  done
  # The biggest.
  echo "watch    biggest: $(ps -Ao rss,comm -m | sed 1d | head -8 | while read -r rss comm; do printf "%s %d MB, " "$(echo "$comm" | awk "$name")" $((rss / 1024)); done)"
  sleep "$every"
done
