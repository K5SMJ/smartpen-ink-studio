# User guide

SmartPen Ink Studio runs on macOS 13 or later. It is verified with the Neo N2 (NWP-F110); other Neo
Bluetooth LE pens are [experimental](devices/README.md).

## Install

The app runs on Intel and Apple Silicon Macs with macOS 13 or later; no developer tools are needed.
It is not notarized by Apple, so only continue if you got the file from a source you trust.

1. Double-click `SmartPen-Ink-Studio-1.0.0-universal.pkg`. macOS blocks it the first time.
   - macOS 15 or later: click **Done**, open **System Settings → Privacy & Security**, and click
     **Open Anyway** near the bottom.
   - macOS 13 or 14: Control-click the file, choose **Open**, then **Open** again.
2. Follow the installer. It asks for an administrator password and puts the app in **Applications**.
3. Open the app and allow Bluetooth access when asked.

A disk image (`.dmg`) is also built, for dragging the app to Applications yourself. An app installed
that way needs its own approval, and on an Intel Mac it then only bounced in the Dock. Use the
installer instead, or if you already have that copy, remove its download flag in Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/SmartPen Ink Studio.app"
```

To update, quit the app and run the newer installer; notebooks and settings are kept.

## Connect

1. Turn the pen on. The first time, pair **NWP-F110** in macOS Bluetooth settings.
2. Click the pen status at the top left (**● Pen disconnected**) and choose **Connect** (⌘K).

If the pen is locked, the app sends the remembered PIN, or tries the factory PIN `0000` once on an
unused try counter, and otherwise asks you. Wrong PINs can reset the pen. **Remember on this Mac**
saves the PIN after the pen accepts it, unencrypted, in a file only your user account can read
(`pen-pins.json` in `~/SmartPen Ink Studio`); **Forget PIN** removes it.

The pen status is red (disconnected), orange (connecting, PIN needed or a warning) or green
(connected, live). When connected it shows the model and battery, for example **● Neo N2 · 80%** or
**Charging**, refreshed every 60 seconds. At 20% and 10% battery and at 80% pen memory use, the
warning is added to the status and spelled out at the top of its menu.

The menu has **Connect** or **Disconnect**, **Choose Pen…**, **Import Stored Writing** and
**Pen Settings…**.

### Choosing and changing pens

**Connect** opens the pen you used last, or your only paired F110. Otherwise it lists your pens. To
change pens, choose **Choose Pen…** from the pen status. One pen is connected at a time, and you are
asked first if switching would interrupt an import. In **Pen Settings**, right-click a pen to forget
it.

The app does not connect when it starts. If a connected pen drops, it retries that pen only, for
about two minutes; while presenting it keeps trying. **Disconnect** stops this.

### Other Neo pens (experimental)

For a Neo pen other than the F110 that uses Bluetooth LE, do not pair it in macOS. Turn the pen on,
click **Connect**, then **Search for Other Neo Pens** and pick it. (With an F110 paired and nothing
else used yet, choose **Choose Pen…** from the pen status.) Writing then appears in your notebooks
as usual. **Import Stored Writing**, which asks the pen to keep its copy, and the pen's settings are
in **Pen Settings**.
These pens have not been tested here, so check that your writing arrived before relying on it, and
please use **Report Compatibility…**. See [device compatibility](devices/README.md). The F110 notes
below about PINs and storage do not apply to them.

## How the pen stores writing

This is normal F110 behavior:

- **Disconnected**, the pen stores what you write.
- **Connecting and syncing clears the pen's stored writing**, so import it when asked.
- **While connected**, writing goes straight to the Mac and is not kept on the pen.

Import with the **Import** button on the prompt (⇧⌘I). Every page is committed to the archive before
the transfer is acknowledged, with an extra copy in `~/SmartPen Ink Studio/Backups/<date>`. Importing again
never duplicates strokes. If a transfer is interrupted, keep the pen near, reconnect and import
again; do not assume the pen still holds everything.

## Notebooks, pages and playback

Notebooks and page thumbnails are on the left, the open book in the middle, display and ink controls
on the right, and playback and zoom below. Panels can be hidden and resized settings are remembered.

- **Single page** or **Two-page spread**, **Show pages below**.
- **Ink**: shape, thickness and color for the book, a page or selected strokes (see below).
- **Play** (⌘↩ or Space) replays in the original timing. **Shorten long pauses** caps pen-up gaps
  only. ← and → slow down or speed up playback, also in full screen. While the Sequencer is paused
  they step frames instead.
- **Play Full Screen** replays the page from the start on the presentation screen, with the
  presentation's layout, turn and background, at the playback speed. Space pauses, Esc finishes.
  Click for **Layout**, **Orientation** and **Background**; only the orientation is remembered
  afterward. ↓ goes back to
  the start and twice quickly to the previous page; ↑ goes to the end and twice to the next page.
- **Fit** (⌘0), **100%** (⌘1), previous and next page (⌘[ and ⌘]). The page and zoom bar stays at
  the bottom when the playback bar above it is hidden; **Play**'s shortcut needs the playback bar.
- **Zoom** the page with the mouse wheel or a trackpad pinch; the spot under the pointer stays put.
  With **Show pages below** on, the wheel scrolls and ⌘-wheel zooms.
- **Move** a zoomed page by scrolling on a trackpad, or hold **Space** and drag.
- Another page or notebook starts again at **Fit**.
- Choosing a notebook returns to the page you last had open in it.
- **Rename** a notebook by double-clicking it (or right-click > Rename), then press Return. A blank
  name restores the original. Names are settings on this Mac and are not part of backups.
- While the pen is connected, writing on another page or notebook turns the view to it.

None of these change the recorded handwriting. The **Playback** section under the page twirls down to
show the controls (⌥⌘B); **Sequencer** twirls down below it (⌥⌘T). Both are remembered.

In the page list, a plain click opens a page. **Use for Text** reads the selected pages with the text
tools.

## Paper

**Paper**, in the right-hand panel, is remembered for each notebook and used for viewing,
presentation and export. It never changes the recorded handwriting.

- **Size**: 8.5 × 11 in, 210 × 297, 148 × 210, 83 × 148, 112 × 185, 140 × 205 or 145 × 210 mm, or
  **Custom**. The supplied notebooks (83 × 148 mm and 8.5 × 11 in) already have theirs ticked; other
  notebooks start at 8.5 × 11 in, so choose yours.
- **Background**: printed layout, plain, lined, grid or dotted.
- **Binding**: spiral, sewn or none.
- **Orientation**: choose the picture that shows where the binding is: left (portrait), or bottom
  or top (landscape).

Ink placement is verified only for the Pocket Note and College Note 1 notebooks. On other paper it
can be slightly offset.

**Get Printable Paper** opens NeoLAB's official Ncode PDFs. Print at **Actual size** (100%), not
"Fit", and test one page first; Ncode needs a suitable laser printer.

## Presenting

Connect the pen, click **Present**, set up the pages, orientation, background, pen color, pen shape
(Round or Calligraphy), thickness and screen, then **Start Presentation**. These are saved as your starting settings; ⇧⌘P starts
straight away with them. Until you choose otherwise, each menu shows and follows the notebook's own
setting. The page fills
the screen at its true proportions with no visible border.

**Orientation** says how you are holding the notebook. Each picture is a page with a line on its
binding side: left or right (portrait), top or bottom (landscape). It affects only the presentation.
Until you choose one, every page is shown upright, as in the main window. Your choice is
remembered for later presentations and full-screen playback, in every notebook, and applies to
whichever page you turn to.

- **Single page**, once you have chosen, assumes the notebook is folded back, with the binding
  staying on that side. When you turn the leaf and write on the back, the view turns half a circle so
  the writing stays upright.
- **Two-page spread** assumes the notebook is open flat; both pages turn together. The binding side
  is where a right-hand (odd) page has it.

- Writing appears as you draw, and the view follows the pen to another page.
- Click to change the settings for this session (only the orientation is remembered; pen color, shape and thickness apply to new
  strokes), **Clear Display** (nothing is deleted), turn pages or **Exit Presentation**. ← and →
  turn pages; Esc exits.
- If the pen disconnects, the app reconnects automatically. Writing the pen stored meanwhile is
  imported immediately.

### Envelope Icon

The envelope printed on a Pocket Note or College Note 1 page can be used as a hands-free control
while presenting. Choose **Envelope Icon** in Presentation Settings before you start, or change it
from the menu while presenting (for that session only; the ticked colors and thicknesses
are chosen in Presentation Settings):

- **Off** (default): the envelope is ordinary paper.
- **Cycle Pen Color** or **Cycle Pen Thickness**: tick the colors or thicknesses to step through.
- **Cycle Pen Shape**: switches between Round and Calligraphy.

Tap the envelope briefly with the pen tip. A large label in the middle of the screen confirms the new setting, which
applies to what you write next. A recognized tap does not appear as ink; longer or moving marks do.
While the icon has a job, taps saved earlier are also hidden from the presentation (not deleted).
The pen must be connected: taps made while it is not are imported later as ordinary dots.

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

While a page has deleted ink, the toolbar shows **N deleted**. Click it to preview that ink, ghosted
in red, before restoring the selected strokes or all of it from the bar above the page; **Done** hides
the preview. This works at any time, including after quitting, and is separate from Undo.

## Sequencing

**Sequencer** is a timeline with a time ruler, sequences and one bar per stroke. Bars take the
ink's color.

- Move the marker by clicking or dragging on the **ruler**, or click any **blank space**. Click a stroke,
  or drag across the timeline, to select; Shift and ⌘ work as above. The selection is the same one as
  on the page, so it can be deleted, restyled or exported from either place.
- Esc moves to the finished page with no stroke or sequence selected.
- Click a section's arrow or title to open or close it.
- **Zoom** the timeline with **+** and **−** (keys or the magnifiers beside **Sequencer**) or a trackpad pinch.
  In the zoom bar under the timeline, drag an end to zoom or the middle to move along.
- Deleted ink leaves a gap, so the rest stays where it was in time. The marker jumps to the new gap.
- A page starts as one sequence. Drag across the timeline (or select ink on the page), then **New
  Sequence** (⌘B) makes one from the first to the last selected stroke. Writing outside every sequence
  is **unassigned**: it has no bar and is not exported with the sequences.
- Scrubbing and playback show all undeleted notebook ink up to the marker, including unassigned
  writing. Unassigned or excluded ink is shown at 45% opacity while Sequencer is open;
  selected ink is shown at full opacity. Closing Sequencer restores normal notebook appearance.
- A sequence runs exactly from one orange **bracket** to the other. Drag a bracket in the sequence row,
  press **I** or **O** at the marker, or drag the In and Out numbers sideways (double-click one to
  type). Moving outward takes in writing, including from a neighbor, which keeps at least one stroke;
  moving inward leaves writing unassigned. Brackets snap to whole strokes. With the marker at the end
  and nothing selected, **I** and **O** use the last stroke.
- While you type in a field, keys go to the field. Press Return or Esc, or click elsewhere, to get the
  shortcuts back.
- The **Sequences** section of the right-hand panel (Ink mode) lists them. Each row has
  include, a name, the duration and **Export Sequence**; **✕** removes a sequence and leaves its
  writing unassigned. The selected row opens to show In and Out. **Clear** moves its brackets out over
  the unassigned writing beside it. The total duration of the included sequences is shown below.
- Sequences affect only this page's animation, never the notebook. The **ⓘ** button lists the keys.

| Action | Keys |
| --- | --- |
| Play / pause | K, or Space (over a zoomed page, Space pans) |
| Step one frame / five, while paused | ← → / Shift-← → |
| Slower / faster, while playing | ← → |
| Previous / next sequence | ↑ ↓ |
| Start / end | Home / End |
| New sequence from selection | ⌘B |
| Include or exclude | ⇧E |
| Set in, set out, clear | I, O, X |
| Zoom timeline in, out, fit | + (or =) − \ |

## Exporting

**Pictures and text.** The toolbar button reads **Export Page**, **Export Pages** or **Export
Selection** (⌘E). It shows a preview and saves a copy.

- Content: the full page, selected ink, the included sequences, pages chosen in the page list or the
  whole notebook; optionally one file per sequence. Sequence names become part of the file names.
- Formats: PNG, PDF, SVG, RTF (a Word-compatible document) and TXT.
- Area: the page, cropped to the ink or custom; aspect ratio and, for PNG, size.
- Background: paper, white, a color or transparent. Selected ink starts cropped and transparent.
- **Searchable text** (PDF) lays the recognized text invisibly over the handwriting, so the PDF looks
  like your writing and can be searched and copied.
- With several pages, PDF, RTF and TXT make one file unless you tick **One file per page**. In a
  combined RTF each notebook page starts on a new page.

Text comes from pages you have read in Text mode, with your corrections; the sheet lists any page not
fully read. Several files go into a folder without replacing anything already there.

**Animation.** Use **Export Sequence** on a row, or **Export All Sequences** when there are several, to
save an MP4 video (H.264, 1920 pixels on the longer side, 30 fps). It follows the playback speed,
**Shorten long pauses** and **Paper** settings.

## Ink shape, thickness and color

In **Ink**, choose **Apply to: Book, Page or Selection**, then pick Round or Calligraphy, a thickness
or a color swatch. Selection overrides Page, which overrides Book, so changing the book leaves custom
pages and strokes as they are.

- To select, use **Ink** mode and click a stroke, double-click a word or drag a box on the finished
  page. The controls switch to **Selection**, and back again when the selection is cleared.
- **Reset** returns the chosen level to the one above: a selection to the page style, a page (and its
  selections) to the book style, and the book to recorded color, round shape and 2.2 pt.
- Black and red, set apart on the left, are fixed. The sixteen swatches to their right can be changed:
  double-click (or right-click) one to open the macOS color wheel. All ink in the notebook that has
  that swatch's color changes with it, as one undo step. Each notebook has its own swatches.
- **⌘Z** and **⇧⌘Z**, or the toolbar arrows, undo and redo the last 50 ink, deletion, sequence, swatch and text correction
  changes, until you quit.

Recorded handwriting is never altered. Sections of the right-hand panel fold away by clicking their
headings.

## Text recognition

The **Ink | Text** switch in the toolbar (⇧⌘T) chooses what you are working with. In **Text** mode the
right-hand panel shows recognized words in place of **Ink** and **Sequences**. Nothing is read until
you click **Read** (this page, a drawn area, chosen pages or the whole book). Select or copy text,
double-click to correct a word, or hide a false detection. **Export Text…** saves it as RTF, TXT or a
searchable PDF. Recognition runs on the Mac and makes mistakes. Switch to **Ink** to select ink.
Playback and the Sequencer apply to ink, so **Text** mode closes them; they return in **Ink** mode,
and opening either one switches back to **Ink**.

After you add writing to a page you have read, **Read new writing** reads only the lines that changed
and leaves other text and corrections alone; adding to a line reads that whole line. **Reread whole
page** is still available. It appears only as a button: new writing is never read automatically.

## Paper artwork (optional)

Without artwork, Pocket Note and College Note 1 pages show the app's own drawing of their layout
(rules, holes and envelope box); other notebooks are plain. If you have your own copy of the Neo Notes
Android package, you can import its ruled backgrounds for personal use:

```sh
python3 scripts/import-paper.py path/to/NeoNotes.xapk
```

## Pen Settings

Choose **Pen Settings…** from the pen status, or press ⌘, to open it over your notebooks; drag its
edge to resize it, and click **Done** or press Esc to close. The pen stays connected and keeps
capturing while it is open.

Connection details, pen settings and the diagnostic log. Choosing a setting writes it to the pen and
is shown only after the pen confirms it. Leave **Notebooks to report** on the default unless a
notebook is missing. The log leaves out Bluetooth addresses, raw packet data and account names, and
never records your PIN; still look through a copy before sharing it. It is kept at
`~/SmartPen Ink Studio/diagnostic.log`.

## Your files

Notebooks and edits are saved automatically. Everything the app saves is in one folder,
`~/SmartPen Ink Studio` in your home folder, which only your user account can open: notebooks, pen
backups, imported paper artwork, your PIN and the log. Exports and **Save Backup…** files go where you
choose. macOS keeps a few files of its own for any app (view settings, window positions, caches, the
Bluetooth permission and an installer receipt); uninstalling removes all but the receipt.

- **File > Save Backup…** (⇧⌘S) writes one `.zip` holding all notebooks, edits and recognized text,
  and each book's line style and paper settings.
- **File > Open Backup…** (⇧⌘O) adds its writing to this Mac. If your edits differ from the backup's,
  you choose which to keep; a safety backup is saved first if you use the backup's.

A backup holds your handwriting, so treat it as private. It does not include imported paper artwork,
your PIN or view settings.

**Pen Settings > Storage** shows the notebooks folder
(`~/SmartPen Ink Studio/Handwriting`) and the backups folder
(`~/SmartPen Ink Studio/Backups`), and **Import Pen Files…** reads `.pen` files from a folder.

## Uninstall

Choose **SmartPen Ink Studio → Uninstall SmartPen Ink Studio…** in the menu bar. It moves the app to
the Trash (or shows it in Finder for you to drag there) and removes its settings, caches and Bluetooth
permission. The `~/SmartPen Ink Studio` folder is kept; delete it yourself if you no longer want your
writing.

## Coming from an earlier version

Builds before 37 kept notebooks in `~/Library/Application Support/SmartPen Ink Studio` and backups in
`~/SmartPen Ink Studio Backups`. Both are copied into `~/SmartPen Ink Studio` on first launch. Once
your notebooks look right you may delete the two old folders.

The app was previously called Smartpen Inkfolio, and before that Neo Legacy Monitor. On first launch
SmartPen Ink Studio copies their notebooks, backups and preferences. The originals are not
changed or removed. Use only the new app afterwards: later writing is not copied between them. Once
you are satisfied you may delete `~/Library/Application Support/Smartpen Inkfolio` and
`~/Inkfolio Backups`, and `~/Library/Application Support/NeoLegacyKit` (it includes the old
unencrypted `pen-pins.json`) and `~/Neo Pen Backups`. macOS asks for Bluetooth permission again. A
PIN saved by Inkfolio is not copied: the factory PIN is tried as before, and any other is asked for.
Earlier builds of this app kept the PIN in the Keychain; that copy is no longer read, so enter the
PIN once more if asked.

## USB (optional)

**Pen Settings > Storage > Import over USB** is off by default. The pen's storage can dismount
unexpectedly; Bluetooth is the primary transport.
