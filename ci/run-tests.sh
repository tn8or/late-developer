#!/bin/bash
# Runs one or more test suites that are already built, and shows where the app is stuck if they don't finish.
# Usage: DESTINATION=... ci/run-tests.sh <seconds> [suite ...]     No suites means all of them.
# With UDID set, the destination is that simulator, which is stopped afterwards.
set -u
limit=$1; shift
destination=${DESTINATION:-id=$UDID}
log=$(mktemp)
only=(); for suite in "$@"; do only+=("-only-testing:LateDeveloperTests/$suite"); done

echo "Testing ${*:-everything}"
xcodebuild test-without-building -project LateDeveloper.xcodeproj -scheme LateDeveloper \
  -destination "$destination" -destination-timeout 120 -derivedDataPath build ${only[@]+"${only[@]}"} >"$log" 2>&1 </dev/null &
tests=$!
# As it happens, so that the times in the log are right.
tail -n +1 -f "$log" > >(grep --line-buffered -E "Test run|✔|✘|↳|➜|^[^[]*error:|\*\* TEST") 2>/dev/null &
follower=$!
disown -a   # or bash reports each one that is killed below

# When every test has been run, the last line says so: "Test run with 94 tests in 18 suites passed after 71 seconds."
verdict() { grep -oE "Test run with [0-9]+ tests?.* (passed|failed) after" "$log" | tail -1; }

look() { exec sample LateDeveloper 1 -mayDie -file "$log.stuck" >/dev/null 2>&1 </dev/null; }

# Measured by the clock: on a busy machine a sleep of 2 seconds can take much longer.
SECONDS=0; done_at=; steps=0; moved_at=0; sampler=
while kill -0 $tests 2>/dev/null && [ $SECONDS -lt "$limit" ]; do
  sleep 2
  [ -z "$done_at" ] && [ -n "$(verdict)" ] && done_at=$SECONDS
  # No test has started or ended for a while, so one of them hangs. See where, while it still does.
  now=$(grep -cE "[◇✔✘] Test" "$log")
  [ "$now" -ne $steps ] && steps=$now && moved_at=$SECONDS
  if [ -z "$sampler$done_at" ] && [ $steps -gt 0 ] && [ $((SECONDS - moved_at)) -ge 45 ]; then
    echo "Nothing has happened for $((SECONDS - moved_at)) seconds. Looking at where the app is."
    look & sampler=$!
  fi
  # The simulator can keep the Mac so busy that xcodebuild never gets to clean up after the tests. The answer
  # is known by then, so don't wait for it.
  [ -n "$done_at" ] && [ $((SECONDS - done_at)) -ge 20 ] && break
done
echo "Stopped waiting after $SECONDS seconds, load $(uptime | sed 's/.*averages*: //')"

# xcodebuild says "SUCCEEDED" at the end, and until then only the tests' own verdict is there.
if grep -q "^\*\* TEST EXECUTE SUCCEEDED" "$log"; then status=0
elif grep -q "^\*\* TEST EXECUTE FAILED" "$log"; then status=1
elif [[ "$(verdict)" == *" passed after" ]]; then status=0; echo "Every test had passed. xcodebuild wasn't done."
elif [ -n "$(verdict)" ] || ! kill -0 $tests 2>/dev/null; then status=1
else
  status=124
  # Busy or waiting? The processor time used so far tells, also when there is no answer from sample.
  ps -Ao pcpu,time,comm -r 2>/dev/null | head -15
  ps -Ao pid,pcpu,time,comm | grep -E "LateDeveloper$"
  [ -n "$sampler" ] || { look & sampler=$!; }
  SECONDS=0
  while kill -0 $sampler 2>/dev/null && [ $SECONDS -lt 150 ]; do sleep 2; done
  kill -9 $sampler 2>/dev/null
fi
# xcodebuild doesn't stop when it is asked nicely.
kill -9 $tests 2>/dev/null
if [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ]; then
  # Nobody else uses this machine. Without its launchd the whole simulator is gone at once, which leaves the
  # Mac free for the next step.
  pkill -9 -x LateDeveloper
  [ -n "${UDID:-}" ] && pkill -9 -x launchd_sim
elif [ -n "${UDID:-}" ]; then
  # On somebody's own Mac, only the simulator that the tests ran in.
  xcrun simctl shutdown "$UDID" 2>/dev/null
fi
kill $follower 2>/dev/null

if [ $status -ne 0 ]; then
  echo "Failed with $status (124: not done after $limit seconds). Started but not finished:"
  sed -nE 's/.*◇ (Test [^ ]+\)) started.*/\1/p' "$log" | sort -u | while read -r name; do
    grep -qF -e "✔ $name" -e "✘ $name" -e "➜ $name" "$log" || echo "  $name"
  done
  echo "The last lines:"; tail -40 "$log"
fi
# Also when the test got going again by itself.
[ -f "$log.stuck" ] && grep -vE "^ *$" "$log.stuck" | cut -c1-180 | head -500
exit $status
