# NeoLegacyKit

Experimental native macOS foundation for legacy Neo smartpens. A native
Bluetooth Classic RFCOMM backend supports the F110 V1 handshake, explicit PIN
entry, status, live handwriting archival and V1 offline stroke retrieval.
A separate BLE backend remains in the library and command-line tool for
investigation; the app uses Classic Bluetooth only.

The package requires macOS 13 or later and Swift 5.9 or later. Full Xcode with
Swift Testing support is needed for `swift test`; the independent checks below
also run with the available Command Line Tools. There are no external packages.

```sh
swift build
swift test --disable-xctest
```

With Command Line Tools lacking Swift Testing modules, run the protocol,
decoder and archival checks:

```sh
bash scripts/check.sh
```

## Graphical monitor

Build and launch the native app bundle from this package directory:

```sh
bash scripts/build-monitor.sh
open ".build/Neo Legacy Monitor.app"
```

Quit the app before rebuilding it. The window displays the build number.

### Handwriting text (OCR)

The **Text** button in the top bar shows text read earlier. Nothing is read
until you click **Read**, and it all happens on the Mac with Apple's
recognition. Choose what to read:

- **This page**.
- **Drawn area**: drag a box starting on blank paper; only ink inside is read
  and text elsewhere on the page is left alone.
- **Chosen pages**: tick thumbnails in the page list.
- **All pages in this book** (pages with ink).

For one page, click or drag highlights to select in reading order, Shift/⌘-click
to adjust, or **Select All**, then **Copy** or **Export .txt…**. Chosen pages and
whole books export as one file with a heading per page. Double-click a word to
correct it (edits save as you type; corrected words turn green), or **Hide** a
false detection. Corrections are kept when a page is read again. Recognition
makes mistakes, so check the text before relying on it. Results are saved in the
archive's `text/` folder; strokes and raw data are never modified.

### Bluetooth handwriting workflow (Build 24)

The **Notebooks** tab is a three-panel workspace: notebooks and page
thumbnails on the left, the open book in the centre, and Theme, Display, Paper,
Ink and Page info controls on the right. The bottom bar under the book holds
playback, speed, pause shortening, page navigation and zoom; connection actions
and the **Import** menu (backup folder, archive, optional USB) sit above it.
The top-bar buttons show or hide each side panel and the bottom bar; the bar
also has its own chevron handle.
**Theme darkness** runs from 0 (light) to 100 (near black), switching between
light and dark text at 50. It never tints the paper.

Bluetooth Classic is the default workflow and the **Notebooks** tab guides it
(Build 27). Controls appear only once they are useful:

1. With no notebooks yet, the page area explains how to turn on and pair the pen.
2. **Connect** finds the paired pen and shows a temporary window. If the pen is
   locked, the app sends the saved PIN, or tries the factory PIN `0000` once on
   an unused try counter, then asks you.
3. If the pen holds stored writing, you are shown which notebooks it is in and
   offered **Import** or **Not now** (**Import from Pen** then stays beside the
   Connect button). After importing, the page written most recently opens.
   Otherwise you are invited to start writing: while connected, writing is saved
   only on this Mac, not on the pen.

A dot beside the button shows red (disconnected), orange (connecting or PIN
needed) or green (connected, live). While connected, a battery icon beside it
shows the percentage the pen reports, or **Charging**, without averaging; it
turns orange at 20% and red at 10%. It is refreshed every 60 seconds (the pen
has so far reported steps of 10). A warning banner also appears at 20% and 10%
battery, and once pen memory is 80% used or more. None of these show while
disconnected.
Importing requests a fresh notebook inventory and
downloads each reported notebook only after that inventory completes; it does
not reuse a stale list from a previous connection. An interrupted import retains
verified local copies. Reconnect and use the same action to retry. Repeated
imports deduplicate existing strokes while preserving additions.

Live Bluetooth strokes are archived automatically. The page browser supports
static previews and chronological playback. Raw binaries, coordinates, pressure,
point deltas and stroke timing are retained locally under
`~/Library/Application Support/NeoLegacyKit/Handwriting`.

Connecting sets the pen clock. Writing at that moment can leave a stroke with a
pen-up time earlier than its pen-down; its end is then rebuilt from the recorded
point intervals, for both live and offline copies.

Playback defaults to original timing. Enable **Shorten long pauses** to cap how
long playback waits while the pen was lifted (0–5 seconds; initially 0.5).
Shorter pauses remain unchanged; zero removes all pauses. Timing within each
stroke is preserved, independently of the playback speed. The bar shows the
page's duration before and after. Changing this setting stops playback and
returns to the beginning. These preferences persist; original archived
timestamps are never changed.

**Line style** and **Thickness** are in the right panel.
Choose **Round** or **Calligraphy**, and set the maximum pressure-scaled nib
width from 0.2–8 points. The default Round style at 2.2 points retains the
existing line-width rule. Calligraphy sweeps a fixed 45-degree flat chisel nib:
direction produces wide and narrow marks, while the same recorded-pressure
rule controls nib size and taper. Both styles handle single-point strokes.
Line style and thickness are saved separately for each section/owner/notebook
identity and apply to all its pages. Books initially inherit the earlier shared
values, but changing one book never changes another.
Preferences update static previews and playback immediately, without changing
archived strokes or timing.

