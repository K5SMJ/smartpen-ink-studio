# Phase 05: ink editing, sequencing and export

Implemented. Three layers stay separate:

| Layer | Stored in |
| --- | --- |
| Captured handwriting, never edited | `pages/`, `raw/`, `live/` |
| Notebook edits | `deleted/`, `styles/`, `text/` |
| Export sequences | `sequences/` |

- Strokes are referred to by content, not index, because a later import can insert strokes.
- The page and timeline share one selection (`InkLayer.choose` and `InkLayer.menu`).
- `InkRenderer` draws the preview and every export format.
- Regression checks `inkSequence` and `export` cover segmentation and read back exported video.

Outstanding: hands-on testing and the hardware checklist in [status](../status.md).
