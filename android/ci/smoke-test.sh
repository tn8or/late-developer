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

# A full battery counts as charging as soon as the charger is in. With a lower level Android first
# waits to see it rise, for up to a quarter of an hour, and a pretend battery never does.
look() {
  sleep 6
  echo "== $1: jobscheduler=$(adb shell cmd jobscheduler get-battery-charging) unplugged=$(adb shell cmd deviceidle get charging)"
}
adb install -r "$APK"
adb logcat -c
look boot
adb shell dumpsys battery unplug; look "dumpsys unplug"
adb shell dumpsys battery reset; look "dumpsys reset"
adb shell dumpsys battery unplug; look "dumpsys unplug"
adb shell dumpsys battery set -f ac 1; look "dumpsys ac 1 forced"
adb shell dumpsys battery set -f status 2; look "dumpsys status 2 forced"
adb shell dumpsys battery set -f usb 1; look "dumpsys usb 1 forced"
adb shell dumpsys battery reset; look "dumpsys reset"
adb emu power ac off; adb emu power status discharging; look "emu off"
adb emu power ac on; adb emu power status charging; look "emu on"
adb emu power ac off; adb emu power status discharging; look "emu off"
adb emu power status full; adb emu power ac on; look "emu full"
adb emu power ac off; adb emu power status discharging; adb emu power capacity 60; look "emu off 60"
adb emu power ac on; adb emu power status charging; look "emu on 60"
adb emu power capacity 61; look "emu on 61"
adb shell dumpsys jobscheduler | grep -i -A6 'BatteryController\|Not low\|charging:' | head -40
adb shell dumpsys batterystats | grep -iE 'plug=|status=' | tail -30
exit 1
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
wait_for 240 "a killed run is marked, with Android's reason, and followed by a new one" \
  '[.[] | select(.source == "charging")] | length == 3 and .[1].outcome == "killed" and .[1].detail != null and .[2].outcome == "running"'

entries | tee "$OUT/log.json"
adb shell dumpsys battery reset
