#!/bin/bash
# Runs one or more test suites in the simulator, or on the Mac, and shows where the app is stuck if they don't finish.
# Usage: UDID=... (or DESTINATION=...) ci/run-tests.sh <seconds> [suite ...]     No suites means all of them.
set -u
limit=$1; shift
log=$(mktemp)
only=(); for suite in "$@"; do only+=("-only-testing:LateDeveloperTests/$suite"); done

# Runs a command for at most so many seconds. macOS has no timeout command.
within() { perl -e 'alarm shift; exec @ARGV' "$@"; }

within "$limit" xcodebuild test-without-building -project LateDeveloper.xcodeproj -scheme LateDeveloper \
  -destination "${DESTINATION:-id=${UDID:-}}" -derivedDataPath build ${only[@]+"${only[@]}"} >"$log" 2>&1 </dev/null &
tests=$!
# Shortly before the time is up, note what the app is doing.
( sleep $((limit - 40)); within 30 sample LateDeveloper 1 -mayDie -file "$log.stuck" >/dev/null 2>&1 ) >/dev/null 2>&1 </dev/null &
watcher=$!

status=0; wait $tests || status=$?
kill $watcher 2>/dev/null
grep -E "◇ Test run|✔|✘|↳|➜|error:|warning: |\*\* TEST" "$log" || tail -40 "$log"
if [ $status -ne 0 ]; then
  echo "Tests ended with $status."
  if [ $status -eq 142 ] && [ -f "$log.stuck" ]; then
    grep "◇" "$log" | tail -60
    grep -vE "^ *$" "$log.stuck" | cut -c1-200 | head -500
  fi
  pkill -x LateDeveloper
fi
exit $status
