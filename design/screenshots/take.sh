#!/usr/bin/env bash
# Takes the store screenshots on a running emulator: the real app, with the demo photos in its library.
# Build first: android/gradlew -p android :app:assembleDebug :app:assembleDebugAndroidTest
#
# Usage: take.sh output-folder

set -euo pipefail

OUT=$1
APKS=$(cd "$(dirname "$0")/../../android/app/build/outputs/apk" && pwd)
APP=dk.latedeveloper.app
FOLDER=/data/local/tmp/screenshots
mkdir -p "$OUT"

# Off the charger, so Android doesn't start a run of its own in the middle.
adb emu power ac off
adb emu power status discharging
adb shell cmd overlay enable com.android.internal.systemui.navbar.gestural || true
adb shell settings put global heads_up_notifications_enabled 0

adb install -r "$APKS/debug/app-debug.apk"
adb install -r "$APKS/androidTest/debug/app-debug-androidTest.apk"
adb shell rm -rf $FOLDER

# A tidy status bar: ten o'clock, full signal and nobody else's icons.
adb root > /dev/null
adb wait-for-device
adb shell settings put global auto_time 0
adb shell date "$(date -u +%m%d)1000$(date -u +%Y).00"
adb shell cmd statusbar send-disable-flag notification-icons
adb shell settings put global sysui_demo_allowed 1
sleep 2
demo() { adb shell am broadcast -a com.android.systemui.demo -p com.android.systemui -e command "$@"; }
demo enter
demo clock -e hhmm 1000
demo battery -e level 100 -e plugged false
demo network -e wifi show -e level 4 -e fully true
demo network -e mobile show -e level 4 -e datatype none -e fully true
demo notifications -e visible false

adb shell am instrument -w -e screenshots 1 -e class $APP.StoreScreenshots \
  $APP.test/androidx.test.runner.AndroidJUnitRunner | tee "$OUT/test.txt"
adb pull $FOLDER/. "$OUT"
# "am instrument" passes even when the test doesn't.
grep -q '^OK (1 test)' "$OUT/test.txt"
rm "$OUT/test.txt"
