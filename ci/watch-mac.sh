#!/bin/bash
# Says every few seconds what the Mac is busy with and short of, until it is killed. For GitHub's Macs, which
# now and then stop answering during the iPhone tests (LATE-128).
# Usage: ci/watch-mac.sh [seconds between looks]
every=${1:-15}
echo "watch: $(sysctl -n hw.ncpu) cores, $(( $(sysctl -n hw.memsize) / 1048576 )) MB, $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
page=$(sysctl -n hw.pagesize)
SECONDS=0
while :; do
  mem=$(vm_stat | awk -v p="$page" '
    /Pages free/ {f=$3} /Pages active/ {a=$3} /Pages inactive/ {i=$3} /Pages wired/ {w=$4}
    /occupied by compressor/ {c=$5} /Swapins/ {si=$2} /Swapouts/ {so=$2}
    END {printf "free %d active %d inactive %d wired %d compressor %d MB, swapins %d swapouts %d", f*p/1048576, a*p/1048576, i*p/1048576, w*p/1048576, c*p/1048576, si, so}')
  echo "watch ${SECONDS}s: load $(sysctl -n vm.loadavg), $mem, swap $(sysctl -n vm.swapusage | sed 's/  */ /g'), $(ps -A | wc -l | tr -d ' ') processes, $(pgrep -x launchd_sim | wc -l | tr -d ' ') simulators"
  # The busiest, with the processor time each has used in all and its memory in MB.
  ps -Ao pcpu,time,rss,comm -r | awk 'NR>1 && NR<=9 {n=split($4,s,"/"); printf "watch    %5s%% %9s %5d MB %s\n", $1, $2, $3/1024, s[n]}'
  sleep "$every"
done
