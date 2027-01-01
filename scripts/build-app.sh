#!/bin/bash
set -euo pipefail

# CONFIGURATION=release for distribution. SIGN_IDENTITY="Developer ID Application: …"
# signs with the hardened runtime. Without it, a local "Ink Studio Dev" code-signing
# certificate is used if present, so Keychain approvals survive rebuilds; else ad hoc.
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
identity="${SIGN_IDENTITY:-}"
local_identity="Ink Studio Dev"
swift build -c "$configuration" --product smartpen-ink-studio
binary="$(swift build -c "$configuration" --show-bin-path)/smartpen-ink-studio"
app=".build/SmartPen Ink Studio.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp AppInfo.plist "$app/Contents/Info.plist"
cp "$binary" "$app/Contents/MacOS/smartpen-ink-studio"
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
if [[ -z "$identity" ]]; then
  identity="-"
  if security find-identity -p codesigning | grep -F "\"$local_identity\"" >/dev/null; then
    identity="$local_identity"
  fi
  codesign --force --sign "$identity" "$app"
elif [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --entitlements InkStudio.entitlements --sign "$identity" "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
