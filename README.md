<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" alt="SmartPen Ink Studio icon">
</p>

<h1 align="center">SmartPen Ink Studio</h1>

<p align="center"><strong>Write on paper. Keep it, replay it and present it on your Mac.</strong></p>

<p align="center">
  <a href="https://github.com/K5SMJ/smartpen-ink-studio/releases/latest"><strong>Download for Mac</strong></a>
</p>

SmartPen Ink Studio turns the pages you write with a Neo smartpen into notebooks on your Mac. It is
free, open source, and works without an account, a phone or a cloud service. Use it to keep your
notebooks, teach with a live page on the projector, or turn a drawing into an animation.

![Notebook workspace with pages, playback and two named sequences](docs/images/notebook.png)

## What you can do

- **Capture** writing live, or import what the pen stored while you were away from the Mac.
- **Organize** by notebook and page, and find your words with on-device text recognition.
- **Replay** a page stroke by stroke in its original timing, in the window or full screen.
- **Sequence** parts of a page and export them as video.
- **Present** a clean page full screen while you write.
- **Export** PNG, searchable PDF, SVG, Word-compatible and plain text, MP4 and ProRes, and back
  everything up to one file.

Edits never change your captured handwriting.

![Pen Settings with connection, pen options and diagnostic log](docs/images/pen-settings.png)

## Supported pens

| Pen | Status |
| --- | --- |
| Neo N2, model NWP-F110 | **Verified** |
| Neo N2 (NWP-F120, F121), M1, M1+, dimo, A1 | **Experimental** |
| LAMY safari all black ncode, Moleskine smart pen | **Experimental** |
| Neo One and other older Bluetooth Classic pens | Not supported |

**Verified** means used with a real pen. **Experimental** means built on Neo's own software but never
tried with that pen here. If you own one, [tell us how it goes](#help-verify-more-pens).
[Details](docs/devices/README.md).

## Install

You need macOS 13 or later, on an Apple Silicon or Intel Mac.

1. Download `SmartPen-Ink-Studio-1.0.0-universal.pkg` from the
   [latest release](https://github.com/K5SMJ/smartpen-ink-studio/releases/latest).
2. Double-click it. macOS blocks it the first time, because the installer is **not signed or
   notarized by Apple**.
   - macOS 15 or later: click **Done**, open **System Settings → Privacy & Security**, scroll down
     and click **Open Anyway**.
   - macOS 13 or 14: Control-click the file, choose **Open**, then **Open** again.
3. Follow the installer, which asks for your Mac password, then open the app from **Applications**.

Only approve an installer you downloaded from this page. Each release lists a SHA-256 checksum for
those who want to check the file.

## Quick start

1. Turn the pen on. For an NWP-F110, pair it once in **System Settings → Bluetooth**.
2. In the app, allow Bluetooth, click **● Pen disconnected** at the top left and choose **Connect**.
   Experimental pens are not paired: choose **Search for Other Neo Pens**.
3. Write on Ncode paper. The page appears as you write.
4. If you wrote while disconnected, click **Import** when asked.
5. Click **Present** to show the page full screen.

A new pen's PIN is usually `0000`. If yours differs, the app asks; **do not guess**, because repeated
wrong PINs can reset the pen. The [user guide](docs/user-guide.md) covers everything else.

## Paper

Smartpens only work on **Ncode** paper: Neo notebooks, or pages you print yourself from NeoLAB's free
[printable Ncode PDFs](https://neolab.net/en/customer/ncode-pdf). Print at **Actual size** on a laser
printer and test one page first. Pocket Note and College Note 1 line up exactly; on other paper, pick
the size under **Paper** and expect ink to be slightly offset.

## Your writing stays on your Mac

- No account, cloud, tracking or mobile app. Text recognition runs on your Mac.
- Everything is saved in `~/SmartPen Ink Studio` in your home folder.
- **The NWP-F110 clears its stored writing when it connects and syncs.** That is how the pen works,
  so your Mac holds the only copy. Use **File → Save Backup…** regularly.
- If you let the app remember a pen PIN, it is saved unencrypted in that folder, readable only by
  your user account.

## Help verify more pens

Owners of any Neo pen are very welcome. In **Pen Settings**, **Report Compatibility…** opens a short
form with your model filled in, and **Save Diagnostics…** makes a file you can attach. It contains no
PIN, Bluetooth address or handwriting. You can also report a
[bug or an idea](https://github.com/K5SMJ/smartpen-ink-studio/issues/new/choose). GitHub needs a free
account.

## For developers

[Building and releasing](docs/release.md) · [Architecture](docs/architecture/README.md) ·
[Archive format](docs/archive-format.md) · [Contributing](CONTRIBUTING.md) ·
[Roadmap](ROADMAP.md) · [Status](docs/status.md)

## License

[GPL-3.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md), including Neo's SDK and the
projects this one learned from.

SmartPen Ink Studio is an independent project, not affiliated with or endorsed by NeoLAB, LAMY or
Moleskine. Neo smartpen and Ncode are their owners' marks.
