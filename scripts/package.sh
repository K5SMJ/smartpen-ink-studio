#!/bin/bash
# Builds the universal release disk image in dist/. With SIGN_IDENTITY and NOTARY_PROFILE
# (see docs/release.md) the image is also signed, notarized and stapled.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -z "${NOTARY_PROFILE:-}" || -n "${SIGN_IDENTITY:-}" ]] || { echo "Notarization needs SIGN_IDENTITY" >&2; exit 1; }

CONFIGURATION=release ARCHS="arm64 x86_64" scripts/build-app.sh
app=".build/SmartPen Ink Studio.app"
lipo "$app/Contents/MacOS/smartpen-ink-studio" -verify_arch arm64 x86_64
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' AppInfo.plist)"
dmg="dist/SmartPen-Ink-Studio-$version-universal.dmg"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
ditto --noextattr "$app" "$stage/SmartPen Ink Studio.app"
ln -s /Applications "$stage/Applications"
mkdir -p dist
hdiutil create -quiet -ov -volname "SmartPen Ink Studio" -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
else
  # Without notarization a dragged app keeps its download flag and can hang at launch;
  # one placed by the Installer does not, so also build a package.
  pkg="${dmg%.dmg}.pkg"
  mkdir "$stage/root"
  ditto --noextattr "$app" "$stage/root/SmartPen Ink Studio.app"
  pkgbuild --quiet --analyze --root "$stage/root" "$stage/components.plist"
  # Otherwise the Installer may update a stray copy elsewhere instead of the one in Applications.
  plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
  pkgbuild --quiet --root "$stage/root" --component-plist "$stage/components.plist" \
    --identifier com.k5smj.smartpen-ink-studio --version "$version" --install-location /Applications "$pkg"
  shasum -a 256 "$pkg"
  echo "Not notarized: macOS asks the user to approve the installer."
fi
hdiutil verify -quiet "$dmg"
shasum -a 256 "$dmg"
