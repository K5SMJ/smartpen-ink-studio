# Status

Version 0.1.0 (build 46): first public release. The interface and feature set are frozen.

## Verified

- **Neo N2 (NWP-F110)**, firmware 1.05: connection, live writing, page recognition and following, and
  the envelope tap. Stored-writing import and automatic power-on were verified in the research app
  that preceded this one.
- Universal installer for arm64 and x86_64, minimum macOS 13. Earlier builds installed from the
  package and ran on Apple Silicon and Intel Macs. Regression checks pass as both architectures.
- Backup, export (including video read back) and log redaction: regression checks only.

## Not yet verified

- Experimental pens: simulated packets only; **no such pen has been connected**.
- By hand on this build: stored-writing import, presentation reconnect, an external display, the
  export and backup dialogs, resizing the Pen Settings sheet.
- macOS 13 itself, the Uninstall command, and interrupted imports.

## Known limitations

- The installer is unsigned and not notarized, so macOS asks the user to approve it.
- The disk image copy of the app can fail to open (seen on an Intel Mac). Use the installer.
- Only Pocket Note and College Note 1 (3/27/601 and 3/27/617) have verified paper geometry.
- The F110 clears stored writing on connect and sync; an interrupted import may not be repeatable.
- USB storage can dismount unexpectedly (cause unknown).
- Settings writes other than the 10-minute shutdown are unverified on hardware.

Earlier detail: [pre-release status](research/PRE-RELEASE-STATUS.md).
