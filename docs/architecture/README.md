# Architecture

A Swift package with no external dependencies.

| Path | Contents | Portability |
| --- | --- | --- |
| `Sources/InkStudioKit/Core` | page and notebook identity, `.pen` and live decoding, timeline, ink and paper geometry | Foundation and CoreGraphics types only |
| `Sources/InkStudioKit/Devices` | Classic V1 (F110, used by the app), BLE (investigation only), USB | protocol parsing is portable; transports use IOBluetooth, CoreBluetooth, DiskArbitration |
| `Sources/InkStudioKit/Services` | archive, backups, Keychain PINs, preferences, text recognition | CryptoKit, Security, Vision |
| `Sources/InkStudio` | SwiftUI app | macOS |
| `Sources/InkStudioDiagnostic` | BLE command-line diagnostic | macOS |

These are folders in one module, not separate targets; a few Core and Devices types depend on each
other (for example `LegacyError` and page identification). Split them when a second platform needs it.

## Data flow

Pen → `ClassicPenClient` → `InkArchive` (raw bytes committed first, then decoded and merged) → views.
The last chunk of an offline page is acknowledged only after the archive commit succeeds.

A device backend delivers original bytes plus page identity to the archive; the app does not let a
backend write decoded pages directly. There is deliberately no backend protocol yet: add one with the
second pen.

A Windows port would replace the Devices transports and Services; a browser viewer would read the
[archive format](../archive-format.md). Neither is supported today.

Names beginning `neoLegacy` in preference keys are kept from the research app so settings carry over.
