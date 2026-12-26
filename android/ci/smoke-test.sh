#!/usr/bin/env bash
# Runs the debug app on an emulator and checks that Android itself starts, stops and restarts
# the job as the charger comes and goes. An emulator can't show how much time a real phone gives.
#
# Usage: smoke-test.sh app-debug.apk output-folder

set -euo pipefail

APK=$1
OUT=$2
APP=dk.latedeveloper.app
mkdir -p "$OUT"

# The whole log as a JSON list, oldest first.
entries() {
  local raw
  raw=$(adb exec-out run-as $APP find files/wake-log -name '*.json' -exec cat {} +)
  jq -s 'sort_by(.start)' <<<"$raw" || { echo "Not a log: ${raw:0:500}" >&2; return 1; }
}

# Waits until a jq test on the log holds. Usage: wait_for seconds "what" 'jq test'
wait_for() {
  local deadline=$((SECONDS + $1))
  until entries | jq -e "$3" >/dev/null; do
    if [ $SECONDS -ge $deadline ]; then
      echo "::error::Not seen within $1 seconds: $2"
      entries
      adb shell dumpsys battery
      # What Android knows about our jobs, without its settings.
      adb shell dumpsys jobscheduler $APP | sed -n '/^Registered\|^  *Registered\|^[0-9]* registered\|JOB #/,$p' | head -250 || true
      adb logcat -d -s AndroidRuntime:E JobServiceContext:W | tail -50 || true
      exit 1
    fi
    sleep 2
  done
  echo "ok: $2"
}

# The emulator's own battery, because "dumpsys battery" doesn't always reach the job scheduler.
# It stays full: below 90% Android doesn't count the phone as charging until it has seen the
# level rise for a while, and this battery never rises.
plug_in() {
  adb emu power ac on
  adb emu power status charging
  for _ in $(seq 15); do
    [ "$(adb shell cmd jobscheduler get-battery-charging | tr -d '\r')" = true ] && return
    sleep 2
  done
  echo "::error::Android doesn't count the emulator as charging"
  adb shell dumpsys battery
  exit 1
}
unplug() {
  adb emu power ac off
  adb emu power status discharging
  for _ in $(seq 15); do
    [ "$(adb shell cmd jobscheduler get-battery-charging | tr -d '\r')" = false ] && return
    sleep 2
  done
  echo "::error::Android still counts the emulator as charging"
  adb shell dumpsys battery
  exit 1
}

adb install -r "$APK"
adb logcat -c
adb shell wm size 540x1200   # a smaller screen gives a smaller screenshot
adb shell wm density 210
unplug

adb shell am start -W -n $APP/.MainActivity --ez sampleLog true
sleep 5
adb exec-out screencap -p > "$OUT/screenshot.png"
adb shell input keyevent KEYCODE_HOME

test "$(entries | jq '[.[] | select(.source == "charging")] | length')" = 0
echo "ok: nothing runs on battery"

plug_in
wait_for 180 "Android starts the job on power" \
  'any(.[]; .source == "charging" and .outcome == "running" and .startState.onPower)'
wait_for 60 "the graphics chip works with the app in the background" \
  'any(.[]; .gpu.tests > 0 and .gpu.failures == 0)'
wait_for 60 "the run writes heartbeats" 'any(.[]; .activeMillis >= 20000)'

unplug
wait_for 60 "unplugging ends the run" 'any(.[]; .outcome == "unplugged")'

plug_in
wait_for 180 "the next run starts by itself" \
  '[.[] | select(.source == "charging")] | length == 2 and .[1].outcome == "running"'

adb shell run-as $APP kill -9 "$(adb shell pidof $APP)"
sleep 5
adb shell dumpsys jobscheduler $APP | grep 'JOB #.*ChargingJob' ||
  { echo "::error::Android dropped the job when the app was killed"; exit 1; }
echo "ok: Android keeps the job when the app is killed"

# Android puts a killed job back in its queue, but doesn't look at the queue until something else
# happens on the phone. A quiet emulator can go minutes without that, so make it happen. The pause
# lets Android finish stopping the job first: a job put back after the charger returns just waits.
unplug
sleep 10
plug_in
wait_for 120 "a killed run is marked, with Android's reason, and followed by a new one" \
  '[.[] | select(.source == "charging")] | length == 3 and .[1].outcome == "killed" and .[1].detail != null and .[2].outcome == "running"'

entries | tee "$OUT/log.json"
