# Phase 06 final report: handoff for agents

Date: 2027-01-01. Version 0.1.0 (build 42, commit `80bac68`), developer preview, private repository.

Read [AGENTS.md](../../AGENTS.md) first. Current status is [status.md](../status.md). This report
supersedes the build 35 [Phase 06 report](PHASE-06-REPORT.md) and also covers the Phase 07 work
(icon, universal build, installer), which is described in [ROADMAP.md](../../ROADMAP.md).

## State

The author reports a fully working app with the Neo N2 (NWP-F110): live capture, stored-writing
import, notebooks, editing, export and full-screen live presentation.

## Delivered since build 35

| Build | Change |
| --- | --- |
| 36 | App icon; universal (arm64 and x86_64) release build and disk image |
| — | Unsigned `.pkg` installer, which avoids the quarantined-app launch hang |
| 37 | All app data in `~/SmartPen Ink Studio`; **Uninstall** menu command |
| 38 | Generic drawn layouts for Pocket Note and College Note 1 when no artwork is imported |
| 39 | Main window follows the pen; College Note 1 sheet is exactly 8.5 × 11 in |
| 40–42 | **Envelope Icon** presentation control, right-click submenu, large centered confirmation |

## Where things are

| Concern | File |
| --- | --- |
| Bluetooth Classic frames | `Sources/InkStudioKit/Devices/ClassicPenClient.swift` |
| Live packet decoding | `LiveInkDecoder` in `Sources/InkStudioKit/Core/Handwriting.swift` |
| Live capture, page following, tap interception | `receiveLive` in `Sources/InkStudio/HandwritingModel.swift` |
| Presentation, its settings and the envelope actions | `Sources/InkStudio/PresentationView.swift` |
| Envelope boxes, tap rule, cycling | `Sources/InkStudioKit/Core/PaperShortcut.swift` |
| Paper sizes and artwork | `PaperSettings.swift`, `PaperCatalog.swift`, `PaperLibrary.swift`, `PrintedPaper.swift` |
| Archive (raw, live, merged pages) | `Sources/InkStudioKit/Services/InkArchive.swift` |

## Envelope icon

The printed envelope is not a pen button. A tap arrives as ordinary pen-down (`0x16`), page (`0x15`),
dots (`0x11`) and pen-up. Neo's iOS SDK 2.0 sample also compares coordinates with a rectangle.

| Notebook | Box in Neo's definition, points (x, y, width, height) |
| --- | --- |
| 3/27/601 Pocket Note | 235.817, 58.6463, 20.0657, 9.34821 |
| 3/27/617 College Note 1 | 580.16, 79.0597, 20.6984, 12.5714 |

Dot units are points × 600 / 72 / 56. A tap has every dot inside the box widened by 0.5 dot (about
1.2 mm), travels under 0.5 dot and lasts under 600 ms. A pen-down within 250 ms of the last tap is a
bounce. The margin matters: the author's College Note taps often land just below the printed box.

- Active only while a presentation is open and the setting is not **Off** (`live.envelopeTapped`).
- A recognized tap is not drawn or added to a page; its packets are still kept under `raw/`.
- The pen must be connected. Taps stored on the pen import later as ink.
- Settings chosen before presenting are remembered; right-click changes last for that presentation.

Replaying 688 recorded strokes found exactly the 21 deliberate taps. The limits were fitted to that
author's data, so treat them as tested with one user and one pen.

## Invariants

- Never send pen delete, reset, calibration or firmware commands.
- Connecting or syncing can clear the pen's stored writing. Archive durably before changing transfer
  behavior.
- Keep raw packets and recorded strokes unchanged; edits and styles are separate and reversible.
- Do not commit personal writing, logs, Neo artwork or proprietary definition files.
- Only 3/27/601 and 3/27/617 have verified geometry and envelope boxes.

## Working on it

```sh
scripts/check.sh     # 46 checks; no Xcode needed
scripts/package.sh   # universal release app, .pkg and .dmg in dist/
```

- `scripts/build-app.sh` builds **debug** by default, which writes noticeably late on screen. For
  pen testing, open `.build/SmartPen Ink Studio.app` right after `package.sh`, or set
  `CONFIGURATION=release`.
- Quit the running app before opening a new build, and check it is not running from a mounted image.
- Register each new check in `Checks/main.swift` and in `Tests/`.
- For a new build, update `AppInfo.plist`, `CHANGELOG.md` and `status.md`. `plutil` reformats the
  plist, so edit it as text.
- The author's Mac has imported notebook artwork; other Macs show `PrintedPaper` drawings.
- Live captures in `~/SmartPen Ink Studio/Handwriting/live/` are a sequence of: command byte, 16-bit
  little-endian length, payload. They can be replayed through `LiveInkDecoder`.
- Give users the `.pkg`, not the `.dmg`. It installs over an older copy and keeps notebooks.

## Author's preferences

Keep it simple and preserve what works. Reply concisely, use American spelling, and design for people
who will not use Terminal. When asked to investigate feasibility, report before implementing.

## Verification

| Item | Result |
| --- | --- |
| Regression checks, Apple Silicon | 46 pass |
| Universal release package | Builds |
| Installer on an Intel Mac (macOS 26.7.5), earlier build | Works |
| Live writing, page following, envelope tap | Confirmed by the author |
| Debug-build lag fixed in release build 42 | Author: much better |
| Build 42 on the Intel Mac | Author: works as designed, no issues |
| Right-click envelope submenu, printed-paper drawings inside the app | Not explicitly confirmed |
| Reconnect and external display while presenting | Not confirmed |
| Uninstall command, macOS 13, notarization | Not run |

## Open items

1. Hardware checklist and release blockers in [status.md](../status.md), including rights review.
2. Envelope tap with a second user, on both notebooks.
3. Check ink against the physical College Note rules and margin by tracing them.
4. Phase 08 device compatibility and Phase 09 platform evaluation, per the roadmap.
