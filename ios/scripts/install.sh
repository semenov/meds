#!/bin/zsh
# Builds Таблетки and installs it on the connected iPhone (default: first paired physical one).
# Bakes the server URL and token into the app so it syncs on first launch.
#   scripts/install.sh [device-id]
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -c 'import json,sys; print(json.dumps({"url":"https://meds.semenov.ai","token":open(sys.argv[1]).read().strip()}))' ../server/secrets/token > Meds/ServerDefaults.json

xcodegen generate --quiet
DEVICE=${1:-$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available|connected/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i}' | head -1)}
[[ -n "$DEVICE" ]] || { echo "no paired iPhone found"; exit 1; }

xcodebuild -project Meds.xcodeproj -scheme Meds -configuration Release \
  -destination "id=$DEVICE" -derivedDataPath build -allowProvisioningUpdates -quiet build
xcrun devicectl device install app --device "$DEVICE" build/Build/Products/Release-iphoneos/Meds.app
xcrun devicectl device process launch --device "$DEVICE" com.semenov-ai.meds || true
