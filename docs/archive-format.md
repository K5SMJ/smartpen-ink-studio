# Handwriting archive format, version 1

Location on macOS: `~/Library/Application Support/SmartPen Ink Studio/Handwriting`. The folder is
self-contained: copy it to back up or move your handwriting.

```
format.json          {"format":"smartpen-ink-studio-archive","version":1}
raw/<sha256>.bin     original bytes received from the pen, USB or a backup (never rewritten)
live/<sha256>.bin    original live packet streams (never rewritten)
records/<sha256>.json  provenance of each import
pages/<section>-<owner>-<note>-<page>.json   merged, decoded handwriting
text/<section>-<owner>-<note>-<page>.json    recognized text and your corrections
colors/<section>-<owner>-<note>-<page>.json  stroke colors from earlier builds
colors/palette-<section>-<owner>-<note>.json  a notebook's swatches
styles/<section>-<owner>-<note>-<page>.json  page and stroke ink styles
deleted/<section>-<owner>-<note>-<page>.json  strokes deleted from the notebook
sequences/<section>-<owner>-<note>-<page>.json  segments and export settings
```

A reader must refuse a `version` it does not know. Archives made before `format.json` existed are
version 1. The research app's archive has the same layout.

## Page files

```
identity  { section, owner, note, page }
strokes[] { startMilliseconds, endMilliseconds, color (ARGB), points[] }
points[]  { x, y, fractionX, fractionY, pressure (0-255), deltaMilliseconds,
            timestampMilliseconds, cumulativeTimestampMilliseconds }
```

- Coordinates are Ncode dot units: `x + fractionX / 100`, `y + fractionY / 100`.
  Points on paper: `(dot - originDot) * 72 * 56 / 600`.
- Times are Unix milliseconds from the pen's clock. `cumulativeTimestampMilliseconds` is the start
  plus the point deltas. In stored pages the last point of a multi-point stroke takes the pen-up time.
- Stroke boundaries are preserved. Strokes are ordered by start time.
- Importing the same stroke again replaces it; identical strokes within one import are all kept.

## Raw files

A V1 `.pen` page is a sequence of strokes followed by a 64-byte trailer. All integers are little-endian.

| Stroke header (28 bytes) | | Point (8 bytes) | |
| --- | --- | --- | --- |
| 0 | `LN` | 0 | delta, ms |
| 2 | pen-down, u64 ms | 1 | x, u16 |
| 10 | pen-up, u64 ms | 3 | y, u16 |
| 18 | point count, u32 | 5 | fraction x |
| 23 | color, u32 | 6 | fraction y |
| 27 | sum of point bytes mod 256 | 7 | pressure |

| Trailer offset | Field |
| --- | --- |
| 0 | `1.01` |
| 6 | section (high byte) and owner, u32 |
| 10 / 14 | note / page, u32 |
| 22 | stroke count, u32 |
| 26 | size of everything before the trailer, u32 |

If pen-up is earlier than pen-down (the clock was set mid-stroke), the end is rebuilt from the deltas.
Some `raw/` files are ZIP containers as sent by the pen; `records/` links them to the page inside.

`live/` files are repeated `[command u8][length u16][payload]` records of V1 commands
`13`/`16` (pen down/up), `15` (page) and `11` (point).

## Records and text

`records/`: `sha256`, `source`, `byteCount`, `importedAt` (seconds since 2001-01-01 UTC),
`pages`, `containerSHA256`.

`text/`: `strokeCount`, `pointCount`, `readStrokes` (optional; which strokes have been read, as
"start end color pointCount") and `words[]` with `line`, `recognized`,
`correction` (empty string hides a word) and a box `minX…maxY` in dot units.

`styles/`: `{ page, strokes }`. `page` is a style for the whole page and `strokes` maps
`"start end pointCount firstX firstY"` of a stroke to a style. A style has optional `color` (ARGB),
`shape` (`Round` or `Calligraphy`) and `thickness` (points); stroke overrides page, which overrides the
book. `colors/`: a palette file is an array of 18 ARGB integers, the first two the fixed black and red
(earlier builds wrote eight: black, blue, red, then the rest); page files there (stroke to ARGB)
were written by earlier builds and are read when no `styles/` file exists. All are optional.

`deleted/`: an array of `"start end pointCount firstX firstY"` stroke keys. Readers should hide these
strokes; `pages/` still contains them.

`sequences/`: `parts[]` (`start` ms, `name`, `included`, `assigned`; in time order, the first starting
at 0, each lasting until the next; writing in a part with `assigned` false belongs to no segment) and
`output` (export settings). It affects exports only. Earlier builds wrote `inPoint` and `outPoint`
trim times instead of `assigned`; these are converted when read.

Not in the archive: the book's shape, thickness and color, view preferences (macOS user defaults),
and PINs (`pen-pins.json` beside the archive folder).

## Backup file

**Save Backup…** writes a ZIP with one folder:

```
SmartPen Ink Studio Backup/
  Handwriting/   the archive above
  books.json     [{ section, owner, note, style, paper? }] each notebook's ink style and paper settings
```

Imported paper artwork, view preferences and PINs are not included.

## Test fixture

`Tests/Fixtures/synthetic-page.pen` and `.json` (made by `scripts/make-fixture.py`) let another
implementation check its decoder.
