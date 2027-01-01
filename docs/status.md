# Status

Version 0.1.1 (build 48): playback and presentation refinements to the first public release. Pen
communication is unchanged from 0.1.0.

## Verified

- **Neo N2 (NWP-F110)**, firmware 1.05, with the v0.1.0 installer: connection, live writing,
  presentation, stored-writing import, saving and reopening a backup, and page and video export
  (checked by the author).
- Page recognition and following, and the envelope tap.
- Universal installer for arm64 and x86_64, minimum macOS 13. Earlier builds installed from the
  package and ran on Apple Silicon and Intel Macs. Regression checks pass as both architectures.
- Log redaction: regression checks only.

## Not yet verified

- The 0.1.1 installer itself, and full-screen playback and arrow-key speed in it.

- Experimental pens: simulated packets only; **no such pen has been connected**.
- Presentation reconnect, an external display and resizing the Pen Settings sheet.
- macOS 13 itself, the Uninstall command, and interrupted imports.

## Known limitations

- The installer is unsigned and not notarized, so macOS asks the user to approve it.
- The disk image copy of the app can fail to open (seen on an Intel Mac). Use the installer.
- Only Pocket Note and College Note 1 (3/27/601 and 3/27/617) have verified paper geometry.
- The F110 clears stored writing on connect and sync; an interrupted import may not be repeatable.
- USB storage can dismount unexpectedly (cause unknown).
- Settings writes other than the 10-minute shutdown are unverified on hardware.

Earlier detail: [pre-release status](research/PRE-RELEASE-STATUS.md).
