# Device compatibility

| Device | Transport | Status |
| --- | --- | --- |
| Neo N2 / NWP-F110 | Bluetooth Classic RFCOMM (V1) | Working in predecessor, firmware reported as 1.05 |
| Neo N2 / NWP-F110 | USB mass storage | Optional import in predecessor; dismount cause unknown |
| Other smartpens | Various | Not verified or supported by this application yet |

Predecessor Build 33 report: live capture, page recognition and offline import verified on the F110; automatic power-on physically confirmed. Formal standalone end-to-end and first-run tests remain pending. USB/Bluetooth equivalence has not been conclusively established.

The pen appears to consume stored strokes after fully acknowledged offline transfers, even without a delete command. Treat this as an inferred behavior, not a manufacturer guarantee. Preserve local data durably and keep backups.
