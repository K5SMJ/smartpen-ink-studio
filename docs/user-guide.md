# User guide

Smartpen Inkfolio runs on macOS 13 or later and currently supports the Neo N2 (NWP-F110).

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
the transfer is acknowledged, with an extra copy in `~/Inkfolio Backups/<date>`. Importing again
never duplicates strokes. If a transfer is interrupted, keep the pen near, reconnect and import
again; do not assume the pen still holds everything.

## Notebooks, pages and playback

Notebooks and page thumbnails are on the left, the open book in the middle, display and ink controls
on the right, and playback and zoom below. Panels can be hidden and resized settings are remembered.

- **Single page** or **Two-page spread**, **Show pages below**, **Clean page** (ink on plain white).
- **Ink**: shape, thickness and colour for the book, a page or selected strokes (see below).
- **Play** (⌘↩) replays in the original timing. **Shorten long pauses** caps pen-up gaps only.
- **Fit** (⌘0), **100%** (⌘1), previous and next page (⌘[ and ⌘]). The page and zoom bar stays at
  the bottom when the playback bar above it is hidden; **Play**'s shortcut needs the playback bar.
- **Zoom** the page with the mouse wheel or a trackpad pinch; the spot under the pointer stays put.
  With **Show pages below** on, the wheel scrolls and ⌘-wheel zooms.
- **Move** a zoomed page by scrolling on a trackpad, or hold **Space** and drag.
- Another page or notebook starts again at **Fit**.
- Choosing a notebook returns to the page you last had open in it.

None of these change the recorded handwriting.

In the page list, a plain click opens a page. **Use for Text** reads the selected pages with the text
tools.

## Selecting

Pages, ink and recognised words are separate selections that use the usual Mac keys:

| Action | Keys |
| --- | --- |
| Select one | Click |
| Select a range | Shift-click |
| Add or remove one | ⌘-click |
| Add a range | ⌘-Shift-click |
| Select all / none | ⌘A / Esc, or click blank space |

⌘A and Esc act on whichever you clicked last: the page list or the page. In the ink, a range follows
writing order; dragging a box selects, Shift-drag adds and ⌘-drag adds or removes.

## Ink shape, thickness and colour

In **Ink**, choose **Apply to: Book, Page or Selection**, then pick Round or Calligraphy, a thickness
or a colour swatch. Selection overrides Page, which overrides Book, so changing the book leaves custom
pages and strokes as they are.

- To select, leave **Text** off and click a stroke, double-click a word or drag a box on the finished
  page. The controls switch to **Selection**, and back again when the selection is cleared.
- **Reset** returns the chosen level to the one above: a selection to the page style, a page (and its
  selections) to the book style, and the book to recorded colour, round shape and 2.2 pt.
- Double-click a swatch (or right-click it) to change it with the macOS colour wheel. Each notebook has
  its own swatches.
- **⌘Z** and **⇧⌘Z** undo and redo the last 50 ink, swatch and text correction changes, until you quit.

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
at `~/Library/Application Support/Smartpen Inkfolio/diagnostic.log`.

## Your files

| What | Where |
| --- | --- |
| Handwriting archive | `~/Library/Application Support/Smartpen Inkfolio/Handwriting` |
| Extra pen copies | `~/Inkfolio Backups` (read back with **Import Backup Folder…**, ⇧⌘O) |

Back up the archive folder, for example with Time Machine.

## Coming from Neo Legacy Monitor

On first launch Inkfolio copies its notebooks, backups, preferences and PIN. The originals are not
changed or removed. Use only Inkfolio afterwards: later writing is not copied between the two. Once
you are satisfied you may delete `~/Library/Application Support/NeoLegacyKit` (it includes the old
unencrypted `pen-pins.json`) and `~/Neo Pen Backups`. macOS asks for Bluetooth permission again, and
a locally built app may ask for Keychain access after each rebuild.

## USB (optional)

**Files > USB import** is off by default. The pen's storage can dismount unexpectedly; Bluetooth is
the primary transport.
