#!/bin/bash
# Puts the model that tells how far away things are in the app. Runs in every Xcode build, right after the resources.
#
# It is too large for the repo, so it is fetched once, from one fixed revision, and kept in build/models.
# Another file under the same address fails the build. Licence: LateDeveloper/Licences/DepthAnythingV2-LICENSE.txt
set -euo pipefail

from=https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/cfef6f6f2a70783dedc0bfae40cecbc2052285d3/DepthAnythingV2SmallF16INT8.mlpackage
package="$SRCROOT/build/models/Depth.mlpackage"

fetch() {   # path sha256
  local file="$package/$1"
  if [ -f "$file" ] && echo "$2  $file" | shasum -a 256 -c - >/dev/null 2>&1; then return; fi
  mkdir -p "$(dirname "$file")"
  curl --fail --silent --show-error --location --retry 4 --output "$file.part" "$from/$1"
  if ! echo "$2  $file.part" | shasum -a 256 -c - >/dev/null; then
    echo "error: $1 is not the file we chose"
    exit 1
  fi
  mv "$file.part" "$file"
}

fetch Manifest.json 4b0fe646aab84e5a50d0f75e4ec7c68f0a0552c917856eaeb9b56376f43adcbb
fetch Data/com.apple.CoreML/model.mlmodel 9fa7a0f68615638a8f2d25ba79d323cf3ac70b8fe1f69a3a9c7b43b022a3cacd
fetch Data/com.apple.CoreML/weights/weight.bin a8b775b4f0f1f843d6d7252eb4487ad2ebbcbcf7e35f3ddab3d98f030b9cbeb5

resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$resources"
rm -rf "$resources/Depth.mlmodelc"
xcrun coremlcompiler compile "$package" "$resources"
