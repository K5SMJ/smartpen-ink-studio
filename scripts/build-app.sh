#!/bin/bash
set -euo pipefail

# CONFIGURATION=release for distribution. SIGN_IDENTITY="Developer ID Application: …"
# signs with the hardened runtime; without it the app is signed ad hoc for this Mac.
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
identity="${SIGN_IDENTITY:--}"
swift build -c "$configuration" --product smartpen-ink-studio
binary="$(swift build -c "$configuration" --show-bin-path)/smartpen-ink-studio"
app=".build/SmartPen Ink Studio.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp AppInfo.plist "$app/Contents/Info.plist"
cp "$binary" "$app/Contents/MacOS/smartpen-ink-studio"
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
if [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --entitlements InkStudio.entitlements --sign "$identity" "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
