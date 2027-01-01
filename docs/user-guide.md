# User guide

SmartPen Ink Studio runs on macOS 13 or later and currently supports the Neo N2 (NWP-F110).

## Connect

1. Turn the pen on. The first time, pair **NWP-F110** in macOS Bluetooth settings.
2. Click **Connect** (⌘K).

If the pen is locked, the app sends the remembered PIN, or tries the factory PIN `0000` once on an
unused try counter, and otherwise asks you. Wrong PINs can reset the pen. **Remember on this Mac**
saves the PIN in your login Keychain after the pen accepts it; **Forget PIN** removes it.

The dot beside the button is red (disconnected), orange (connecting or PIN needed) or green
(connected, live). The battery icon shows the percentage the pen reports, or **Charging**, refreshed
every 60 seconds. Warnings appear at 20% and 10% battery and at 80% pen memory use.

## How the pen stores writing

This is normal F110 behavior:

- **Disconnected**, the pen stores what you write.
- **Connecting and syncing clears the pen's stored writing**, so import it when asked.
- **While connected**, writing goes straight to the Mac and is not kept on the pen.

Import with the **Import** button on the prompt (⇧⌘I). Every page is committed to the archive before
the transfer is acknowledged, with an extra copy in `~/SmartPen Ink Studio Backups/<date>`. Importing again
never duplicates strokes. If a transfer is interrupted, keep the pen near, reconnect and import
again; do not assume the pen still holds everything.

## Notebooks, pages and playback

Notebooks and page thumbnails are on the left, the open book in the middle, display and ink controls
on the right, and playback and zoom below. Panels can be hidden and resized settings are remembered.

- **Single page** or **Two-page spread**, **Show pages below**, **Clean page** (ink on plain white).
- **Ink**: shape, thickness and color for the book, a page or selected strokes (see below).
- **Play** (⌘↩) replays in the original timing. **Shorten long pauses** caps pen-up gaps only.
- **Fit** (⌘0), **100%** (⌘1), previous and next page (⌘[ and ⌘]). The page and zoom bar stays at
  the bottom when the playback bar above it is hidden; **Play**'s shortcut needs the playback bar.
- **Zoom** the page with the mouse wheel or a trackpad pinch; the spot under the pointer stays put.
  With **Show pages below** on, the wheel scrolls and ⌘-wheel zooms.
- **Move** a zoomed page by scrolling on a trackpad, or hold **Space** and drag.
- Another page or notebook starts again at **Fit**.
- Choosing a notebook returns to the page you last had open in it.

None of these change the recorded handwriting. The **Playback** section under the page twirls down to
show the controls (⌥⌘B); **Sequencer** twirls down below it (⌥⌘T). Both are remembered.

In the page list, a plain click opens a page. **Use for Text** reads the selected pages with the text
tools.

## Selecting

Pages, ink and recognized words are separate selections that use the usual Mac keys:

| Action | Keys |
| --- | --- |
| Select one | Click |
| Select a range | Shift-click |
| Add or remove one | ⌘-click |
| Add a range | ⌘-Shift-click |
| Select all / none | ⌘A / Esc, or click blank space |

⌘A and Esc act on whichever you clicked last: the page list or the page. In the ink, a range follows
writing order; dragging a box (or a **Lasso**, chosen under **Ink**) selects, Shift-drag adds and
⌘-drag adds or removes. Right-click ink for **Select Writing Burst** (writing without a long pause)
or **Select This and Everything Later**, which help with writing on top of other writing.

## Deleting and restoring ink

Select ink on the page or timeline, then press Delete or right-click and choose **Delete Ink**. Deleted
ink is left out of the page, playback, text and exports; the captured handwriting is kept.

While a page has deleted ink, the toolbar shows **N deleted**. Use it (or right-click) to show the
deleted ink in red, restore the selected strokes or restore everything, at any time, including after
quitting. This is separate from Undo.

## Sequencing

**Sequencer** is a timeline with a time ruler, segments and one bar per stroke. Bars take the
ink's color.

- Move the marker by clicking or dragging on the **ruler**, or click any **blank space**. Click a stroke,
  or drag across the timeline, to select; Shift and ⌘ work as above. The selection is the same one as
  on the page, so it can be deleted, restyled or exported from either place.
- Esc moves to the finished page with no stroke or segment selected.
- Click a section's arrow or title to open or close it.
- **Zoom** the timeline with **+** and **−** (keys or the magnifiers beside **Sequencer**) or a trackpad pinch.
  In the zoom bar under the timeline, drag an end to zoom or the middle to move along.
- Deleted ink leaves a gap, so the rest stays where it was in time. The marker jumps to the new gap.
- A page starts as one segment. Drag across the timeline (or select ink on the page), then **New
  Segment** (⌘B) makes one from the first to the last selected stroke. Writing outside every segment
  is **unassigned**: it has no segment bar and is left out of the sequence.
- Scrubbing and playback show all undeleted notebook ink up to the marker, including unassigned
  writing. Unassigned or export-excluded ink is shown at 45% opacity while Sequencer is open;
  selected ink is shown at full opacity. Closing Sequencer restores normal notebook appearance.
