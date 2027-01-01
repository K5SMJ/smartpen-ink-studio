# NISDK3 (vendored)

Neo smartpen SDK 3.0 for iOS and macOS, Copyright NeoLAB Convergence, Inc., GPL-3.0 ([LICENSE](LICENSE)).
Source: https://github.com/NeoSmartpen/iOS-SDK3.0, tag `1.1.5`, commit `a53a01ec43a36f3eaad22d73d31f67672349fc08`.

`Classes/` is copied unchanged except for these edits, each marked `Ink Studio` in the code:

- `PenCommParser`: live dots are no longer passed through `DotFilter`, so live and stored copies of a stroke match.
- `PenCommParser`: the pen-up dot carries the pen-up time.
- `ExtensionUtil`: ink colors are no longer lost to integer division.
- `ResponseStruct`: `PenPasswordStruct` keeps the reset limit; `OffLineStroke.upTime` is public.
- `PenController`: `onPacket`, `onWrite`, `feed` and a public initializer, for archiving raw bytes and for checks.

The app never calls the SDK's deletion, firmware, profile or password-change requests.
