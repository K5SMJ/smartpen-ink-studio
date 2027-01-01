# Device compatibility

| Device | Transport | Status |
| --- | --- | --- |
| Neo N2 / NWP-F110 | Bluetooth Classic RFCOMM (V1) | Primary; working in the research app, firmware 1.05 |
| Neo N2 / NWP-F110 | USB mass storage | Optional import; storage can dismount, cause unknown |
| Other smartpens | Various | Not supported yet |

Verified on the F110 with the research app: live capture, page recognition, stored-writing import and
automatic power-on. Hardware checks for SmartPen Ink Studio are listed in [status](../status.md).

## F110 storage behavior

Normal for this pen: it stores writing only while disconnected; connecting and syncing clears that
storage; while connected it streams writing to the application instead of storing it. The app sends no
delete command. The Mac archive is therefore the only durable copy.