- A segment runs exactly from one orange **bracket** to the other. Drag a bracket in the segment row,
  press **I** or **O** at the marker, or drag the In and Out numbers sideways (double-click one to
  type). Moving outward takes in writing, including from a neighbor, which keeps at least one stroke;
  moving inward leaves writing unassigned. Brackets snap to whole strokes. With the marker at the end
  and nothing selected, **I** and **O** use the last stroke.
- While you type in a field, keys go to the field. Press Return or Esc, or click elsewhere, to get the
  shortcuts back.
- The **Segment** section of the right-hand panel, below **Ink**, lists the segments. Each row has
  include-in-export, a name and the duration; **✕** removes a segment and leaves its writing
  unassigned. The selected row opens to show In and Out. **Clear** moves its brackets out over the
  unassigned writing beside it.
- Segments affect only this page's export sequence, never the notebook. Use the export preview to
  check the included sequence; selected ink stays visible while paused.

| Action | Keys |
| --- | --- |
| Play / pause | K, or Space (over a zoomed page, Space pans) |
| Step one frame / five | ← → / Shift-← → |
| Previous / next segment | ↑ ↓ |
| Start / end | Home / End |
| New segment from selection | ⌘B |
| Include or exclude | ⇧E |
| Set in, set out, clear | I, O, X |
| Zoom timeline in, out, fit | + (or =) − \ |

## Exporting

**Export** (⌘E) shows a preview and saves a copy.

- Content: the sequence, the full page, selected ink, selected segments or pages chosen in the page
  list; optionally one file per segment. Segment names become part of the file names.
- Formats: SVG, PNG, PDF, MP4 (H.264) and transparent ProRes 4444.
- Bounds: the page, cropped to the ink or custom; aspect ratio and, for PNG and video, size.
- Background: paper, clean, a color or transparent (MP4 uses white instead).
- Video: frame rate, writing speed, longest pause and holds at the start and end.

Several files go into a folder without replacing anything already there.

## Ink shape, thickness and color

In **Ink**, choose **Apply to: Book, Page or Selection**, then pick Round or Calligraphy, a thickness
or a color swatch. Selection overrides Page, which overrides Book, so changing the book leaves custom
pages and strokes as they are.

- To select, leave **Text** off and click a stroke, double-click a word or drag a box on the finished
  page. The controls switch to **Selection**, and back again when the selection is cleared.
- **Reset** returns the chosen level to the one above: a selection to the page style, a page (and its
  selections) to the book style, and the book to recorded color, round shape and 2.2 pt.
- Black and red, set apart on the left, are fixed. The sixteen swatches to their right can be changed:
  double-click (or right-click) one to open the macOS color wheel. All ink in the notebook that has
  that swatch's color changes with it, as one undo step. Each notebook has its own swatches.
- **⌘Z** and **⇧⌘Z** undo and redo the last 50 ink, deletion, segment, swatch and text correction
  changes, until you quit.

Recorded handwriting is never altered. Sections of the right-hand panel fold away by clicking their
headings.

## Text recognition

**Text** (⇧⌘T) shows recognized words. Nothing is read until you click **Read** (this page, a drawn
area, chosen pages or the whole book). Select, copy or export text, double-click to correct a word,
or hide a false detection. Recognition runs on the Mac and makes mistakes.

After you add writing to a page you have read, **Read new writing** reads only the lines that changed
and leaves other text and corrections alone; adding to a line reads that whole line. **Reread whole
page** is still available. It appears only as a button: new writing is never read automatically.

## Paper artwork (optional)

Pages are drawn as plain paper of the measured size. If you have your own copy of the Neo Notes
Android package, you can import its ruled backgrounds for personal use:

```sh
python3 scripts/import-paper.py path/to/NeoNotes.xapk
```

## Pen & Settings

Connection details, pen settings and the diagnostic log. Choosing a setting writes it to the pen and
is shown only after the pen confirms it. Leave **Notebooks to report** on the default unless a
notebook is missing. The log can contain handwriting packet data: treat copies as private. It is kept
at `~/Library/Application Support/SmartPen Ink Studio/diagnostic.log`.

## Your files

| What | Where |
| --- | --- |
| Handwriting archive | `~/Library/Application Support/SmartPen Ink Studio/Handwriting` |
| Extra pen copies | `~/SmartPen Ink Studio Backups` (read back with **Import Backup Folder…**, ⇧⌘O) |

Back up the archive folder, for example with Time Machine.

## Coming from an earlier version

The app was previously called Smartpen Inkfolio, and before that Neo Legacy Monitor. On first launch
SmartPen Ink Studio copies their notebooks, backups and preferences. The originals are not
changed or removed. Use only the new app afterwards: later writing is not copied between them. Once
you are satisfied you may delete `~/Library/Application Support/Smartpen Inkfolio` and
`~/Inkfolio Backups`, and `~/Library/Application Support/NeoLegacyKit` (it includes the old
unencrypted `pen-pins.json`) and `~/Neo Pen Backups`. macOS asks for Bluetooth permission again. A
PIN saved by Inkfolio is not copied: the factory PIN is tried as before, and any other is asked for.
A locally built app may ask for Keychain access after each rebuild.

## USB (optional)

**Files > USB import** is off by default. The pen's storage can dismount unexpectedly; Bluetooth is
the primary transport.
