# Phase 05 report: ink editing, sequencing and export

Date: 2026-12-31. Version 0.1.0 (build 35), developer preview. Repository private.

## Summary

Notebook ink can now be edited, arranged into timed segments and exported, without altering the
captured strokes. The interface was refined through repeated use and feedback. Development for this
phase is **complete**; export has not been checked by hand, and the hardware and release work carried
over from Phase 04 remains open.

## Delivered

| Area | Result |
| --- | --- |
| Deletion | Delete and restore; lasso and writing-burst selection; capture unchanged |
| Timeline | Selection shared with the page, drag-select, zoom bar, per-segment brackets, ink colors |
| Segments | A segment runs bracket to bracket; other writing is unassigned and shown dimmed |
| Playback | Collapsible Playback and Sequencer sections; draggable In and Out |
| Color | Fixed black and red plus 16 editable swatches; a color change follows the ink, per notebook |
| Export | Contextual Export button for PNG, PDF, SVG and TXT; MP4 per sequence; ProRes kept internally |
| Usability | Segments renamed Sequences; Text in the inspector; deleted-ink preview; storage in Pen & Settings |
| Backup | Save Backup and Open Backup with one portable ZIP; existing edits are not replaced without asking |
| Navigation | Reopens on the notebook and page last viewed |
| Identity | Renamed to SmartPen Ink Studio (build 35), with first-launch copy of existing data |

Edits are stored apart from the captured writing: see [the design notes](PHASE-05-DESIGN.md) and
[archive format](../archive-format.md).

## Faults found in use and fixed

- Timeline shortcuts acted on the window's initial state.
- A segment label ran past its brackets, New Segment created an extra segment, brackets snapped back,
  and selected ink did not show while paused.
- Unassigned writing was hidden on the page.
- Section headers closed from clicks on empty space.

## Verification

| Check | Result |
| --- | --- |
| Regression checks (`scripts/check.sh`), including exported video and backup round trip | Pass |
| Main window and export sheet rendered from a copy of the author's notebooks | Layout as specified |
| Backup, export and video dialogs in the refined interface | Not tested |
| App build (ad hoc signed) | Builds |
| Timeline and layout used by the author | Faults above reported and fixed; latest fixes not all reconfirmed |
| Swatch recoloring on a copy of the author's notebooks | Linked ink follows; black unchanged; undo restores |
| Swatch clicks and color wheel in the window | Not tested |
| Save panels, and exported files in other applications | Not recorded as tested |
| Hardware checklist with the renamed build | Not run |

## Limitations

- Color edits made before swatches were linked to ink are not applied retroactively.
- Two swatches set to the same color change their ink together.
- Undo history lasts until the app quits.
- The pen clears stored writing on connect and sync.

## Carried forward

1. Hand-check export and swatch editing.
2. Run the [hardware checklist](../status.md).
3. Release blockers: rights review, Developer ID signing and notarization, app icon.

Next: Phase 06, device compatibility ([roadmap](../../ROADMAP.md)).
