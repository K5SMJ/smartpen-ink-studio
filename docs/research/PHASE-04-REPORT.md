# Phase 04 report: SmartPen Ink Studio

Date: 2026-12-31. Version 0.1.0 (build 34), developer preview. Repository private.

## Summary

The research app is now an independent product with its own identity, repository and archive
documentation, plus a round of interface refinements requested during use. Migration and refinement
are complete enough for daily use. Release preparation is **not** complete: hardware verification,
rights review and signing remain.

## Delivered

**Identity and migration**

- Renamed to Smartpen Inkfolio (`com.k5smj.smartpen-inkfolio`; since renamed SmartPen Ink Studio,
  `com.k5smj.smartpen-ink-studio`), GPL-3.0, history and attribution kept.
- No dependency on the research workspace, external packages or proprietary files.
- First-launch copy of notebooks, backups, preferences and PIN (Keychain); originals left in place.
- Archive format documented and versioned (version 1), with a portable test fixture.
- README, user guide, architecture, device, licensing and release documents; Phase 00–03 reports
  archived here; device messaging states that the F110 clears stored writing on connect and sync.

**Interface**

| Area | Change |
| --- | --- |
| Selection | Pages, ink and words use the same Mac keys, including ⌘A and Esc |
| Ink | Shape, thickness and color for book, page or selection; per-notebook swatches |
| Editing | 50-step undo and redo for ink styles, swatches and text corrections (until quit) |
| Text | Optional reading of new writing only |
| Canvas | Wheel and pinch zoom, trackpad and Space-drag panning, Fit on page change |
| Layout | Collapsible inspector sections; page and zoom bar separate from playback |
| Navigation | Each notebook reopens at its last page |

Recorded strokes are never modified; styles and corrections are stored separately.

## Verification

| Check | Result |
| --- | --- |
| Regression checks, fresh clone | 38 pass |
| App build, fresh clone (ad hoc signed) | Builds |
| Migration on the author's Mac | Pages identical, backups copied, PIN moved |
| Smooth wheel and pinch zoom | Confirmed by the author in use |
| Wheel, pinch, trackpad scroll, click on zoomed content | Simulated events in a test window |
| Space-drag, undo, ink style scopes in the window | Not recorded as tested |
| Hardware checklist with the renamed build | Not run |
| First run on a clean account | Not run |
| Signed and notarized package | Not run (no signing identity) |

Earlier hardware results (live capture, page recognition, stored-writing import, automatic power-on
on firmware 1.05) come from the research app, not this renamed build.

## Against the Phase 04 brief

| Item | Status |
| --- | --- |
| Identity, repository, migration | Done |
| Interface refinement | Done for requests to date; no VoiceOver or accessibility audit |
| Device behaviour and archival messaging | Done |
| Cross-platform readiness | Portable logic in `InkStudioKit`, documented format; no other platform work |
| Resources and release preparation | Partial: see blockers |
| Documentation | Done |
| Phase 05 preparation | Constraints recorded in [phase-05.md](PHASE-05-DESIGN.md) |

## Release blockers

1. Run the hardware checklist in [status.md](../status.md).
2. Rights review of the cover art, which imitates NeoLAB's cover patterns.
3. Rights review of the product names and measured paper sizes.
4. Developer ID signing and notarization.
5. App icon.

## Known limitations and risks

- F110 only; paper sizes for two notebooks (Pocket Note, College Note 1).
- The pen clears stored writing on connect and sync, so an interrupted import may not be repeatable.
- USB storage can dismount unexpectedly (cause unknown).
- Settings writes other than the 10-minute shutdown are unverified on hardware.
- Much of the interface has no automated tests; only its underlying logic does.
- Page thumbnails show custom ink color, not shape or thickness.

## Next

1. Hardware checklist and a clean-account first run.
2. Icon, cover-art decision and signing, if a public release is wanted.
3. Phase 05: in/out points, stroke segmentation, spatial selection and export (SVG, PNG, PDF, then
   MP4 and ProRes 4444), building on the separate playback panel and page selection.
