#!/bin/bash
# Builds and runs one or more test suites in the simulator, and shows where the app is stuck if they don't finish.
# Usage: UDID=... ci/run-tests.sh <seconds> [suite ...]     No suites means all of them.
set -u
limit=$1; shift
log=$(mktemp)
only=(); for suite in "$@"; do only+=("-only-testing:LateDeveloperTests/$suite"); done

echo "$(date +%T) Testing ${*:-everything}"
xcodebuild test -project LateDeveloper.xcodeproj -scheme LateDeveloper \
  -destination "id=$UDID" -destination-timeout 120 -derivedDataPath build ${only[@]+"${only[@]}"} >"$log" 2>&1 </dev/null &
tests=$!

# xcodebuild doesn't stop when it is asked nicely, so it is killed when the time is up.
# Measured by the clock: on a busy machine a sleep of 2 seconds can take much longer.
SECONDS=0
while kill -0 $tests 2>/dev/null && [ $SECONDS -lt "$limit" ]; do sleep 2; done
echo "$(date +%T) Stopped waiting after $SECONDS seconds, load $(uptime | sed 's/.*averages*: //')"

status=0
if kill -0 $tests 2>/dev/null; then
  status=124
  # Busy or waiting? The processor time used so far tells, also when there is no answer from sample.
  ps -Ao pcpu,time,comm -r | head -15
  ps -Ao pid,pcpu,time,comm | grep -E "LateDeveloper$"
  # Only the app in this simulator. On a Mac someone uses, their own copy may be open too.
  app="Devices/$UDID/.*/LateDeveloper.app/LateDeveloper"
  sample "$(pgrep -f "$app" | head -1)" 1 -mayDie -file "$log.stuck" >/dev/null 2>&1 </dev/null &
  sampler=$!
  SECONDS=0
  while kill -0 $sampler 2>/dev/null && [ $SECONDS -lt 150 ]; do sleep 2; done
  kill -9 $sampler $tests 2>/dev/null
  pkill -9 -f "$app"
  # A simulator that lost its test run this way answers nothing more until it is restarted.
  ( xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID" ) >/dev/null 2>&1 </dev/null &
else
  wait $tests || status=$?
fi

grep -E "Test run|✔|✘|◇|↳|➜|error:|\*\* TEST" "$log" || tail -40 "$log"
if [ $status -eq 124 ]; then
  echo "$(date +%T) Stuck after $limit seconds. The last lines, and what the app was doing:"
  tail -15 "$log"
  [ -f "$log.stuck" ] && grep -vE "^ *$" "$log.stuck" | cut -c1-180 | head -500
fi
exit $status
