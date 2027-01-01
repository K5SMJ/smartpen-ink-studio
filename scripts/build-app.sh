#!/bin/bash
set -euo pipefail

# CONFIGURATION=release for distribution, ARCHS="arm64 x86_64" for a universal app (default:
# this Mac's). SIGN_IDENTITY="Developer ID Application: …" signs with the hardened runtime;
# without it the app is signed ad hoc.
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-debug}"
identity="${SIGN_IDENTITY:--}"
binaries=()
for arch in ${ARCHS:-$(uname -m)}; do
  target=(-c "$configuration" --triple "$arch-apple-macosx13.0")
  swift build "${target[@]}" --product smartpen-ink-studio
  binaries+=("$(swift build "${target[@]}" --show-bin-path)/smartpen-ink-studio")
done
app=".build/SmartPen Ink Studio.app"
executable="$app/Contents/MacOS/smartpen-ink-studio"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp AppInfo.plist "$app/Contents/Info.plist"
lipo -create "${binaries[@]}" -output "$executable"
# Release symbols and the toolchain's library search path would record this machine's folders.
if [[ "$configuration" == release ]]; then
  strip -S -x "$executable"
  toolchain="$(otool -l "$executable" | awk '$1 == "path" && /\/Library\/Developer\/|Xcode/ { print $2 }' | sort -u)"
  for path in $toolchain; do install_name_tool -delete_rpath "$path" "$executable"; done
fi
cp -R Resources/AppIcon.icns Resources/Icons LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
xattr -cr "$app"
if [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$app"
else
  codesign --force --options runtime --timestamp --entitlements InkStudio.entitlements --sign "$identity" "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