The left panel groups recorded pages by section/owner/notebook ID, with a cover
thumbnail and product name for Pocket Note (3/27/601) and College Note 1
(3/27/617). Page thumbnails are arranged as facing pairs; **All** shows the
whole catalog and **With ink** only spreads holding imported handwriting.
Unknown products keep their numeric identity and a neutral placeholder.
Notebook IDs identify products, not separate physical copies of identical paper.

The cover thumbnails are drawings made for this app
([NotebookCoverArt.swift](Sources/NeoLegacyKit/NotebookCoverArt.swift)): the
real covers' patterns, without logos or lettering. The patterns still imitate
NeoLAB's designs, so review that before a public release. The paper definitions
and page backgrounds are still extracted by the bundle script from the locally
preserved Neo Notes 1.44.184 archive. They remain NeoLAB material: do not
publish an app bundle containing them without a rights review.

Full-page previews use the original Neo Notes NPROJ paper definitions, never
the handwriting bounds. The crop area is taken from `crop_margin` for NPROJ
2.31 (Pocket Note) and `crop_area`/`crop_area_common` for legacy 2.2 (College
Note). Coordinates subtract that origin and use the SDK's exact
`600 / 72 / 56` dot-units-per-document-point conversion. Pocket Note is
approximately 83 × 148 mm; College Note 1 is 216 × 280 mm.

**Fit** is the default; **100%** uses one document point per screen point,
and the zoom slider supports 25–400% with scrolling. Physical ruler matching
on a monitor is not guaranteed without display calibration. Ink thickness
scales with zoom. **Paper lines/background** independently toggles the original
grid/ruled background, using odd/even variants where defined. The
**Opacity** slider beside that toggle runs from 0% (invisible) to 100%
(solid), affecting only the paper background—not the ink. It retains its
value while the background is toggled off and across app launches.
**Clean page** shows ink on plain white, hiding the cover, rings, shadow and
printed lines.
The background is not archived into handwriting records. Missing geometry is reported
explicitly rather than inventing a page size.

Choose **Single page** or **Two-page spread**; **Show pages below** adds subsequent
catalog pages/spreads in a lazy scrolling stack. Thumbnails and Previous/Next
include the full embedded catalog, not just imported pages. Unimported pages
show their paper template and are explicitly labeled, never presented as
retrieved blank handwriting. Spread pairing follows conventional even-left,
odd-right pagination, with blank non-numbered leaves at the book boundaries.
The catalog's 64/200 pages supply an approximate position indicator, not an
assertion about the physical thickness or binding of a particular notebook.
Click a page to select it; playback animates only the selected page while other
imported pages remain complete. Display choices persist across launches.

Original framing artwork is generated as SVG by `BookArtwork.swift` at each
notebook's exact paper size. Pocket Note is drawn as a sewn book without rings;
College Note 1 has a 30-ring spiral. Cover colours follow the real products,
without copying the supplied reference photographs or third-party
illustrations. It is decorative only: paper geometry and ink coordinates are
unchanged.

The **Pen & Settings** tab has connection details on the left and settings on
the right, with a full-width diagnostic log below. Drag the handle above the log
to resize it; double-click the handle to fit the details again. The (i) buttons
explain each control.
Settings are shown as radio controls.
Pen selections reflect status readback, not optimistic writes; controls are
disabled during a settings acknowledgment/readback or offline import.
Playback speed is also displayed as radio buttons on the Notebooks tab.
The original Neo Notes application offers shutdown intervals of 10, 20, 40
and 60 minutes; the V1 SDK serializes a two-byte minute value without checking
that list. This does **not** establish that F110 firmware accepts values below
10 minutes, so the monitor retains the documented application choices. Ten-minute
shutdown is physically verified; shorter settings have not been tested.

**USB import (optional)** is disabled by default. Enabling it starts automatic
USB detection and verified file import; the choice persists across launches.
Backup folders can also be imported manually without enabling USB monitoring.
The app sends no delete command, but the pen itself appears to clear stored
strokes after a completed Bluetooth import. Each downloaded page is therefore
saved in the app's archive and also in `~/Neo Pen Backups/<date>`, which
**Files > Import backup folder…** can read back.

