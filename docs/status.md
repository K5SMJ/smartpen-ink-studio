# Status

Version 0.1.0 (build 34), developer preview.

## Verified

- Regression checks and a fresh-clone build.
- Migration from the research app on the author's Mac: pages identical, backups copied, PIN moved
  to the Keychain.
- Smooth wheel and pinch zoom in use on the author's Mac.
- In the research app, on the F110 (firmware 1.05): live capture, page recognition, stored-writing
  import, automatic power-on.

## Not yet verified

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
- Developer ID signing and notarization.
- No app icon.

## Known limitations

- F110 only. Only the Pocket Note and College Note 1 notebooks (3/27/601 and 3/27/617) have paper sizes.
- The pen clears stored writing on connect and sync; an interrupted import may not be repeatable.
- USB storage can dismount unexpectedly (cause unknown).
- Settings writes other than the 10-minute shutdown are unverified on hardware.
