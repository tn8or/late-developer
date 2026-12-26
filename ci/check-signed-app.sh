#!/usr/bin/env bash
# Fails unless the signed app is what we mean to upload: a valid signature,
# the right bundle ID, version and build number, and a profile for that app.
#
#   check-signed-app.sh App.ipa dk.latedeveloper.app 0.1.1 105

set -euo pipefail
IPA="$1" BUNDLE_ID="$2" VERSION="$3" BUILD="$4"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

unzip -q "$IPA" -d "$WORK"
APP=$(find "$WORK/Payload" -maxdepth 1 -name '*.app' | head -n 1)
codesign --verify --strict "$APP"
security cms -D -i "$APP/embedded.mobileprovision" > "$WORK/profile.plist"

expect() {
  if [ "$2" != "$3" ]; then
    echo "::error::$1 is '$2', expected '$3'."
    exit 1
  fi
  echo "$1: $2"
}
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Info.plist"; }

expect "Bundle ID" "$(info CFBundleIdentifier)" "$BUNDLE_ID"
expect "Version" "$(info CFBundleShortVersionString)" "$VERSION"
expect "Build" "$(info CFBundleVersion)" "$BUILD"
APP_ID=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$WORK/profile.plist")
expect "Profile" "${APP_ID#*.}" "$BUNDLE_ID"
