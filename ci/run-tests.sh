#!/bin/bash
# Runs one or more test suites that are already built, and shows where the app is stuck if they don't finish.
# Usage: DESTINATION=... ci/run-tests.sh <seconds> [suite ...]     No suites means all of them.
# With UDID set, the destination is that simulator.
set -u
limit=$1; shift
destination=${DESTINATION:-id=$UDID}
log=$(mktemp)
only=(); for suite in "$@"; do only+=("-only-testing:LateDeveloperTests/$suite"); done

echo "Testing ${*:-everything}"
xcodebuild test-without-building -project LateDeveloper.xcodeproj -scheme LateDeveloper \
  -destination "$destination" -destination-timeout 120 -derivedDataPath build ${only[@]+"${only[@]}"} >"$log" 2>&1 </dev/null &
tests=$!
# As it happens, so that the times in the log are right, and there is something to read if the machine freezes.
tail -n +1 -f "$log" > >(grep --line-buffered -E "Test run|✔|✘|↳|➜|^[^[]*error:|\*\* TEST") &
follower=$!

# xcodebuild doesn't stop when it is asked nicely, so it is killed when the time is up.
# Measured by the clock: on a busy machine a sleep of 2 seconds can take much longer.
SECONDS=0
while kill -0 $tests 2>/dev/null && [ $SECONDS -lt "$limit" ]; do sleep 2; done
echo "Stopped waiting after $SECONDS seconds, load $(uptime | sed 's/.*averages*: //')"

status=0
if kill -0 $tests 2>/dev/null; then
  status=124
  # Busy or waiting? The processor time used so far tells, also when there is no answer from sample.
  ps -Ao pcpu,time,comm -r | head -15
  ps -Ao pid,pcpu,time,comm | grep -E "LateDeveloper$"
  sample LateDeveloper 1 -mayDie -file "$log.stuck" >/dev/null 2>&1 </dev/null &
  sampler=$!
  SECONDS=0
  while kill -0 $sampler 2>/dev/null && [ $SECONDS -lt 150 ]; do sleep 2; done
  kill -9 $sampler $tests 2>/dev/null
  pkill -9 -x LateDeveloper
  # A simulator that lost its test run this way answers nothing more until it is restarted.
  [ -n "${UDID:-}" ] && ( xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID" ) >/dev/null 2>&1 </dev/null &
else
  wait $tests || status=$?
fi
sleep 1; kill $follower 2>/dev/null

if [ $status -ne 0 ]; then
  echo "Failed with $status (124: not done after $limit seconds). Started but not finished:"
  sed -nE 's/.*◇ (Test [^ ]+) started.*/\1/p' "$log" | sort -u | while read -r name; do
    grep -qF -e "✔ $name" -e "✘ $name" -e "➜ $name" "$log" || echo "  $name"
  done
  echo "The last lines:"; tail -40 "$log"
  [ -f "$log.stuck" ] && grep -vE "^ *$" "$log.stuck" | cut -c1-180 | head -500
fi
exit $status
