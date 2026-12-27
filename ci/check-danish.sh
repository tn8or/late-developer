#!/bin/bash
# Fails if a text in the app has no Danish. Run it after a Debug build: the compiler has then listed every text it saw.
# Texts that only the other platform uses are not in that list, so both CI jobs run this.
set -euo pipefail
catalog=$(mktemp -d)/Localizable.xcstrings
cp LateDeveloper/Localizable.xcstrings "$catalog"
seen=()
while IFS= read -r file; do seen+=(--stringsdata "$file"); done < <(
  find build/Build/Intermediates.noindex/LateDeveloper.build/Debug*/LateDeveloper.build -name '*.stringsdata')
echo "Texts from $((${#seen[@]} / 2)) files"
[ ${#seen[@]} -gt 0 ]
xcrun xcstringstool sync "$catalog" "${seen[@]}"
python3 - "$catalog" <<'PY'
import json, sys

texts = json.load(open(sys.argv[1]))["strings"]
missing = [key for key, text in texts.items()
           if key.strip() and text.get("shouldTranslate", True) and "da" not in text.get("localizations", {})]
unused = [key for key, text in texts.items() if text.get("extractionState") == "stale"]
print(f"{len(texts)} texts. Not used on this platform: {unused}")
for key in missing:
    print(f"error: No Danish in LateDeveloper/Localizable.xcstrings for: {key!r}")
sys.exit(bool(missing))
PY
