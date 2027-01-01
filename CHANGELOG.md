# Changelog

## 0.1.0 (unreleased)
- Subtle panel toning that follows the darkness setting: darker section headers and toolbar, lighter
  open sections, in the inspector, Playback and Sequencer (build 46).
- Notebooks is the only workspace. The toolbar, on the same row as the window buttons, is the sidebar
  toggle, the pen status (model, battery and warnings, with the pen actions) and **Present**; **Pen
  Settings** opens as a resizable sheet (build 45).
- One pen selector for the F110 and experimental pens in **Connect**, with remembered pens, clean
  switching and reconnection of the last pen after a drop or while presenting (build 44).
- Diagnostic logs no longer contain Bluetooth addresses, raw packet dumps or account names (build 44).
- **Experimental** support for other Neo smartpens over Bluetooth LE, using Neo's SDK 3.0: live
  writing, stored-writing import, battery and settings, with compatibility reporting (build 43).
- Application icon.
- Universal (Intel and Apple Silicon) release build packaged as a disk image (build 36).
- Built-in generic layouts for Pocket Note and College Note 1 pages (build 38).
- The main window follows the pen to the page being written on, and College Note 1 sheets are exactly
  8.5 × 11 in (build 39).
- Optional **Envelope Icon** control while presenting: tap the printed envelope to cycle the pen color,
  thickness or shape (build 40), also changeable from the right-click menu (build 41).
- All app data in one folder, `~/SmartPen Ink Studio`, and an **Uninstall** menu command (build 37).
- Installer package that puts the app in Applications, so no Terminal step should be needed.
- Migrated Neo Legacy Monitor (Build 33) with its history; renamed to Smartpen Inkfolio (build 34).
- First-launch copy of notebooks, backups, preferences and PIN from the research app.
- Remembered PINs kept in a file only the user account can read, so updates never prompt for the
  login password.
- Builds without proprietary files: plain built-in paper, optional local artwork import.
- Versioned, documented archive format with a portable test fixture.
- **Read new writing**: on request, reads only the lines added since a page was last read.
- Shift-click and ⌘-click select several pages in the page list.
- Pages, ink and words share the Mac selection keys, including ⌘A and Esc.
- Smooth wheel and pinch zoom at the pointer, Space-drag to pan, and each notebook reopens at its last page.
- Ink colors: per-notebook swatches applied to selected strokes, words or boxes.
- Shape, thickness and color for the book, a page or selected ink, with 50-step undo and redo.
- The right-hand panel's sections can be collapsed.
- Delete and restore ink without altering the capture; lasso and writing-burst selection.
- Sequencing timeline with named segments made from a selection, trim and the same selection as the page.
- Per-segment in/out brackets, keyboard zoom, ink colors and gaps for deleted ink on the timeline.
- Twirl-down Playback and Sequencer sections; draggable In and Out numbers.
- A zoom bar under the timeline: drag an end to zoom, the middle to move along.
- Show all and Esc deselect every segment; trimmed and excluded writing is easier to see.
- The app reopens on the notebook and page last viewed.
- A segment now runs exactly from bracket to bracket, and other writing is unassigned. New Segment
  makes only one segment, brackets move both ways, and selected ink shows while paused.
- Collapsible sections open and close only from the arrow and title. Restart and Show all removed.
- Half-size swatches: fixed black and red, plus 16 editable ones whose ink follows a color change.
- Timeline shortcuts follow current panel and playhead state rather than the initial window state.
- Sequencer playback and scrubbing retain unassigned and export-excluded notebook ink at reduced
  opacity; export inclusion remains separate.
- Export to SVG, PNG, PDF, MP4 (H.264) and transparent ProRes 4444.
- Live presentation mode: full screen, single page or spread, follows the pen.
- Per-notebook paper size, background, binding and orientation; Clean page became plain paper with
  no binding.
- Simpler everyday use: a contextual Export Page / Pages / Selection button for PNG, PDF, SVG and TXT;
  Export Sequence for MP4 video (ProRes is no longer offered in the window); segments are now called
  sequences; Text moved into the right-hand panel.
- Save Backup and Open Backup use one portable file; folders, pen-file import and USB are in Pen &
  Settings. Deleted ink is previewed before it is restored.
- Single window, menu commands and shortcuts, clearer messages about pen storage.
- Signing and packaging scripts.
- Renamed to SmartPen Ink Studio (build 35); notebooks, backups and preferences are copied on first
  launch.

## Before this repository
Build 33: native macOS notebook interface, Classic F110 capture, offline import, paper-aware
rendering, playback and text recognition.
