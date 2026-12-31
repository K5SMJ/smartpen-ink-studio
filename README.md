# Smartpen Inkfolio

**Capture. Organize. Replay.**

An open-source, local-first macOS application for capturing, organizing, replaying and exporting handwritten notebooks from digital smartpens.

## Status

Developer preview in preparation. The working predecessor, Neo Legacy Monitor (Build 33), supports the Neo N2 (NWP-F110) via Bluetooth Classic. This repository is being prepared for migration of that implementation; it is not yet a buildable application or a downloadable release.

## Features of the working predecessor

- Live handwriting capture and stored handwriting import.
- Notebook and page identification, paper-aware rendering and per-notebook ink appearance.
- Chronological stroke playback and OCR.
- Local archival, backups and duplicate detection.
- Accessible device settings and diagnostic logs.

USB import is optional; the device's storage dismount behavior remains unexplained. Other pen models, Windows, browser viewing and media export are future work.

## Getting started

Source migration and clean-clone build instructions are pending. See [roadmap](ROADMAP.md), [device compatibility](docs/devices/README.md) and [migration checklist](docs/migration.md).

## Privacy and data safety

No cloud or mobile dependency is intended. The F110 appears to remove stored strokes after acknowledged offline transfer, even without explicit deletion. This is not yet documented by the manufacturer. Do not rely on retention on the pen as a backup.

## License and provenance

GPL-3.0; see [LICENSE](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md). The application grew out of the [NeoSmartpenMac fork](https://github.com/K5SMJ/NeoSmartpenMac). Proprietary notebook artwork and paper definitions must not be redistributed without appropriate rights.

Smartpen Inkfolio is an independent project, not affiliated with NeoLAB.
