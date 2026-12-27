#!/bin/bash
# Says yes to photos on a CI Mac: presses "Allow All Photos" when the app under test asks. macOS has no command
# for it, but GitHub's Macs let osascript press buttons. Gives up after two minutes. Only for a machine that is
# thrown away afterwards: ci/allow-photos.sh & ci/run-tests.sh ...
SECONDS=0
while [ $SECONDS -lt 120 ]; do
  if osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow All Photos" of window 1' >/dev/null 2>&1; then
    echo "Allowed photos after $SECONDS seconds"
    exit 0
  fi
  sleep 1
done
echo "The app never asked for photos"
