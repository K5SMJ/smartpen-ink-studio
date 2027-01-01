# Device compatibility

| Device | Transport | Status |
| --- | --- | --- |
| Neo N2 / NWP-F110 | Bluetooth Classic RFCOMM (V1) | Primary; working in the research app, firmware 1.05 |
| Neo N2 / NWP-F110 | USB mass storage | Optional import; storage can dismount, cause unknown |
| Other Neo smartpens with Bluetooth LE, e.g. Neo A1, LAMY safari ncode, Moleskine pen, M1+, dimo | Bluetooth LE (Neo SDK 3.0) | **Experimental**: checked with simulated packets only |
| Other pens that use Bluetooth Classic, e.g. the oldest N2, Neo One | Bluetooth Classic | Not supported |

## BLE models: implemented, not verified

All use one shared code path. There is no per-model code; the app accepts any pen advertising Neo's
BLE service. **None has been physically verified with this app.**

| Model | Listed by Neo's SDK 3.0 | Reported tested by Open Smart Pen | Verified here |
| --- | --- | --- | --- |
| Neo N2 (NWP-F120, F121) | Yes | No | No |
| Neo M1 (NWP-F50) | Yes | No | No |
| Neo M1+ (NWP-F51) | Yes | No | No |
| Neo dimo (NWP-F30) | Yes | No | No |
| LAMY safari all black ncode (NWP-F80) | Yes | Yes | No |
| Neo smartpen A1 | No | Yes | No |
| Moleskine smart pen | No | Yes | No |

References:

| Repository | Commit | Used for |
| --- | --- | --- |
| [NeoSmartpen/iOS-SDK3.0](https://github.com/NeoSmartpen/iOS-SDK3.0) | `a53a01e` | The code this app runs; model list |
| [opensmartpen/opensmartpen](https://github.com/opensmartpen/opensmartpen) | `f7310da` | Tested-pen report, use of that SDK |
| [NeoSmartpen/IOS-SDK2.0](https://github.com/NeoSmartpen/IOS-SDK2.0) | `c595710` | Protocol cross-check |
| [NeoSmartpen/Android-SDK2.0](https://github.com/NeoSmartpen/Android-SDK2.0) | `1aec3a6` | Protocol cross-check |
| [NeoSmartpen/Windows-SDK2.0](https://github.com/NeoSmartpen/Windows-SDK2.0) | `d9a0ea1` | Protocol cross-check |

## Experimental pens

Click **Connect** and then **Search for Other Neo Pens**. The connection, authentication, live writing, stored
writing, battery and settings all come from [Neo's SDK](../../Vendor/NISDK3/README.md), and the
writing goes into the same notebooks, presentation and export as the F110's. Model, firmware and
available settings are read from the pen. Which models the SDK really serves has not been confirmed
here; Open Smart Pen, built on the same SDK, reports the Neo A1, LAMY safari all black ncode and
Moleskine pen as tested. Neo's names above are examples, not a promise.

- Import asks the pen to keep the writing and never asks it to delete. What a given pen does has not
  been verified.
- A PIN is sent only when you type it, never with the last try before a reset. It is not saved.
- Erasing with a pen's eraser mode is ignored.
- Firmware update, PIN change and deletion are not offered.

Classic support stays limited to the F110: the references give no reliable way to tell other Classic
pens apart, and their sync can erase stored writing.

Please report results with **Report Compatibility…** in **Pen & Settings** (GitHub account and access to
the repository needed). **Save Diagnostics…** makes a file with connection events and no PIN, Bluetooth
address or handwriting. The app's diagnostic log likewise replaces Bluetooth addresses, device
identifiers, raw packet dumps and account names.

Verified on the F110 with the research app: live capture, page recognition, stored-writing import and
automatic power-on. Hardware checks for SmartPen Ink Studio are listed in [status](../status.md).

## F110 storage behavior

Normal for this pen: it stores writing only while disconnected; connecting and syncing clears that
storage; while connected it streams writing to the application instead of storing it. The app sends no
delete command. The Mac archive is therefore the only durable copy.
