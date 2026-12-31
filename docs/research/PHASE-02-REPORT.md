# Phase 02 — Classic backend and offline retrieval

## Current status

**2026-12-30 hardware breakthrough:** the user supplied a Classic monitor log
showing successful saved-PIN authentication, acceptance of the padded
42-byte All notebooks filter, and an offline inventory containing section 3,
owner 27, notebook 617. Subsequent connected writing produced 13 pen-down
and 13 pen-up events (`0x16`), 13 page-ID packets (`0x15`) identifying
section 3, owner 27, note 601, page 14, and 481 eight-byte dot packets
(`0x11`). This verifies live pen-state events and optical page recognition
through the existing Classic backend. The log does not include dot payloads,
so coordinates, pressure and point deltas cannot be validated from it.
The inventory is no longer empty, but neither an offline download nor a
controlled disconnected-recording test is established by this log. The cause
of the recovery and physical automatic power-on remain unestablished.
Earlier nonfunctional observations below are historical, not the current
live-capture result. No backend or calibration changes were made in response.

**2026-12-30 follow-up:** the user physically confirms automatic power-on
works and does not require further raw-force diagnostics. A subsequent log
shows live recognition of section 3, owner 27, notebook 617/page 6 and
notebook 601/page 14. After reconnecting, the completed offline inventory
contains both notebooks. The supplied USB screenshot shows page files at
`Data/50331675/617/6/0.pen` and `Data/50331675/601/14/0.pen`;
`50331675 = (3 << 24) | 27`, matching the section/owner in the Classic log.
This establishes stored page files matching recognized identities, not yet
their decoded contents, timing or a controlled standalone recording result.
Auto Power was explicitly toggled off and back on in this log, with matching
readback. Normal power-off notifications are still mislabeled as errors by
the monitor; they do not negate the successful capture. Prioritize safe
backup and decoding of the stored page files, retaining the Classic backend
and without calibration, firmware or deletion operations.

Monitor build 8 adds **Original Neo Notes** as the default Classic initialization:
seven 42-byte owner-wide filters, inventory request, black fallback tip color,
and 150-second status polling. Existing modes remain selectable. The app does
not change the pen's auto-on or auto-off settings; it displays reported status.
The new mode passed 15 standalone protocol checks and the ARM64 monitor build
and code-signature verification. Hardware verification is in progress.
Changing notebook filters and pen-tip color can alter pen configuration; the
effect on existing pen data is not established.

Build 8 hardware log: Classic authenticated; all seven 42-byte filter
requests and the tip-color request returned `01`, which the SDK interprets as
success. The pen reported auto-on enabled and auto-off `20` (raw), battery `80`
and memory `1` (raw). Initial and manually refreshed inventories were
complete and empty. The user confirmed writing on DN106 while connected; the
log shows no live handwriting packets. The user reports that the pen was off
and writing did not automatically turn it on. The user then manually powered
it on and wrote while disconnected. After reconnection, the pen again accepted
all seven filters and reported an empty inventory, including on refresh.
At that point automatic shutdown had not been tested; it was subsequently
physically verified at 10 minutes.
The periodic 150-second poll was not observed in the supplied logs.

The original SDK's `N2_1.05.0158.zip` and its enclosed firmware binary were
preserved under [Firmware-research](Firmware-research/); the copied archive
matches the SDK SHA-256, and the extracted binary has SHA-256
`b28c513ee4699ab6ee03391626fb22386b112db281fcac68ebc0c96c13a29d58`.
No firmware was transmitted or installed.

NeoLegacyKit now has a separate IOBluetooth Classic RFCOMM backend for paired
NWP-F110 devices. The monitor defaults to it and retains the BLE backend.
Classic opens the cached Serial Port service, handles V1 framing and the
pen-on/clock exchange, accepts an explicitly entered PIN, reads status, and
requests notebook inventory. It sends no deletion, reset or firmware commands.
The Classic firmware field is the short version reported by V1; battery and
memory values remain raw.

The new backend was tested on the physical F110 through RFCOMM connection,
pen-on, clock exchange and the PIN challenge, reporting firmware `1.05` and
retry/reset counters `0/11`. A later monitor session authenticated and received
an empty inventory.

The user subsequently authenticated in monitor build 5. A first PIN attempt
increased the retry count from zero to one; a later attempt succeeded. The
monitor showed protocol ready, raw battery 90, raw memory used 1, and a
completed inventory of zero notebooks. The user reported writing while
disconnected, but whether the pen recognized and recorded those strokes is
not yet established.

