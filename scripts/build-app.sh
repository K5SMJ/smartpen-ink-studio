#!/bin/bash
set -euo pipefail

# CONFIGURATION=release for distribution. SIGN_IDENTITY="Developer ID Application: …"
# signs with the hardened runtime; without it the app is signed ad hoc for this Mac.
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
identity="${SIGN_IDENTITY:--}"
swift build -c "$configuration" --product smartpen-inkfolio
binary="$(swift build -c "$configuration" --show-bin-path)/smartpen-inkfolio"
app=".build/Smartpen Inkfolio.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp AppInfo.plist "$app/Contents/Info.plist"
cp "$binary" "$app/Contents/MacOS/smartpen-inkfolio"
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
if [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --entitlements Inkfolio.entitlements --sign "$identity" "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
