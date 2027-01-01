# Device compatibility

| Device | Transport | Status |
| --- | --- | --- |
| Neo N2 / NWP-F110 | Bluetooth Classic RFCOMM (V1) | Primary; working in the research app, firmware 1.05 |
| Neo N2 / NWP-F110 | USB mass storage | Optional import; storage can dismount, cause unknown |
| Other Neo smartpens with Bluetooth LE, e.g. Neo A1, LAMY safari ncode, Moleskine pen, M1+, dimo | Bluetooth LE (Neo SDK 3.0) | **Experimental**: checked with simulated packets only |
| Other pens that use Bluetooth Classic, e.g. the oldest N2, Neo One | Bluetooth Classic | Not supported |

## Experimental pens

Open **Pen ▸ Other Neo Pens (Experimental)…**. The connection, authentication, live writing, stored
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

Please report results with **Report Compatibility…** in that window (GitHub account and access to the
repository needed). **Save Diagnostics…** makes a file with connection events and no PIN, Bluetooth
address or handwriting.

Verified on the F110 with the research app: live capture, page recognition, stored-writing import and
automatic power-on. Hardware checks for SmartPen Ink Studio are listed in [status](../status.md).

## F110 storage behavior

Normal for this pen: it stores writing only while disconnected; connecting and syncing clears that
storage; while connected it streams writing to the application instead of storing it. The app sends no
delete command. The Mac archive is therefore the only durable copy.