The user identifies the paper as Ncode College Note 1, `NDO-DN119`. A
[NeoLAB N2 information sheet](https://www.also.com/pub/assets/28aea6da-cfce-4d8e-bdbe-8c1ac15ff2fb.pdf)
lists this notebook alongside the NWP-F110. Build 6 authenticated, received
notebook-filter response `01` (meaning unverified), and repeatedly received
complete empty inventories. The supplied log contains no V1 stroke or page
packets. The cause remains unknown; this does not establish a sensor fault.
[NeoLAB troubleshooting](https://shop.neosmartpen.com/pages/trouble-shooting)
recommends checking the optical sensor and avoiding direct sunlight.

Further handwriting and inventory verification is pending. No
offline transfer, raw download or page preview has been implemented yet;
those depend on observing an actual recorded notebook. No pen-data deletion
or factory reset was performed in this phase.

## Build and tests

* `swift build`: passed using Command Line Tools on ARM64.
* Standalone protocol checks: 15 passed, including Classic fragmentation,
  coalescing, malformed frames, live page IDs and the existing BLE checks.
* `swift test --disable-xctest`: blocked because the installed Command Line
  Tools lack the Swift `Testing` module.
* Monitor build 5: built and code-signature verified as ARM64. A user-provided
  screenshot verifies Classic authentication and inventory in the GUI.
  Automated UI inspection was unavailable because the desktop control service
  could not initialize its Escape stop handler.
* Monitor build 6: built and code-signature verified. The user's log verifies
  authentication, filter response logging and an empty inventory; no live
  page packet has yet been observed.
* Latest build 6 screenshot: RFCOMM connected and V1 authenticated; firmware
  `1.05`, raw battery `90`, raw memory used `1`, and inventory complete with
  zero notebooks. The user confirms no direct handwriting capture; the visible
  later log entries follow manual inventory refreshes. These results do not
  establish whether the pen recognized the attempted writing.
* The local original iOS SDK sample's `note_support_list.plist` contains
  section/owner/note groups `3/27/{601,602}`, `0/27/{605,606,608}`,
  `3/109/{501,502}`, and `5/6/{80}`. Its `note_paper_info.plist` defines
  several page templates, including `03_27_0610`; the sample also adds
  `section 3, owner 27, note 610` at runtime in its “Transferable Note ID”
  example. The catalog filter reproduces that addition alongside the plist
  entries. None of these files or the bundled `note_0601`, `note_0602`,
  `note_0603`, and `note_0625` archives map
  product code `NDO-DN119` to a protocol ID. Do not assume note 610 or 625 is
  DN119.
* The Windows Protocol V1 reference explicitly encodes command `0B` for
  all-notebooks (`03 00`) and per-note allowlists (type 1, count, 24-bit owner,
  section, little-endian 32-bit note IDs). This is the basis for the new
  selectable F110 filter modes, not proof that firmware `1.05.0158` honors
  them. Android SDK source later established that it interprets `0C=01` as
  success, though successful recognition is still unverified.
  The iOS SDK's `setNoteIdListFromPList` writes a separate packed note-list
  structure over its transport; the V1 Classic selection follows the Windows
  V1 `0B` encoding while using the iOS sample's catalog values. Subsequent
  Android SDK research interprets `01` as success; see below.
* Monitor build 7 adds **Clear Log**, all-notebooks/catalog/specific-ID filter
  choices retained across launches, and live page/dot/pen-down packet
  diagnostics. It also adds opt-in Keychain PIN remembering per paired pen,
  only after successful status; saved PINs are attempted once per connection.
  Clear Log only clears the monitor's displayed log; it sends no pen command.
* Build 7 hardware comparison: the user reports writing while connected with
  each of **All notebooks** and **Original legacy SDK catalog**. Both
  screenshots show RFCOMM connected, V1 authenticated, zero live packets and
  a complete empty inventory. The first shows one filter response `01`; the
  second shows four, all `01`. Android SDK source interprets `01` as success,
  but actual recognition and recording remain unverified. Inventory
  refresh generated `45`/`46` traffic but no handwriting packet. The saved
  Keychain PIN was submitted and authenticated in both screenshots.
* A subsequent connected-writing test on a smaller `NDO-DN106` notepad with
  **All notebooks** also produced no live packets in the supplied log. The
  pen responded to the later inventory request with zero notebooks. This makes
  a problem specific to the DN119 less likely but does not isolate a cause.
* After a separate disconnected-writing test on DN106 and a power cycle, the
  pen again authenticated and returned a complete empty inventory. The results
  suggest no accessible recording was created, but do not distinguish failure
  to record from an unrecognized inventory/reporting issue.
* The Windows V1 sample's authentication callback sends the all-notebooks
  filter, offline-list request and status request in the same order used by
  the Classic backend. Its live-packet parser does not send a pen-up/down
  response before receiving live data. This comparison identifies no missing
  live-data enable command, but does not prove that the pen, paper, filter or
  monitor is working correctly.

## Android research: SDK evidence, not Neo Notes app analysis

The official [Android SDK 2.0](https://github.com/NeoSmartpen/Android-SDK2.0)
was inspected at `1aec3a620620079bb319066619a5d0f1e0fff15d`; the original
2017-03-31 revision `a769ae1b80b4b6ac4d2e86fe4cf0a84fb22f42e6` was checked
for the all-notebooks packet. This SDK supports F110 and F120 but is not the
Neo Notes production application.

* **Important correction to earlier notes:** the SDK V1 `CommProcessor` treats
  `0C` payload `01` as a successful using-note configuration response. Thus
  the pen reported success for the tested requests; this does not prove which
  notebook IDs it recognized, that the configuration persisted, or that it
  recorded strokes.
* **Concrete initialization difference:** Android's V1 `ProtocolParser`
  constructs a fixed **42-byte** `0B` payload: all-notebooks is `03 00`
  followed by 40 zero bytes; specific-note lists are padded to nine entries.
  The original 2017 SDK also uses 42 bytes. NeoLegacyKit currently sends the
  shorter Windows V1 form (`03 00`, or six bytes plus the actual IDs).
  Both Windows and Android source explicitly construct their respective forms.
  A successful `0C` response does not establish that the short form configures
  this firmware correctly. A controlled comparison with the padded form is a
  defensible next experiment, but its effect is **not verified** and the
  current monitor was not changed during this static investigation.
* On authorization the Android SDK sample requests all notebooks; its
  inventory request is commented out. It also calls `reqSetupPenHover(true)`,
  but `BTAdt` explicitly rejects that method for V1; it is not evidence that
  hover must be enabled for F110 recording.
* `setAllowOfflineData` on V1 changes a host-side `allowOffline` flag, which
  gates offline requests and processing of incoming file information. It does
  not send an enable-recording command. The SDK's pen-side offline-save setting
  belongs to V2 and must not be assumed applicable to F110 V1.
* The V1 status parser additionally reads time, maximum force, pen color,
  autopower, acceleration, hover, beep, shutdown time and sensitivity. These
  fields are not proof of missing recording initialization. Android's Classic
  adapter selects protocol based on device class and uses an RFCOMM socket;
  that selection is SDK behavior, not proof of the production app's behavior.
* V1 offline transfer source describes file metadata, indexed chunks, a
  checksum and acknowledgments, followed by local file construction. An explicit
  V1 removal command also exists. The Windows reference's offline worker calls
  a removal handler after download under one condition. Neither reference
  establishes that every firmware preserves data after acknowledgments:
  download semantics must be verified before touching valuable pen memory,
  and automatic deletion remains prohibited.
* The Android sample lists section `3`, owner `27`, and various example note
  IDs, but does not establish a mapping for DN119 or DN106. Do not assign one.
* The SDK sample bundles `firmware_files/N2_1.05.0158.zip`; its
  `f1xx_firmware.properties` says version `1.05`, build `0158`, and location
  `/files/N2_1.05.0158.zip`. The archive contains `N2_1.05.0158._v_` and has
  SHA-256 `f63ace4594f56f21182982686a5272f1bc78a263c4d432d7f3efe9c0eba928e9`.
  This is source-bundled metadata, not proof of the full installed version;
  Classic status exposed only `1.05`. The sample server URLs are placeholders.
  No firmware was installed, transmitted, or reverse-engineered.

### Neo Notes 1.44.184 production application: static findings

APKPure lists an N2-era [Neo Notes 1.30.114 archive
page](https://apkpure.com/neo-notes/kr.neolab.neonote/download/1.30.114),
but the attempted APK download returned a Cloudflare 403 challenge. The
[Soft112 listing](https://neo-notes-neo-smartpen-n2.soft112.com/) reports
that version 1.29.103 fixed F110 recognition on some Samsung Bluetooth 3.0
devices, but its download page says it does not host the app. These are
third-party claims, not independently verified publisher metadata.

The user subsequently supplied `Neo+Notes_1.44.184_APKPure.xapk`. Its manifest
claims package `kr.neolab.neonote`, version `1.44.184`, code `184`; the XAPK
SHA-256 is `5ecbb1f16fa18dc12a4e7edbc838b1b56c480e2cdf6351fea285dcc3ebaf2c57`.
The embedded APK SHA-256 is
`db205d183c4cd49cce04d1fed196df559f13f87d65efbe195c0ef8cb808d3f2b`.
Its certificate claims `CN=Neolab`, SHA-256 fingerprint
`ABB875E206EEE7C2D9FAB8F631B1ADCE87427AE4756B47EE5D97E2E53ED3569D`;
no independent publisher certificate was available for comparison, so
authenticity is not established by that name. JADX 1.5.7 statically
decompiled the APK, reporting 21 errors overall; the key initialization and
offline-control methods below were recovered, but not every method was.
The app and expansion archive were not installed or executed.

* **Production default differs materially from the monitor.** In
  `NeoNoteService.onPenConnectionAuthorized`, the app initializes notebook
  use and then requests offline inventory for devices without profile support.
  `requestAddUsingNotes` defaults to **seven section/owner pairs**, not all
  notebooks: `3/27`, `0/27`, `14/27`, `4/601`, `4/602`, `4/603`, and
  `4/605`. They are owner-wide selections, not note IDs. An alternate
  all-notebooks branch exists behind a debug flag initialized to false; a
  separate method can set that flag true. The prior monitor catalog sends
  different, individual note IDs and is therefore not an equivalent test.
* The bundled V1 protocol parser sends each owner-wide `0B` selection with a
  42-byte payload: type 2, count 1, three little-endian owner bytes, section
  byte, and 36 zero bytes. It also encodes all-notebooks as the padded form
  noted above. This provides a concrete, source-backed next comparison against
  the current short packets and note-specific catalog. Whether the seven
  commands accumulate, persist, accept the user's paper, or enable recording
  on this pen remains untested. No product ID is inferred from those pairs.
* The production V1 path sets the same host-side offline-allow flag before
  notebook configuration. Its authorization path also sets pen-tip color and
  periodic status handling; no additional V1 pen-side offline-recording enable
  command was established by this trace. The app's controller defaults to the
  Classic adapter and separately supports switching to BLE; this does not
  establish every registration and device-selection branch.
* The production `OfflineCtrl` queues V1 transfers and, upon completion,
  conditionally calls `removeOfflineData(4, currentNote.note_id)` when the
  current section is not 4. **Do not copy this deletion behavior.** It
  reinforces that running the original app against valuable pen data would
  not be a safe control without further precautions.
* The APK contains notebook `.nproj` resources, and its OBB expansion contains
  25 paper definitions organized under numeric section/owner/note folders.
  A static search of those definition files and their immediate ZIP entries
  found no `DN119` or `DN106` string. This is not a comprehensive mapping of
  every catalog or online resource; those SKU mappings remain unknown.
* Firmware update code references the historical HTTP bases
  `http://one.neolab.kr/resource/fw20` and `http://one.neolab.kr/resource/fw`,
  including `fw20/firmware_all_3.json`; availability and integrity were not
  tested. No update was performed.

The next recommended experiment is a separately selectable, padded
production-style owner-wide filter, preserving the existing modes and avoiding
all deletion, reset and firmware commands. Compare its acknowledgments, live
packets and a fresh disconnected-writing inventory; none of those results can
be inferred from static analysis alone.

## F110 firmware restoration investigation

The user authorized firmware restoration and clearing handwriting/settings,
conditional on establishing the official procedure and same-version support.
**Those conditions are not established. No firmware, reset, deletion, or
speculative memory command was sent; no updater was added to the monitor.**

* The earlier USB snapshot's `System/system.ini` reports `NWP-F110` and
  `1.05.0158`; the current Classic connection reports only `1.05`. The
  [SDK firmware metadata](references/Android-SDK2.0/NASDK2.0_sample_code/NASDK_sample_code/src/main/assets/f1xx_firmware.properties)
  identifies `N2_1.05.0158.zip`, size 647,929 bytes and build `0158`. The
  preserved ZIP passes its archive integrity check and matches the SDK copy;
  it contains a 1,975,284-byte `_v_` file. Matching the SDK copy is not an
  independent manufacturer signature or proof that this image is appropriate
  for the particular device.
* Neo Notes 1.44.184 compares normalized versions and enables its normal update
  button only when the server version is **greater** than the pen version.
  The SDK's low-level V1 API has no comparable host-side version parameter.
  Neither fact proves whether the F110 itself permits or safely performs a
  same-version reinstall. The product app does not demonstrate such a path.
* The Android V1 implementation sends a 136-byte upgrade request containing a
  target filename, file size, chunk count and chunk size; the pen requests
  indexed chunks, and the host responds with the index, an 8-bit additive
  checksum and chunk bytes. A separate status reports sending, success or
  errors. Android's default target is `\NEO1.zip` with 512-byte chunks and
  padded chunk storage. Its default chunk count uses integer division plus
  one, including a potentially extra row for exact multiples.
  Sources: [ProtocolParser.java](references/Android-SDK2.0/NASDK2.0_Studio/app/src/main/java/kr/neolab/sdk/pen/bluetooth/lib/ProtocolParser.java),
  [FwUpgradeCommand.java](references/Android-SDK2.0/NASDK2.0_Studio/app/src/main/java/kr/neolab/sdk/pen/bluetooth/cmd/FwUpgradeCommand.java),
  [Chunk.java](references/Android-SDK2.0/NASDK2.0_Studio/app/src/main/java/kr/neolab/sdk/pen/bluetooth/lib/Chunk.java),
  and [CommProcessor.java](references/Android-SDK2.0/NASDK2.0_Studio/app/src/main/java/kr/neolab/sdk/pen/bluetooth/comm/CommProcessor.java).
* The [official Windows SDK V1 implementation](https://github.com/NeoSmartpen/Windows-SDK2.0/blob/d1fb24d34bf6aea711c3d2bbb4c6816da47df42c/Neosmartpen.Net.Protocol.v1/Neosmartpen/Net/Protocol/v1/PenCommV1.cs)
  instead uses target `\N2._v_` and 1,024-byte chunks, with an unpadded final
  data chunk. Its chunk count also uses integer division plus one. Both
  approaches have the same broad request/response/status structure, but their
  target, source packaging, chunk sizes and last-chunk behavior are materially
  different. Neither was verified on this pen; mixing them would be speculative.
  A successful transfer status alone is not proof of a completed, correct flash.
* USB mass storage is observed, but a USB firmware-installation procedure and
  bootloader/recovery method were not found. The manufacturer's generic
  [troubleshooting page](https://shop.neosmartpen.com/pages/trouble-shooting)
  describes a long-press reset for certain hardware problems; it does not
  establish an F110 factory erase, firmware recovery, or its effect on data.
* Firmware effects on handwriting, settings, calibration, serial number and
  Bluetooth identity are unknown. No verified device-specific backup/restore
  method was found. Battery readings of 70–80 were reported as raw values in
  earlier sessions; neither current charge nor an official safe update threshold
  has been verified.

Before any updater or flash attempt, obtain manufacturer confirmation of the
exact F110 image and transfer variant, same-version support, minimum power and
recovery procedure, and preservation of device-specific identity/calibration.
Automatic power-on, automatic shutdown, live handwriting and offline capture
cannot be tested *after restoration* because restoration was not performed.

## Registration and recording follow-up

Flashing is suspended. Static analysis of Neo Notes 1.44.184 identified a
previously missed registration action:

1. `IntroActivity` discovers Classic Bluetooth devices, filters eligible names,
   stops discovery, and requests connection by address. The SDK opens an
   RFCOMM socket for the V1 path. Transport connection and authorization are
   separate events; PIN challenge failures can consume reset attempts.
2. The SDK responds to pen-on, sets the clock, processes the challenge, and
   treats the first status as authorization. `NeoNoteService` records the
   pen in its Android database, stores protocol/device preferences and the
   returned password, selects software-side calibration for the pen model,
   configures notebook owners, requests offline inventory and sets tip color.
   The app registers a 150-second status poll.
3. **Separately**, the registration activity receives the authorization
   broadcast and calls `reqSetupAutoPowerOnOff(true)` before displaying
   success. This is a documented V1 pen setting write, omitted by our previous
   reconstruction. It is not proof that the pen's current setting is off or
   that changing it will restore optical recognition.
4. The F110 branch uses normal pressure-sensor sensitivity and basic calibration;
   F110C/other named models select a different calibration path. For this
   SDK's V1 processor `isSupportPenProfile()` is false: the profile create/write
   branch and V2 cap-off setting are not evidence of F110 V1 initialization.
   Its V1 `setAllowOfflineData(true)` sets an Android-side flag; it is not a
   pen recording-enable command. App preference/database writes are distinct
   from persistent writes to the pen.
5. The settings screens can explicitly write Auto Power and beep, choose
   shutdown intervals of 10/20/40/60 minutes, and set sensitivity 0–4.
   Entering the auto-off screen with a value outside that list causes the
   app to request 20 minutes. That UI-dependent side effect is not reproduced
   automatically. No independent Classic V1 acceleration-write command was
   found in the SDK; status exposes its value.

The JADX output has known decompilation errors, so this trace describes the
recovered paths, not proof that every possible initialization branch or
persistent write has been found. The original app's automatic offline-data
deletion remains a data-loss risk.

### Monitor build 9

* **All notebooks** now uses the Android V1 SDK's 42-byte padded payload rather
  than the previously tested two-byte payload. Other filter modes remain.
* Explicit settings menu actions implement V1 Auto Power, shutdown and
  sensitivity writes; the app waits for the matching response, requests status,
  and logs matching, mismatched, rejected or missing readback. A timeout blocks
  further settings writes until reconnect. No setting is written automatically.
  Acceleration is displayed read-only. Periodic status polling is no longer
  cancelled by an inventory refresh.
* Protocol checks validate the packet layouts, value limits and readback
  interpretation. Subsequent build 9 hardware observations are below.
* Build 9 built and its ad-hoc signature verified; all 16 standalone protocol
  checks passed. `swift test --disable-xctest` could not run because the active
  Command Line Tools installation lacks the Swift `Testing` module.
* User-provided build 9 log: initial status reported Auto Power on, shutdown 20
  minutes, sensitivity 0 and acceleration on. The pen acknowledged Auto Power
  on, off, then on; shutdown 10 minutes; and sensitivity 1 then 2. Each
  subsequent status matched. After reconnection, status still showed Auto Power
  on, shutdown 10 minutes, sensitivity 2 and acceleration on. This verifies
  status readback across that reconnect, not behavior across every power cycle.
  The original Neo Notes filter, not All notebooks, was selected in both
  connections; its inventory and a manual refresh returned zero notebooks.
  The log contains no live writing packets, but does not establish when or
  whether writing was attempted, nor whether auto-power physically worked.
  The monitor treated a pen-off V1 `01` notification as an error; this does not
  by itself establish the cause of the power-off or mean the settings failed.
* In the next user-supplied log, All notebooks sent the padded 42-byte payload
  and received `0C=01`; the immediately requested inventory contained zero
  notebooks. The user subsequently reported no live data; a refresh and the
  inventory following another connection remained empty. The user confirmed
  writing was attempted while disconnected and the powered-off pen did not
  automatically turn on despite Auto Power reading enabled. Acceptance does
  not prove correct filtering or capture.
* The user later physically verified automatic shutdown at the configured
  10-minute interval. Automatic power-on, live handwriting and disconnected
  recording remain nonfunctional in the reported tests.

### F110 firmware: NDAC, sensor messages and wake

This is static analysis, not a diagnosis or device test. Ghidra 11.0.3
analyzed a separate copy of the original firmware with its first `0x100`
bytes removed, as little-endian ARM v5T at address zero. The vector table at
original file offset `0x100`, reset vector `0x44` and multiple string references
support this mapping for the code examined: runtime address `X` corresponds
to original file offset `X + 0x100`. The image also references other processing
components, and Ghidra produced analysis/decompiler warnings; this mapping and
the decompilation must not be assumed correct for the entire image. Addresses
below refer to the derived ARM image. The original binary was not modified.

* **Internal startup:** the system-task routine `0x3dc60` invokes the task
  starter at `0x3ac90`, which starts tasks identified by the strings `NDAC Task`
  and `Sensor Task`, in that order. The NDAC constructor at `0x36c38` calls
  initialization helpers; the task dispatcher at `0x3913c` calls the processing
  setup at `0x37bc4`, which uses 144-by-144 image dimensions. This is evidence
  of an internal initialization path, not proof it succeeds on this pen.
* **Converging messages:** sensor routines at `0x3fc38` and `0x3fe54` have
  image-to-NDAC and up/down-to-NDAC failure strings, respectively. They
  construct internal messages `0x1b59` and `0x1b5b`, which are handled by the
  NDAC dispatcher. They also conditionally put `0xe1` and `0xe2` wrappers on
  a shared queue. The direct and shared-queue paths have different conditions;
  this does not establish that every event follows the same route. An NDAC
  function at `0x36d5c` constructs pen-up/down-like output, but the complete
  branches to live transmission and offline storage are not yet established.
* **Auto Power path:** the firmware dispatcher `0x56b48` routes V1 command
  `0x2a`, identified in the Android SDK as Auto Power, through `0x55f50`,
  which posts internal message `0x1c9f`. System-task handler `0x3dc60`
  updates a setting byte and calls `0x3177c` with the requested on/off value.
  That helper uses GPIO-like operations and polls state. The pin, attached
  circuitry and actual powered-off wake mechanism remain unidentified; this
  does not establish that NDAC is required for automatic power-on.
* **Possible upstream dependency:** an interrupt setup routine at `0x52ce0`
  references `FsrSISR`, consistent with a force-sensor interrupt path. Its
  relation to physical wake and to the acquisition path is not yet proven.
  A shared pen-tip/force-detection problem could explain the three symptoms,
  but optical sensing, internal messaging, power/wake circuitry and other
  causes remain possible. Working timed shutdown does not verify those paths.
* **Diagnostics:** firmware strings describe sensor error codes, queue
  allocation/send failures, and an image-return error. They identify potential
  failure points only: no such error has been observed on this pen, and no
  accessible diagnostic interface has been established.
* **Separate initialization/calibration:** no distinct host NDAC initialization
  command was identified in the examined Classic V1 SDK/app paths, but this
  partial trace cannot rule one out. The firmware initializes image-processing
  objects internally; its complete configuration and calibration dependencies
  are unresolved. Do not infer that calibration is missing or attempt to change
  it.

The firmware reads `D:\System\remote.inf` early in the system task, before
starting the NDAC and sensor tasks. Reader `0x364b4` and writer `0x35674`
handle 512-byte records, a five-byte marker and an 8-bit additive record
checksum; the reader copies a 161-byte record payload into a list. The marker
matches the supplied snapshot. This establishes a structured record store,
not its purpose or any connection to NDAC/calibration. The two existing
before/after-writing snapshots are identical (SHA-256
`eac2c895008eb63437301d26c0abe67dffafb44ba04abd1b2df7dd03a7fdc07e`).
They may contain device-specific information and must not be modified.

Further work should identify, through non-destructive evidence, the source of
the force/sensor interrupt, whether sensor errors can be observed through a
documented interface, and how NDAC output reaches live and offline storage.
No new pen commands, resets, deletion, calibration changes or firmware
operations were performed during this investigation.

### F110 force-sensor investigation

The reported symptoms are consistent with a problem in the pen-tip sensing
chain, but they do not prove a defective force sensor. [IC Pen's N2/M1+
documentation](https://docs.icpen.pl/en/docs/digital-pens/neo-smartpen-n2-and-m1/)
describes the pressure sensor as detecting pressure and writing, and says
touching the refill tip to a surface can turn on the pen. NeoLAB's general
[troubleshooting page](https://shop.neosmartpen.com/pages/trouble-shooting)
says the pressure sensor contacts the nib; this is manufacturer evidence for
mechanical coupling, not proof of a fault in this particular device.

**Firmware evidence** uses the derived ARM mapping and qualifications above:

* `0x52ce0` configures interrupt-related callbacks and resources labeled
  `FsrSISR` and `AdcSISR`. Callback `0x52970` clears state and triggers a
  deferred operation; timer callback `0x529c8` repeatedly reads a configured
  GPIO and assembles a byte. A second interrupt callback at `0x52a5c` collects
  and sorts five timer-derived values and computes a value from three of them.
  The full electrical signal, units and exact relationship of these callbacks
  to physical tip loading remain unverified.
* In the sensor task `0x40038`, GPIO input `0x28` is sampled using `0x6fee8`;
  changes in the sampled state lead, subject to task state and branching, to
  up/down messages via `0x3fe54`. That same GPIO is sampled by the calibration
  routine `0x52ff4`. This strongly links a physical input, calibration and
  pen-up/down handling, but does not identify a board pin or prove a sensor
  itself is defective. Image and up/down messages converge in NDAC; a complete
  trace to live and offline output is still lacking.
* Calibration routine `0x52ff4` adjusts an internal hardware setting in steps
  of five while sampling GPIO `0x28`, checks it repeatedly, and applies a
  conditional offset or limit. These are internal register/count values, not
  verified force units or a safe service threshold. There is no basis to
  substitute values or manually change a threshold.
* The Android V1 SDK names host command `0x07` **ForceCalibrate** and expects
  response `0x08`. In this firmware, dispatch `0x56b48` routes `0x07` to
  `0x55c70`, which calls `0x57344`. That routine invokes `0x52ff4`, stores the
  resulting 16-bit value in system configuration and invokes `0x32f08`, a
  configuration-record write path. **This is not a read-only test.** Its
  required physical conditions, consequences and safe recovery have not been
  established; it was not sent, and should not be sent speculatively.
* The V1 SDK parses a one-byte force value in each `0x11` dot packet and
  timestamp/state in `0x13`/`0x16` pen-up/down packets. Dot pressure is a
  reported stroke value, not established raw sensor data. No documented,
  read-only Classic V1 request for a continuous raw force measurement
  independent of Ncode has been identified. No conclusion that such an
  interface cannot exist follows from this partial analysis.

**Hardware documentation and limitations:** the
[F110 FCC internal-photo exhibit](https://fccid.io/2AALG-NWP-F110/Internal-Photos/Internal-Photos-2395508)
is indexed as a four-page 2014 filing, but the full exhibit returned HTTP 403.
Its publicly indexed thumbnail shows a general disassembled assembly, too
small to identify the sensing component or circuit. An indexed NeoLAB N2
teardown describes a pen-tip bracket and a pressure sensor, but the original
page was unavailable; neither source establishes an F110 sensor part number,
test points, sensor technology, or replacement procedure. NeoLAB's later
[2019 electronic-pen patent](https://patents.google.com/patent/WO2020091320A1/en)
also depicts a tip-coupled pressure-sensing unit, but concerns a later design
and is not proof of the F110's construction. No verified replacement part or
service calibration specification was found. Disassembly, probing and sensor
replacement could damage the pen or its battery and are not recommended
without an F110-specific service procedure.

**Low-risk next check:** with the existing Classic monitor connected and
authenticated, compare gentle normal tip contact and release on plain paper
against the same action on Ncode paper, then refresh the displayed log if
needed. Watch for `13`/`16` down/up packets. This tests whether these events
appear without recognized paper; an event would show a working part of the
path, while no event would remain inconclusive because transmission may be
gated downstream. It does not measure raw force. Avoid excessive pressure,
disassembly, calibration commands, resets and data deletion. Request an
F110-specific service diagnosis and preservation of stored data from NeoLAB
if further physical investigation is needed. No Classic backend changes or
pen operations were made for this investigation.

### Android reference capture feasibility

[Android's Bluetooth debugging documentation](https://source.android.com/docs/core/connect/bluetooth/verifying_debugging)
describes enabling Bluetooth HCI snoop in Developer options and extracting
logs from a bug report. A compatible physical Android device is the practical
candidate for a real F110 RFCOMM reference capture. Android Studio, an emulator
and `adb` are not currently available here, and pass-through of this Mac's
Bluetooth Classic controller to an emulator has not been established. No APK
was installed or executed, and no HCI capture was performed. An APK from an
archive is untrusted; HCI/bug reports can contain sensitive device and writing
data. The original app can automatically delete downloaded offline data, so
connecting it to the pen must not be treated as non-destructive without an
independently verified safeguard and explicit consent.

## Test procedure

1. Open `NeoLegacyKit/.build/Neo Legacy Monitor.app`, build 7. Select
   **F110 Classic**, choose **Find Paired**, and select the pen.
2. Choose **All notebooks** first. If needed, opt into Keychain PIN storage;
   the PIN is saved only after authenticated status.
3. If a separate known-working pen or application is available, use it as an
   independent recognition control; preserve pen data and avoid deletion.
4. Once live recognition is observed, do a separate disconnected-writing test,
   reconnect and refresh inventory to check standalone recording. No filter
   outcome or successful optical recognition is verified until observed.

When a notebook appears, use its actual transfer to implement and validate
lossless raw archival and page reconstruction. Preserve the existing raw data and
never trigger automatic pen-data deletion.

## References and licensing

See [Phase 01](PHASE-01-REPORT.md) for the Classic protocol findings, source
references and GPL/commercial licensing considerations. Reference repositories
remain separate from the implementation.
