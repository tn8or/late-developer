#!/usr/bin/env bash
# Takes the store screenshots on a running emulator: the real app, with the demo photos in its library.
# Build first: android/gradlew -p android -PstoreScreenshots :app:assembleRelease :app:assembleReleaseAndroidTest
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

adb install -r "$APKS/release/app-release.apk"
adb install -r "$APKS/androidTest/release/app-release-androidTest.apk"
adb shell rm -rf $FOLDER

# A tidy status bar: ten o'clock and nobody else's icons.
# The emulator sometimes drops the connection when asked for root, so ask until it answers as root.
for try in 1 2 3 4 5; do
  adb root > /dev/null || true
  adb wait-for-device
  if [ "$(adb shell id -u)" = 0 ]; then break; fi
  [ "$try" -lt 5 ]
  sleep 3
done
adb shell settings put global auto_time 0
adb shell date "$(date -u +%m%d)1000$(date -u +%Y).00"
adb shell cmd statusbar send-disable-flag notification-icons
# The clock runs on from ten. Android's demo mode would stop it, but it puts a satellite beside it.
adb shell settings put secure icon_blacklist mobile

for language in en da; do
  adb shell am instrument -w -e screenshots $language -e class $APP.StoreScreenshots \
    $APP.test/androidx.test.runner.AndroidJUnitRunner | tee "$OUT/test.txt"
  adb pull $FOLDER/. "$OUT"
  # "am instrument" passes even when the test doesn't.
  grep -q '^OK (1 test)' "$OUT/test.txt"
done
rm "$OUT/test.txt"
