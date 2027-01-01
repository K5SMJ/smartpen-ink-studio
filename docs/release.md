# Building and releasing

## Build from a fresh clone

Requires macOS 13+ and Swift 5.9+ (Xcode or Command Line Tools). There is nothing to download and there are
no proprietary files; Neo's SDK source is in `Vendor/`. Users of the packaged app need none of these.

```sh
scripts/check.sh      # regression checks (also: swift test, with full Xcode)
scripts/build-app.sh  # .build/SmartPen Ink Studio.app for this Mac, debug, signed ad hoc
open ".build/SmartPen Ink Studio.app"
```

## Package

```sh
scripts/check.sh && ARCH=x86_64 scripts/check.sh   # the second needs Rosetta on Apple Silicon
scripts/package.sh
```

This writes `dist/SmartPen-Ink-Studio-<version>-universal.dmg` with the app and an Applications
shortcut: a release build for arm64 and x86_64, minimum macOS 13, signed ad hoc. The same sources and
toolchain give the same contents, though not a byte-identical image.

When not notarizing it also writes `dist/SmartPen-Ink-Studio-<version>-universal.pkg`, an unsigned
installer for `/Applications`. Give users this one: the installed app should carry no download flag,
so only the installer needs approval. To inspect the result:

```sh
app=".build/SmartPen Ink Studio.app"
lipo -info "$app/Contents/MacOS/smartpen-ink-studio"
codesign --verify --deep --strict "$app"
```

Installation and the Gatekeeper approval are described in the [user guide](user-guide.md#install).

The icon is `Resources/AppIcon.icns` (master: `Resources/AppIcon-1024.png`). It is drawn on a rounded
tile because recent macOS versions put free-form icons on a tile of their own.

The app is GPL-3.0: whoever receives the installer or image must also be offered the matching source.
Publish each release from a tag in the public repository; the license texts are inside the app.

## Developer ID and notarization (optional)

Not required. It removes the first-launch approval and needs an Apple Developer Program membership, a
**Developer ID Application** certificate, Xcode and a stored notary profile
(`xcrun notarytool store-credentials`):

```sh
SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" NOTARY_PROFILE=ink-studio scripts/package.sh
```

This path has not been run: the project has no signing identity.

## Before a release

See the release blockers in [status.md](status.md). Set `CFBundleShortVersionString` and
`CFBundleVersion` in `AppInfo.plist`, update `CHANGELOG.md`, run the checks from a fresh clone and
complete the hardware checklist. Write the notes in `docs/releases/`, replace `@SHA256@` there with
the checksums `scripts/package.sh` prints, and publish them with the installer and disk image.
