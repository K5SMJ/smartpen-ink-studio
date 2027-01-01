# Status

Version 0.1.0 (build 45), developer preview.

## Toolbar (build 45)

The tabs are gone, the toolbar is the window toolbar and **Pen Settings** is a sheet. The checks pass
and the top bar was confirmed on screen with the pen disconnected. **Still to check**: the status with
a pen connected, and resizing and closing the Pen Settings sheet.

## Pen selection (build 44)

One selector in **Connect** serves both backends. Selection, switching, reconnection and log
redaction are covered by simulated checks only. **Retest on the F110**: connect, Disconnect, power the
pen off and on to see it reconnect, present, and import. BLE connection and reconnection have never
run against a pen.

## Experimental pens

Other Bluetooth LE Neo pens are supported through Neo's SDK, checked only with simulated packets:
**no such pen has been connected**. See [device compatibility](devices/README.md).

## Verified

- Universal disk image: arm64 and x86_64, minimum macOS 13, strict signature check. Installed from
  the image, both architectures launch (x86_64 under Rosetta) with an empty home folder and load
  nothing from the development folders. Regression checks pass as both architectures.
- Regression checks and a fresh-clone build.
- Build 37 copies data from the old folders into a private `~/SmartPen Ink Studio`, leaving the
  originals (tested with a temporary home folder). The Uninstall command has not been run.
- Migration from the research app on the author's Mac: pages identical, backups copied, PIN moved
  to the Keychain (since replaced by a private file).
- Smooth wheel and pinch zoom in use on the author's Mac.
- In the research app, on the F110 (firmware 1.05): live capture, page recognition, stored-writing
  import, automatic power-on.

## Not yet verified

macOS 13 itself, and the icon in the Dock and About window.

## Known problem

On an Intel Mac (macOS 26.7.5) the app copied from the disk image hung before launching, even after
**Open Anyway**. It worked after the download flag was removed. Installing from the `.pkg` works on
that Mac and creates `~/SmartPen Ink Studio` there. The author reports that build 42 works on it as
designed, with no issues.

Phase 05 (deletion, sequencing, export) is covered by regression checks, including reading back
exported video, and by scripted in-app tests. The timeline has been used by hand and reported faults
fixed. The later usability refinements (export, backup, Text panel) are built and rendered, but their
dialogs have not been clicked through. Still check Save Backup and Open Backup, Export Sequence, the
export save panels, swatch editing, and exported files in the applications you will use them in. See
the [Phase 05 report](research/PHASE-05-REPORT.md).

The hardware checklist below, with this renamed build:

- [ ] Visual check of the window, menus and shortcuts.
- [ ] First run on a clean Mac account: pair, connect, PIN, Bluetooth permission.
- [ ] Connect and write live; the strokes appear and survive relaunch.
- [ ] Standalone: disconnect, write, reconnect, import; every stroke arrives once.
- [ ] Interrupt an import, reconnect and check what the pen still offers.
- [ ] Pen settings write and read back.

## Release blockers

- Hardware checklist.
- Rights review of the cover art: original drawings that imitate NeoLAB's cover patterns.
- Rights review of the product names and measured paper sizes used for the two notebooks.
- Compatibility reporting opens an issue on this repository, which the public cannot reach while it is
  private.
- Developer ID signing and notarization for a public download without warnings (optional).

## Known limitations

- Verified on hardware: F110 only; other pens are experimental. Only the Pocket Note and College Note 1 notebooks (3/27/601 and 3/27/617) have verified
  paper geometry; other sizes are chosen by hand and ink placement on them is unverified.
- Presentation mode: live drawing, page following and the envelope tap work with the pen; reconnect
  and an external display are not confirmed.
- The pen clears stored writing on connect and sync; an interrupted import may not be repeatable.
- USB storage can dismount unexpectedly (cause unknown).
- Settings writes other than the 10-minute shutdown are unverified on hardware.
