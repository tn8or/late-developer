#!/usr/bin/env bash
# Fails unless the signed app is what we mean to upload: a valid signature,
# the right bundle ID, version and build number, and a profile for that app.
#
# An .ipa is the iPhone app, a .pkg the Mac app, which must also be sandboxed.
#
#   check-signed-app.sh App.ipa dk.latedeveloper.app 0.1.1 105

set -euo pipefail
IPA="$1" BUNDLE_ID="$2" VERSION="$3" BUILD="$4"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if [[ "$IPA" == *.pkg ]]; then
  pkgutil --check-signature "$IPA"
  pkgutil --expand-full "$IPA" "$WORK/pkg"
  APP=$(find "$WORK/pkg" -name '*.app' -prune | head -n 1)
  INFO="$APP/Contents/Info.plist" PROFILE="$APP/Contents/embedded.provisionprofile" ID_KEY=com.apple.application-identifier
  codesign -d --entitlements - --xml "$APP" > "$WORK/entitlements.plist"
  for key in app-sandbox personal-information.photos-library network.client; do
    /usr/libexec/PlistBuddy -c "Print :com.apple.security.$key" "$WORK/entitlements.plist" | grep -qx true \
      || { echo "::error::The Mac app has lost its entitlement for $key."; exit 1; }
  done
else
  unzip -q "$IPA" -d "$WORK"
  APP=$(find "$WORK/Payload" -maxdepth 1 -name '*.app' | head -n 1)
  INFO="$APP/Info.plist" PROFILE="$APP/embedded.mobileprovision" ID_KEY=application-identifier
fi
codesign --verify --strict "$APP"
security cms -D -i "$PROFILE" > "$WORK/profile.plist"

expect() {
  if [ "$2" != "$3" ]; then
    echo "::error::$1 is '$2', expected '$3'."
    exit 1
  fi
  echo "$1: $2"
}
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO"; }

expect "Bundle ID" "$(info CFBundleIdentifier)" "$BUNDLE_ID"
expect "Version" "$(info CFBundleShortVersionString)" "$VERSION"
expect "Build" "$(info CFBundleVersion)" "$BUILD"
APP_ID=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:$ID_KEY" "$WORK/profile.plist")
expect "Profile" "${APP_ID#*.}" "$BUNDLE_ID"
