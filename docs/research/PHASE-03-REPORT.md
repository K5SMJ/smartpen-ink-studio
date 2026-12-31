# Phase 03 — Retrieval, notebooks and first-run app (agent handoff)

## Status

**Neo Legacy Monitor, Build 33** (experimental SwiftUI app) connects to a Neo N2
(NWP-F110, firmware reported as 1.05) over Bluetooth Classic, captures live
writing, imports stored writing, and shows it on paper-accurate notebook pages
with playback and OCR. Build 33 is compiled and signed; standalone checks pass.
Line style and thickness are saved per notebook.

Feature details and behaviour: [README](NeoSmartpenMac/NeoLegacyKit/README.md).
Earlier findings: [Phase 00](PHASE-00-AUDIT.md), [01](PHASE-01-REPORT.md),
[02](PHASE-02-REPORT.md).

`NeoLegacyKit/` is committed and pushed to `K5SMJ/NeoSmartpenMac`, `master`,
commit `fecfb4b` (Build 31; the battery changes after it are uncommitted). The phase reports live in the workspace root, outside the
repository, so README links to them do not resolve on GitHub.

## Verified and unverified

| Item | State |
| --- | --- |
| Classic connect and PIN authentication | Seen on the pen, including Build 29 |
| Live strokes and page identity | Seen on the pen |
| Offline import | Seen on the pen; 79 strokes recovered on notebook 617/11 with no duplicates |
| Disconnect/data-loss fix (Build 24) | Root cause confirmed from real data; fixed |
| Auto Power | Physically confirmed by the user (Phase 02) |
| Build 30 layout | Offscreen renders only; dragging the log handle untested |
| First-run flow and named import offer (27–28) | Not confirmed end to end on the pen |
| Controlled standalone test (disconnect, write, power off, retrieve, compare with paper) | Not formally documented |
| USB versus Bluetooth comparison | Implemented; no conclusive independent hardware result |
| USB volume disappearing | Cause unknown; USB import is now optional and off by default |
| Shutdown below 10 minutes, other pen setting writes | Not verified |

## Pen behaviour to respect

- **The pen appears to drop stored strokes after a fully acknowledged import.**
  This is inferred from repeat downloads, not documented. The app sends no delete
  command and cannot prevent it with the known V1 protocol.
- While connected, writing appears to be saved only on the Mac (inferred).
- Connecting sets the pen clock. A stroke in progress can end up with pen-up
  earlier than pen-down; its end is rebuilt from the point intervals.
- Battery is the pen's own percentage (above 100 means charging) and memory is
  percent used, as the original Neo Notes app reads them. Readings so far come in
  steps of 10. Warnings: battery 20% and 10%, memory 80%.

## Architecture

- `Sources/NeoLegacyKit`: protocols (Classic, BLE), offline decoding, archive,
  backup, PIN store, paper geometry, rendering, OCR text, cover and book art.
- `Sources/NeoLegacyMonitor`: SwiftUI app. `DiagnosticModel` owns connection and
  import; `HandwritingModel` owns the archive view; `LogSplit` is the resizable
  log layout.
- `Sources/NeoLegacyDiagnostic`: command-line tool, BLE only.

The app is Classic only. The BLE code remains in the library and tool. No external
packages. Vector strokes and timing are kept, so SVG, PNG, MP4 or ProRes export
can be added without changing the archive.

## Data locations

Under `~/Library/Application Support/NeoLegacyKit/`:

- `Handwriting/` — `live`, `raw`, `records`, `pages`, `text`
- `Handwriting-backup-before-build24/`
- `diagnostic.log` — may contain handwriting data
- `pen-pins.json` — owner-readable only, not encrypted

Second copy of imports: `~/Neo Pen Backups/<date>/`.

## Build and check

From `NeoSmartpenMac/NeoLegacyKit` (quit the app first):

```sh
bash scripts/check.sh
bash scripts/build-monitor.sh
codesign --verify --deep --strict ".build/Neo Legacy Monitor.app"
open ".build/Neo Legacy Monitor.app"
```

- Environment: macOS 27.3.1 ARM64, Swift 6.2.4 Command Line Tools; minimum
  target macOS 13. `swift test` needs full Xcode; use `check.sh`.
- Build number: `CFBundleVersion` in `MonitorInfo.plist`.
- The build needs the local Neo Notes 1.44.184 archive for paper definitions.

## Safety rules

- No pen deletion, reset, firmware flashing or calibration. Firmware restoration
  stays blocked: same-version support was never established (Phase 02).
- Do not reuse the legacy Windows or SDK download paths that delete pen data.
- Local only; no cloud service.

## Release blockers

- **Rights:** paper definitions and backgrounds are NeoLAB material. Cover
  drawings imitate NeoLAB patterns. Review both before distributing the app.
- **Licensing:** GPL-3.0. Keep upstream notices. Open Smart Pen's V3 SDK path
  needs Swift 6.4.
- **Signing:** ad-hoc only; no notarization.
- **Other pens:** not supported here. Open Smart Pen lists A1, LAMY safari and
  Moleskine as tested; M1+, N2, R1 and dimo are not.

## Next steps

1. Controlled standalone test, plus a first-run walkthrough with the pen.
2. Decide the base app for multi-pen support (this app or Open Smart Pen).
3. MP4 export of animated ink, then transparent ProRes.
4. Rights review, signing and notarization.
