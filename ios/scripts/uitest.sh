#!/bin/zsh
# Runs the UI tests on a simulator (demo data, no server) and saves every step's screenshot
# to build/uitest-shots.   scripts/uitest.sh [simulator name]
set -uo pipefail
cd "$(dirname "$0")/.."
SIM=${1:-iPhone 17}
xcodegen generate --quiet
rm -rf build/uitest.xcresult build/uitest-shots
xcodebuild test -project Meds.xcodeproj -scheme Meds -destination "platform=iOS Simulator,name=$SIM" \
  -derivedDataPath build -resultBundlePath build/uitest.xcresult -quiet 2>&1 | grep -vE "^\s*$|IDERunDestination|DVTDeveloperAccount" | tail -40
STATUS=${pipestatus[1]}
mkdir -p build/uitest-shots
xcrun xcresulttool export attachments --path build/uitest.xcresult --output-path build/uitest-shots >/dev/null
# Name the files after the attachment names from the manifest.
python3 - <<'PY'
import json, os
d = "build/uitest-shots"
for test in json.load(open(os.path.join(d, "manifest.json"))):
    for a in test.get("attachments", []):
        src = os.path.join(d, a["exportedFileName"])
        name = a.get("suggestedHumanReadableName", a["exportedFileName"]).split("_")[0]
        if os.path.exists(src):
            os.rename(src, os.path.join(d, name + os.path.splitext(src)[1]))
PY
ls build/uitest-shots
exit $STATUS
