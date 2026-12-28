#!/usr/bin/env bash
# Takes the plain screens for the App Store with a debug build, in English and Danish.
# Each page writes a file when it is ready. On the Mac it holds the number of the window.
#
# Usage: take-apple.sh iphone LateDeveloper.app output-folder simulator
#        take-apple.sh mac LateDeveloper.app output-folder

set -euo pipefail

DEVICE=$1 APP=$2 OUT=$3 UDID=${4:-}
ID=dk.latedeveloper.app
HERE=$(cd "$(dirname "$0")" && pwd)
PHOTOS=$(cd "$HERE/../photos/originals" && pwd)
WORK=$(mktemp -d)

if [ "$DEVICE" = iphone ]; then
  xcrun simctl bootstatus "$UDID" -b
  xcrun simctl install "$UDID" "$APP"
  xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi --wifiBars 3 --cellularBars 4 \
    --batteryState charged --batteryLevel 100
else
  clang -fobjc-arc -framework Cocoa "$HERE/retina.m" -o "$WORK/retina"
  "$WORK/retina" &
  trap 'kill %1 2>/dev/null || true' EXIT
  sleep 6
fi

for language in en da; do
  mkdir -p "$OUT/$language"
  [ $language = da ] && locale=da_DK || locale=en_GB
  for page in 01-found 02-before-and-after 03-trip 04-one-by-one 05-working 06-saved; do
    done=$WORK/$language-$page
    # Every flag has a value: otherwise the Mac takes a later one for a file to open.
    arguments=(-AppleLanguages "($language)" -AppleLocale $locale -sampleStore $page -photos "$PHOTOS" -done "$done")
    if [ "$DEVICE" = iphone ]; then
      xcrun simctl launch --terminate-running-process "$UDID" $ID "${arguments[@]}"
    else
      open -n --stdout "$WORK/app.log" "$APP" --args "${arguments[@]}"
    fi
    for ((second = 0; second < 150; second++)); do [ -e "$done" ] && break; sleep 1; done
    if [ ! -e "$done" ]; then
      echo "::error::$language/$page was never ready"
      cat "$WORK/app.log" 2>/dev/null || true
      exit 1
    fi
    if [ "$DEVICE" = iphone ]; then
      xcrun simctl io "$UDID" screenshot "$OUT/$language/$page.png"
    else
      screencapture -x -o -l "$(cat "$done")" "$OUT/$language/$page.png"
      sips -g pixelWidth -g pixelHeight "$OUT/$language/$page.png" | tail -2
      pkill -x LateDeveloper || true
      sleep 1
    fi
  done
done

# A running simulator slows the Mac so much that the next step may never end.
if [ "$DEVICE" = iphone ]; then xcrun simctl shutdown "$UDID"; fi
