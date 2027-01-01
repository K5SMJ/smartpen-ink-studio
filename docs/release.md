# Building and releasing

## Build from a fresh clone

Requires macOS 13+ and Swift 5.9+ (Xcode or Command Line Tools). There are no external packages and
no proprietary files.

```sh
scripts/check.sh      # regression checks (also: swift test, with full Xcode)
scripts/build-app.sh  # .build/SmartPen Ink Studio.app, signed for this Mac
open ".build/SmartPen Ink Studio.app"
```

An ad hoc signature changes with every build, so macOS asks again for access to the saved pen PIN.
To avoid that, create a certificate named `Ink Studio Dev` once (Keychain Access → Certificate
Assistant → Create a Certificate: Self Signed Root, Code Signing); `build-app.sh` then uses it.

## Package

```sh
scripts/package.sh    # release zip for this Mac's architecture; not notarized
```

For distribution you need an Apple Developer Program membership, a **Developer ID Application**
certificate and a stored notary profile (`xcrun notarytool store-credentials`, part of Xcode):

```sh
SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" NOTARY_PROFILE=ink-studio scripts/package.sh
```

The signed path has not been run: this project has no signing identity yet. A universal
(arm64 + x86_64) build is not set up.

## Before a release

See the release blockers in [status.md](status.md). Set `CFBundleShortVersionString` and
`CFBundleVersion` in `AppInfo.plist`, update `CHANGELOG.md`, run the checks from a fresh clone and
complete the hardware checklist.
