# Architecture

A Swift package with no downloaded dependencies.

| Path | Contents | Portability |
| --- | --- | --- |
| `Sources/InkStudioKit/Core` | page and notebook identity, `.pen` and live decoding, timeline, ink and paper geometry | Foundation and CoreGraphics types only |
| `Sources/InkStudioKit/Devices` | Classic V1 (F110, used by the app), BLE (investigation only), USB | protocol parsing is portable; transports use IOBluetooth, CoreBluetooth, DiskArbitration |
| `Sources/InkStudioKit/Services` | archive, backups, pen PINs, preferences, text recognition | CryptoKit, Vision |
| `Sources/InkStudio` | SwiftUI app | macOS |
| `Sources/InkStudioNeo` | experimental pens: connection, and SDK dots to the app's strokes | macOS |

Pen selection, switching and reconnection rules are in `InkStudioKit/Services/PenSelection.swift`;
the app's connection model routes each pen to its Classic or BLE backend.
| `Vendor/NISDK3` | Neo's SDK 3.0, vendored | CoreBluetooth |
| `Checks/Neo` | simulated packets through the SDK | macOS |
| `Sources/InkStudioDiagnostic` | BLE command-line diagnostic | macOS |

These are folders in `InkStudioKit`, not separate targets; a few Core and Devices types depend on each
other (for example `LegacyError` and page identification). Split them when a second platform needs it.

## Data flow

Pen → `ClassicPenClient` → `InkArchive` (raw bytes committed first, then decoded and merged) → views.
The last chunk of an offline page is acknowledged only after the archive commit succeeds.

A device backend delivers original bytes plus page identity to the archive. The F110 backend's pages are
decoded by the archive; the experimental backend decodes with Neo's SDK and hands over pages together
with the raw packets, which are kept.

A Windows port would replace the Devices transports and Services; a browser viewer would read the
[archive format](../archive-format.md). Neither is supported today.

Names beginning `neoLegacy` in preference keys are kept from the research app so settings carry over.
