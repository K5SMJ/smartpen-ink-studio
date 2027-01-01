# SmartPen Ink Studio

**Capture. Organize. Replay.**

An open-source, local-first macOS application for capturing, organizing, replaying and exporting handwritten notebooks from digital smartpens.

## Status

Developer preview, version 0.1.0, for macOS 13+ on Intel and Apple Silicon, with the Neo N2
(NWP-F110) over Bluetooth Classic. Other Neo pens with Bluetooth LE are
[experimental](docs/devices/README.md). There is no public download yet. See
[status and release blockers](docs/status.md).

## Features

- Live handwriting capture and stored handwriting import.
- Notebook and page identification, paper-aware rendering and per-notebook ink appearance.
- Chronological stroke playback and on-device text recognition.
- Non-destructive ink deletion, a sequencing timeline, and SVG, PNG, PDF, TXT and MP4 export.
- Local archive, backups and duplicate detection.
- Accessible device settings and diagnostic logs.

USB import is optional. Windows and browser viewing are future work.

## Getting started

To install the packaged app, see [Install](docs/user-guide.md#install). To build from source:

```sh
scripts/build-app.sh
open ".build/SmartPen Ink Studio.app"
```

`scripts/package.sh` builds the universal installer and disk image in `dist/`.

Read the [user guide](docs/user-guide.md). Developers: [architecture](docs/architecture/README.md),
[archive format](docs/archive-format.md), [building and releasing](docs/release.md),
[device compatibility](docs/devices/README.md), [roadmap](ROADMAP.md).

## Privacy and data safety

Handwriting and text recognition stay on your Mac; there is no cloud or mobile dependency. The F110
clears its stored writing when it connects and syncs, which is normal for this pen, so the Mac's
archive is the copy that counts. Back it up.

## License and provenance

GPL-3.0; see [LICENSE](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md). The application grew out of the [NeoSmartpenMac fork](https://github.com/K5SMJ/NeoSmartpenMac). Proprietary notebook artwork and paper definitions must not be redistributed without appropriate rights.

SmartPen Ink Studio is an independent project, not affiliated with NeoLAB.
