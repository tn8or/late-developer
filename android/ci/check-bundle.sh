#!/usr/bin/env bash
# Checks what Google Play would otherwise refuse after the upload: the native libraries must fit phones with
# 16 KB memory pages. With "signed" it also checks that the bundle is signed.
#
# Usage: check-bundle.sh app.aab [signed]

set -euo pipefail

BUNDLE=$1
FOLDER=$(mktemp -d)
trap 'rm -rf "$FOLDER"' EXIT

ls -lh "$BUNDLE"
unzip -q "$BUNDLE" 'base/lib/*' -d "$FOLDER"
libraries=$(find "$FOLDER/base/lib" -path "$FOLDER/base/lib/*64*/*.so" | sort)
[ -n "$libraries" ] || { echo "::error::No 64-bit libraries in the bundle"; exit 1; }
for library in $libraries; do
  # The last column of each LOAD line is the alignment.
  smallest=$(readelf -lW "$library" | awk '$1 == "LOAD" { print $NF }' | while read -r align; do echo $((align)); done | sort -n | head -1)
  echo "${library#"$FOLDER"/base/lib/}: $smallest"
  [ "$smallest" -ge 16384 ] || { echo "::error::$(basename "$library") doesn't fit 16 KB pages"; exit 1; }
done

if [ "${2:-}" = signed ]; then
  # Read whole first: with pipefail, a grep that stops early would fail the pipe.
  answer=$(jarsigner -verify "$BUNDLE")
  grep -q "jar verified" <<<"$answer" || { echo "::error::The bundle isn't signed: $answer"; exit 1; }
  echo "Signed"
fi