For an F110, pair it in macOS Bluetooth settings, turn it on and choose
**Connect**. **Remember PIN** is on by default:
the monitor saves a PIN only after authenticated status, in
`~/Library/Application Support/NeoLegacyKit/pen-pins.json` (readable only by
your account, but not encrypted by Keychain, which would prompt again after
every rebuild), and
submits a PIN automatically at most once per connection: the saved one, or the
factory `0000` only when the pen reports no earlier tries (and never again for
that pen unless it was accepted). Disable the option or choose
**Forget PIN** to stop using it. PIN values are not logged.
Classic uses the cached Serial Port service; if it is unavailable, the app
reports an error instead of assuming a channel. It synchronizes the clock,
applies the selected notebook filter, and requests inventory after
authentication. The filter selection and specific IDs persist between launches.
The new default **Original Neo Notes** uses seven padded owner-wide filters,
requests inventory and selects the app's black fallback tip color. Status is
polled every 60 seconds while connected. It does not automatically change power
settings. **All notebooks** now sends the Android SDK's padded 42-byte Classic
payload. The monitor reports Auto Power, shutdown time, sensitivity and
acceleration when present; acceleration is read-only. The settings radio controls
explicitly write Auto Power, shutdown time, or sensitivity, then request
status after an accepted response. Check the log for rejection, mismatch or
timeout. A timeout requires reconnecting before another setting change.
These writes and the padded filter have not yet been verified on hardware.
The legacy catalog option uses the SDK sample's `note_support_list.plist` plus
its explicit demo entry `section 3, owner 27, note 610`; the sample does not map
product SKU `NDO-DN119` to protocol IDs.
The Classic firmware string is the short version reported by V1. RSSI and GATT
characteristics are unavailable for this transport.

The bundle is ad-hoc signed for local development. Launching it does not start
Bluetooth scanning. The app shows device selection, connection and handshake
state, firmware and raw status where received, and a timestamped log with copy
and save controls, including **Clear Log**. An empty field is not a simulated
reading.
The Classic live diagnostics report V1 page-ID (`15`), dot-data (`11`), and
pen-down/up (`13`/`16`) packets alongside lossless live stroke archival.
Connection, protocol progress and authorization are displayed separately.
The monitor follows the V1 SDK in treating a status response as
authenticated.
The diagnostic log records characteristic properties, notification subscription
requests and confirmations, readiness prerequisites, and Classic page-ID and
pen-down/up payloads as hexadecimal bytes. Pen notifications may contain
handwriting data: treat saved or copied logs as sensitive. The log is also kept in
`~/Library/Application Support/NeoLegacyKit/diagnostic.log` across quits (one
previous file is retained once it passes 5 MB). **Clear Log** clears only the
on-screen copy.

See the [Phase 02 report](../../PHASE-02-REPORT.md) for observed hardware results
and remaining limitations.

## Command-line diagnostic

The CLI remains available for automated use. The first command scans without
connecting; select the identifier explicitly for the second command.

```sh
swift run neo-legacy-diagnostic --scan
swift run neo-legacy-diagnostic --connect <peripheral-uuid>
```

The CLI currently uses BLE only. On connection, the client confirms its
notification subscriptions, writes the SDK's all-notebooks filter and requests an inventory. `--all-notebooks` is
retained for compatibility but is no longer needed. If pen status arrives, the
client also synchronizes the clock and timezone when they differ from the Mac,
using the SDK's settings packet. This can change the pen's clock, notebook
filter and hover setting; behavior on this F110 remains unverified.

The scan runs for 15 seconds; the CLI diagnostic ends after 30 seconds. The
monitor reports a 30-second readiness delay without disconnecting an established
Bluetooth connection. Firmware and status may not be reported by every pen. The status shows
the raw battery and memory-used fields, not free capacity; their units have not
been verified on F110. No connection is selected automatically.

The executable embeds a Bluetooth usage description.

After connection the library discovers available services and characteristics
for their UUID metadata. It subscribes to the SDK's legacy live-data, status,
ready, offline and password notifications, and reads firmware if available.
The ready response follows a `2AB5` request once the legacy live
characteristics and ready-write characteristic have been discovered. The monitor
accepts a manually entered four-digit PIN and, for Classic, automatically sends a
saved or factory PIN as described above. It never logs PINs and
submits at most one automatic PIN per connection. Following the SDK sample's
counters, submission is blocked if at most one attempt remains before reset.
Counter semantics and PIN handling have not been verified on this pen; an
incorrect PIN consumes an attempt and may cause a reset. The CLI never submits
a PIN.

The app and command-line tool show section, owner and notebook IDs, including unknown sections.
An incomplete or timed-out response is not treated as an empty inventory; use
Refresh in the monitor to retry. The SDK's list parser is not used because it
can delete certain pen data. Classic offline transfer uses V1 requests and
checksum-validated chunks, withholding the final chunk acknowledgment until
durable local archival succeeds. There is no deletion,
reset or firmware-update command. Device-side effects of normal protocol
operations remain unverified.

## Attribution and license

Protocol behavior was developed using [NeoSmartpenMac PenLib](../PenLib/),
the [official Windows SDK 2.0](https://github.com/NeoSmartpen/Windows-SDK2.0/tree/d1fb24d34bf6aea711c3d2bbb4c6816da47df42c) and
NeoLAB's [SDK 2.0 revision b745657](https://github.com/NeoSmartpen/IOS-SDK2.0/tree/b745657e59faa11a930329f8189e0b03b9a700be)
as references. PenLib attributes its original code to NeoLAB; retain all upstream
copyright and licensing notices. This package is provided within the repository
under its [GPL-3.0 license](../LICENSE). Review provenance and distribution
obligations before reuse or redistribution.
