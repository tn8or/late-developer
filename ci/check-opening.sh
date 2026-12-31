#!/bin/bash
# Opens two photos with the Mac app the way Finder does: one that starts the app, and one after its window was
# closed. The app itself tells what it shows, in OpenedPhotoCheck.swift. ci/check-opening.sh path/to/LateDeveloper.app
set -euo pipefail
app=$(cd "$1" && pwd)
folder=$(mktemp -d)
log=$folder/app.log
cp LateDeveloperTests/cat.jpg "$folder/first.jpg"
cp LateDeveloperTests/cat.jpg "$folder/second.jpg"

waitFor() {  # a line in the log
  for _ in $(seq 90); do grep -qx "$1" "$log" 2>/dev/null && return; sleep 1; done
  echo "Never came: $1. The app said:"; cat "$log" || true
  exit 1
}

open -n --stdout "$log" -a "$app" "$folder/first.jpg" --args -tellsOpened
waitFor "First photo: developed, policy 0, windows 1"
waitFor "Closed: policy 1, windows 0"
open -a "$app" "$folder/second.jpg"
waitFor "Second photo: developed, policy 0, windows 1"
cat "$log"
pkill -x LateDeveloper || true

cmp LateDeveloperTests/cat.jpg "$folder/first.jpg"
cmp LateDeveloperTests/cat.jpg "$folder/second.jpg"
echo "Both files are as they were"
