# Phase 06 report: live presentation and paper library

Date: 2026-12-31. Version 0.1.0 (build 35), developer preview. Repository private.

## Summary

The app can now present handwriting full screen as it is written, and each notebook remembers its
paper. Saved pen PINs no longer cause login password prompts. Development for this phase is
**complete**; presentation and paper placement are not fully verified with hardware.

This phase was planned in the roadmap as device compatibility. That work has not started and moves to
a later phase.

## Delivered

| Area | Result |
| --- | --- |
| Presentation | **Present** button and ⇧⌘P; full screen, no controls or borders, page kept in proportion |
| Live writing | Strokes appear as written, the view follows the pen to new pages and reconnects by itself |
| Settings | Saved starting values for pages, orientation, background, pen color, shape, thickness and screen |
| Controls | Right-click menu for this session; Clear Display deletes nothing; arrow keys and Esc |
| Orientation | As Notebook, or one of four binding positions; turns with the page face, single or spread |
| Paper | Per-notebook size, background, binding and orientation for viewing, presentation and export |
| Printing | **Get Printable Paper** link to NeoLAB's Ncode PDFs; none are bundled or generated |
| Color box | Even spacing on a dark gray background |
| PIN storage | A file only the user account can read replaces the Keychain |

Presentation is another view of the same notebooks, not a separate drawing engine. Orientation turns
only the presented page; captured coordinates and normal viewing are unchanged.

## Decision: PIN storage

The app has no Developer ID, so its signature changes with every build and the Keychain asked for
the login password again after each one. A self-signed certificate was tried and reverted: in a test
with a throwaway item, a changed build was still refused. The PIN is now kept unencrypted with owner
only permissions. Other programs running under the same account could read it.

## Verification

| Check | Result |
| --- | --- |
| Regression checks (`scripts/check.sh`), 45 checks | Pass |
| App build on Apple Silicon | Builds |
| Presentation and color box rendered from a copy of the author's notebooks | Layout as specified |
| Orientation rules on pages 10 and 11 | Rendered; presentation GUI accepted by the author |
| PIN without Keychain prompts | Reported working by the author |
| Live drawing, reconnect and external display in presentation | Not confirmed |
| Paper sizes other than Pocket Note and College Note 1 | Not verified |
| Intel (x86_64) debug compile | Builds; not run |
| Second Mac, Intel or Apple Silicon | Not tested |
| Hardware checklist with the renamed build | Not run |

## Limitations

- Single-page presentation assumes the notebook is folded back. A page written with the notebook open
  flat can appear upside down; use the spread or **As Notebook**.
- Presentation imports writing stored on the pen immediately, which clears the pen's copy.
- Handy, Professional and LAMY Digital dimensions are unverified, and ink can be offset on any paper
  without a measured size.
- The build and release package are for Apple Silicon only.

## Carried forward

1. Universal (Intel and Apple Silicon) release build, tested on an Intel Mac with macOS 13 or later.
2. Try presentation with the pen: live drawing, page turns, reconnect and an external display.
3. Hand-check backup, export and swatch editing (from Phase 05).
4. Run the [hardware checklist](../status.md), including first run on a second Mac.
5. Release blockers: rights review, Developer ID signing and notarization, app icon.
