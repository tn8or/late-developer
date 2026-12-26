#!/bin/bash
# Runs one or more test suites in the simulator, and shows where the app is stuck if they don't finish.
# Usage: UDID=... ci/run-tests.sh <seconds> [suite ...]     No suites means all of them.
set -u
limit=$1; shift
log=$(mktemp)
only=(); for suite in "$@"; do only+=("-only-testing:LateDeveloperTests/$suite"); done

echo "$(date +%T) Testing ${*:-everything}"
xcodebuild test-without-building -project LateDeveloper.xcodeproj -scheme LateDeveloper \
  -destination "id=$UDID" -derivedDataPath build ${only[@]+"${only[@]}"} >"$log" 2>&1 </dev/null &
tests=$!

# xcodebuild doesn't stop when it is asked nicely, so it is killed when the time is up.
waited=0
while kill -0 $tests 2>/dev/null && [ $waited -lt "$limit" ]; do sleep 2; waited=$((waited + 2)); done

status=0
if kill -0 $tests 2>/dev/null; then
  status=124
  sample LateDeveloper 1 -mayDie -file "$log.stuck" >/dev/null 2>&1 </dev/null &
  sampler=$!
  for _ in $(seq 15); do kill -0 $sampler 2>/dev/null || break; sleep 2; done
  kill -9 $sampler $tests 2>/dev/null
  pkill -9 -x LateDeveloper
else
  wait $tests || status=$?
fi

grep -E "Test run|✔|✘|↳|➜|error:|\*\* TEST" "$log" || tail -40 "$log"
if [ $status -eq 124 ]; then
  echo "$(date +%T) Stuck after $limit seconds. The last lines, and what the app was doing:"
  tail -15 "$log"
  [ -f "$log.stuck" ] && grep -vE "^ *$" "$log.stuck" | cut -c1-180 | head -500
fi
exit $status
