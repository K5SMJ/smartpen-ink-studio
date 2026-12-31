# Phase 05 preparation: selection and export

Not implemented. Constraints agreed in Phase 04:

- Exports never modify `pages/`, `raw/` or `live/`. Selections and adjustments are saved separately
  (for example `selections/<page>.json`), versioned with the archive.
- Refer to strokes by content (start, end, color, point data), not by index: a later import can
  insert strokes. `InkArchive` already uses this identity to deduplicate.
- Build on `InkPlaybackTimeline` (pause compression, speed) and the playback bar for in/out points.
- Segment automatically by pen-up gaps, with manual splits; select spatially in dot units, as text
  recognition's drawn area does.
- Reuse the page list's multiple selection (Shift-click, ⌘-click, blue outline; `PageSelection` and
  `HandwritingModel.chosenPages`) to choose pages for video and other exports.
- Spatial selection and chosen colors exist (`InkSelection`, `InkPage.colored`); exports should use
  the colored page.
- Render every format from the same geometry (`PaperGeometry`, `InkRendering`): SVG, PNG, PDF first,
  then MP4 and transparent ProRes 4444 with AVFoundation. Crop, ink appearance and background are
  export options.
