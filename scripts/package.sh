#!/bin/bash
# Builds a release zip. With SIGN_IDENTITY and NOTARY_PROFILE (see docs/release.md)
# the app is also notarized and stapled.
set -euo pipefail
cd "$(dirname "$0")/.."

# Release zips never carry a local development certificate.
CONFIGURATION=release SIGN_IDENTITY="${SIGN_IDENTITY:--}" scripts/build-app.sh
app=".build/SmartPen Ink Studio.app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' AppInfo.plist)"
zip=".build/SmartPen-Ink-Studio-$version-$(uname -m).zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  [[ -n "${SIGN_IDENTITY:-}" ]] || { echo "Notarization needs SIGN_IDENTITY" >&2; exit 1; }
  xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  rm "$zip"
  ditto -c -k --keepParent "$app" "$zip"
else
  echo "Not notarized: for local testing only."
fi
shasum -a 256 "$zip"
