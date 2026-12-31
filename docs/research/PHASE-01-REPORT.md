# Phase 01: F110 connectivity foundation

Date: 2026-12-29

## Current status

The experimental [NeoLegacyKit package](NeoSmartpenMac/NeoLegacyKit/) and
diagnostics have been built for native ARM64. Hardware tests connect to the
F110 and read firmware `1.05.0158`, but no ready `01`, status or authorization
has been received. See "Current build and hardware tests" below.

The user approved iterative routine communication tests without repeated
permission requests. Deletion, factory resets and firmware updates remain
prohibited.

The sections before "Current build and hardware tests" record earlier phases;
their old approval gates, timeout, and PIN behavior have been superseded.

## Environment and validation

* macOS 27.3.1 (26C91), `arm64`, Apple Swift 6.2.4; Command Line Tools selected;
  SDK 26.2. Full Xcode and XCTest are not available through the selected developer
  directory. Full Xcode with Swift Testing is needed for standard package tests
  and for a complete signed-app/toolchain validation.
* `swift build`: **passed** with a session-local scratch directory. `file` reports
  `Mach-O 64-bit executable arm64`. The executable contains an embedded Bluetooth
  usage description; actual macOS TCC permission, signing and launch behavior
  have not been tested.
* `swift test --disable-xctest`: **blocked** by missing `Testing` module in the
  selected CLT environment. Adding the installed framework search path advanced
  compilation but then failed on missing `_Testing_Foundation`. No Xcode test
  results are claimed.
* The same five test bodies were compiled directly with `swiftc` and passed:
  notification/discovery gating and one ready write, password fail-closed,
  malformed/not-ready packets, status decoding and transport failure propagation.
  These test the protocol state machine with a mock, not real CoreBluetooth.
* Invoking the built diagnostic with an invalid argument returned usage and exit
  status 2 without creating a Bluetooth manager. No diagnostic scan was run.
* An initial build and test attempt failed because a source file was edited
  during compilation; both were retried after editing stopped. The later build
  passed; the later standard test was blocked as described above.

See the [package README](NeoSmartpenMac/NeoLegacyKit/README.md) for reproducible
commands, including the framework-independent checks.

## Implemented behavior

* Independent Swift package with a CoreBluetooth client, executable diagnostic,
  no external dependencies and a small transport-injected handshake.
* Scans for legacy `18F1` and `18F5` advertisements, reports the macOS
  CoreBluetooth identifier/name/RSSI, and connects only to a selected identifier.
  It does not claim that a discovered device is definitively an F110.
* Discovers legacy pen, system, optional password and device-information services.
  It subscribes to live stroke/page/up-down, status, ready-request and optional
  password-request characteristics; reads firmware when available; and parses
  battery and memory-used bytes from status packets, reporting raw values. No
  promise is made about free memory, units or complete identification.
* The only application-level pen write is `0x01` to `2AB4` with response, after
  discovery, the required notification subscriptions, and a `2AB5` ready request.
  Discovery and callback ordering are gated in the protocol state machine.
  A password request stops the session without a PIN attempt. It has no reconnect,
  offline capture, delete, reset, firmware-update, clock or settings command.
* Errors from CoreBluetooth and malformed status/handshake data are surfaced.
  The diagnostic waits up to 15 seconds for scanning or 30 seconds for a selected
  connection/status, reports timeout rather than claiming success, and disconnects.

The design follows the legacy service and ready-exchange flow in
[NeoPenService.h](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NeoPenService.h),
[NJPenCommManager.m](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommManager.m)
and [NJPenCommParser.m](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommParser.m).
These are source-derived expectations, not observations of this pen.

## Safety review and remaining unknowns

The new source has one `writeValue` call site, for ready exchange, and no library
linkage to legacy PenLib or its automatic deletion/settings callbacks. It discovers
service and characteristic UUID metadata, potentially including offline and
firmware-update services, but does not read their values or subscribe to them;
it never sends a password. Bluetooth connection, notification subscriptions and the
ready response may still have undocumented device-side effects. No source review
can establish that a specific firmware preserves its memory during these operations.
Subscribing to live data could also change the pen's operating state.

Status notifications, password prompts, battery/memory units, and whether live
subscriptions plus ready exchange are sufficient remain to be checked on
hardware. The package does not request, enumerate, retrieve or decode offline
memory. It should not be represented as a proven complete connectivity or
authorization implementation.

For the eventual production application, automatic deletion **after verified
successful archival** is the requested default, with a retention setting. That is
not implemented here. Incomplete transfer, decoding, persistence or verification
must fail closed and never authorize deletion; production policy must be designed
and tested separately before any destructive operation exists.

## Procedure after explicit approval

1. Prefer a separate expendable F110 and disposable handwriting. Record model,
   firmware if known, battery and existing inventory using an independently safe
   method. Do not test with the valuable pen if non-destructive behavior is not
   independently established.
2. Obtain approval for the specific device and procedure. Review source and
   the one ready write again. Install/select full Xcode and run package tests;
   verify Bluetooth privacy prompts and signing on the Mac.
3. Run the documented scan only; record the intended device's CoreBluetooth
   identifier. Do not connect to an unidentified peripheral.
4. With separate approval for that identifier, run the documented `--connect`
   command. Observe status and firmware or report their absence; do not enter a
   PIN, change a setting, update firmware, reset, or trigger offline retrieval.
5. Disconnect, independently check the test pen's inventory and data, and record
   exact commands, outputs, errors, service/firmware observations and limitations.
   Stop on a password request, unexpected behavior or evidence of memory change.
   Compare subsequent runs only with renewed approval.

## Licensing and changes

The new package is in the GPL-3.0 NeoSmartpenMac fork and identifies NeoLAB and
the original SDK 2.0 as protocol references in its README. Existing upstream
files and license were not modified; no changes were made to Open Smart Pen.
Distribution and derivative-work obligations still require review.

## Phase 01B: graphical diagnostic

The package now also contains a SwiftUI monitor with manual scan, device selection,
connection confirmation and disconnect controls; Bluetooth permission and state;
device name, identifier and RSSI; firmware, raw battery and memory-used status;
handshake state; discovered service/characteristic UUIDs; and a timestamped
copyable/savable log. Scans time out after 15 seconds and the initial
connection/ready/status wait after 30 seconds. Values not received are displayed
as unavailable; battery and memory units remain unverified. The ready write
acknowledgement is not proof of authorization. The existing CLI remains available.

### Verification

* `bash scripts/build-monitor.sh` built and ad-hoc signed the app bundle;
  `file` identified its executable as ARM64, `codesign --verify` passed, and
  the bundle's `Info.plist` passed `plutil -lint`. The bundle includes a
  Bluetooth usage description.
* `swift build` passed for the full package, including the retained CLI.
* The monitor was launched and its process was observed running. Source review
  confirms the model creates its Bluetooth client only on an explicit scan.
  Computer-use inspection timed out, so the actual window, layout and presence
  or absence of any system permission prompt could not be visually verified.
  Launch alone does not establish that Bluetooth access works.
* Six framework-independent mock checks passed, including service/characteristic
  action allowlisting and the five earlier protocol checks. The standard
  `swift test --disable-xctest` remains blocked under the selected Command Line
  Tools by `no such module 'Testing'`; full-Xcode tests have not passed.
* The hardware paths were reviewed: after explicit connection, UUID metadata is
  enumerated and actions are allowlisted by service and characteristic. The only
  pen write call site is the ready response; no offline value retrieval, deletion,
  reset, firmware update, password response, clock or settings command exists.
  A disconnect guard prevents subsequent discovery callbacks from issuing a write.
  Device-side behavior remains unverified.

### Hardware observations and next steps

After the initial report, the user shared a screenshot of the running monitor.
It shows Bluetooth as powered on and permission as allowed, two completed
15-second scans, and an unnamed device discovered at RSSI -38 dBm in the
displayed list. The screenshot shows the app disconnected and firmware,
battery, memory, handshake and services unavailable. It does not establish
whether the device is an F110 or show a successful connection. These are
user-provided screenshot observations, not independent pen verification.

The previously approved scan was conditional on full-Xcode tests passing; those
tests remain blocked. Install and select a full Xcode with Swift Testing and
run the package tests. Identify the intended pen without connecting, and obtain
separate approval for its specific identifier before clicking Connect or
confirming the dialog. Record only observed results and stop on a password
request, unexpected behavior or evidence of memory change.
Do not retrieve offline data, delete memory, update firmware, reset, enter a
password, or change settings during this phase.

### F110 connection and handshake investigation

The user identifies the selected device as their physical F110 and reports that
the app connects but stays at "Waiting for ready exchange", with no battery or
memory reading. Their screenshot shows Bluetooth connected, firmware
`1.05.0158`, and services `180A`, `18F1`, `18F2`, `18F3`, `18F4`, `18F5`,
and `18F6`, with characteristics enumerated. The screenshot does not establish
which subscriptions succeeded or whether any ready/status packets arrived.
The user-provided identification is accepted as reported; actual protocol
readiness and authorization have not been demonstrated. No claim is made
about the contents or preservation of pen memory.

Source comparison with
[NeoSmartpenMac's manager](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommManager.m)
and [parser](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommParser.m),
and [Neo SDK 2.0 at revision b745657](https://github.com/NeoSmartpen/IOS-SDK2.0/tree/b745657e59faa11a930329f8189e0b03b9a700be),
shows:

* Both reference implementations subscribe to `2AA0`, `2AA1`, `2AA2`,
  status `2AB0`, ready request `2AB5`, and password request `2AB7`. On a
  one-byte ready request of `01`, their parser writes `01` to `2AB4` when the
  three live-data characteristics are marked ready. The reference marks them
  ready at discovery, before subscription confirmations; this package instead
  waits for confirmed subscriptions, completed discovery and, if `18F6` is
  present, confirmation of `2AB7`. Those additional safety gates are not proven
  to be the cause of the observed stall.
* The ready request may arrive before or after subscription callbacks; the
  state machine retains it and sends once all gates pass. A request of `00`
  clears the pending ready cycle. The package fails closed on a password request
  and does not send a PIN. Reference code also invokes a note-ID-list delegate;
  this diagnostic intentionally does not write `2AB2` or settings.
* The reference packed status structure places battery and memory-used bytes
  at offsets 15 and 16, matching the package. Their interpretation and actual
  receipt on this pen remain unverified; memory used is not free capacity.
* No root cause for the stall can be established from the original screenshot:
  notification confirmations, characteristic property bits and packet payloads
  were not recorded. No unsolicited ready write, speculative status read or
  additional pen command has been added.

The revised monitor and CLI log each characteristic's properties, subscription
requests and confirmations, ready prerequisites, read responses, and notification
payload bytes. The GUI separates Bluetooth connection, protocol progress and
authorization; it never equates an acknowledgement or status with authorization.
Logs may contain live handwriting data and should be handled as sensitive.
The client also stops processing discovery actions after failure or disconnect;
the existing ready-write and characteristic allowlists remain in force.

The revised native ARM64 monitor was built as a **separate** trace bundle
(since removed) without replacing or restarting the running app. Signature and plist checks and
the full `swift build` passed. Eight framework-independent mock checks passed,
including early/late ready ordering, missing-gate diagnostics, payload formatting,
password fail-closed and the characteristic allowlist. Standard Swift Testing
remains blocked because the selected Command Line Tools lack `Testing`;
full-Xcode tests have not been run. The revised build has not been connected to
hardware, so handshake or status retrieval is **not yet resolved or verified**.

Before any additional hardware interaction, retain the previous full-Xcode test
gate and obtain separate approval for this specific F110 and the revised
procedure. First disconnect and close the original monitor; do not run two
clients against the pen. If testing is subsequently approved, use the separate
trace bundle and capture its log through timeout or error, without entering a
PIN, retrieving offline data or changing settings. Stop on any unexpected
behavior, password request or evidence of memory change.

The user subsequently supplied a log showing repeated connections and 30-second
timeouts without ready acknowledgement or status. The same identifier was later
discovered with the name `NWP-F110`; firmware remained `1.05.0158`. Although
the user selected the trace bundle, the pasted log contains the earlier
monitor's continuous session history and none of the new property, subscription
or packet trace messages. It therefore does not establish that the revised
build handled these connections. Both bundles share an application identifier,
so macOS may have brought the already-running original app forward. The user
should fully quit the original monitor before opening the trace build, and the
existing test and approval gates still apply before reconnecting.

The user later reported that macOS connects to the F110 but disconnects after a
few seconds. Their Bluetooth Settings screenshot shows `NWP-F110` as "Not
Connected"; it does not show the preceding connection, its cause or timing.
This Settings observation cannot be attributed to the monitor's 30-second
timeout without a corresponding diagnostic log.

## Current build and hardware tests

* One canonical [Neo Legacy Monitor](NeoSmartpenMac/NeoLegacyKit/.build/Neo%20Legacy%20Monitor.app)
  remains, displaying build **3**; the separate trace bundle was removed. The
  app no longer disconnects an established Bluetooth link solely because ready
  or status has not arrived within 30 seconds. The CLI remains available.
* Ready exchange now follows the reference sequence: wait for `2AB5=01`, the
  three live-data characteristics and `2AB4`, without waiting for unrelated
  discovery or notification-confirmation callbacks. There is no confirmation
  dialog for an explicitly selected device.
* Manual four-digit PIN entry is available only in response to a pen password
  request. It is not logged or guessed; the SDK sample's retry/reset counters
  block the final attempt. PIN authentication and counter semantics remain
  unverified on this pen, and incorrect PINs consume attempts. No PIN was
  submitted in these tests.
* The reference SDK's `setPenState` writes clock and settings; `2AB0` on this
  F110 advertises **notify**, not read. No speculative state-setting write was
  sent as a status request. The SDK sample also writes note-ID filters; see the
  separately authorized test below.
* Direct tests connected to the user-identified F110, enumerated its services,
  read firmware `1.05.0158`, and confirmed subscriptions to `2AA0`, `2AA1`,
  `2AA2`, `2AB0`, `2AB5` and `2AB7`. Neither a `2AB5` ready request nor
  `2AB0` status or a password request arrived during the CLI's 30-second window,
  including a test started before the user powered the pen on. Removing the
  additional ready prerequisites did not resolve the stall. No ready or PIN
  response was sent; the CLI then disconnected at its own deadline.
* Full package build, ARM64 bundle signing/plist checks and eight independent
  protocol checks passed. Standard Swift Testing remains unavailable in the
  selected Command Line Tools. Computer Use could not arm its Escape handler,
  so the rebuilt GUI could not be launched or visually verified by the assistant.
  No offline, deletion, reset, firmware-update or clock command was added.
  The cause of the missing ready `01` notification remains unknown.

The user subsequently supplied a monitor screenshot showing firmware, all six
subscription confirmations and the message that Bluetooth remained connected
after the 30-second readiness delay. Ready, authorization and status were still
unavailable. This confirms the revised timeout behavior in the user-run GUI,
not protocol readiness.

The user explicitly authorized a one-time test of the SDK's all-notebooks
filter. The CLI wrote its 46-byte `2AB2` command, and CoreBluetooth reported a
write acknowledgement. The pen subsequently sent `2AB5=00`; the legacy parser
interprets this value as not ready/pen turning off. No `01` ready request,
status or PIN request arrived before CoreBluetooth reported an unexpected
connection timeout. A write acknowledgement does not verify whether the filter
was applied or caused the notification. Filter persistence and its effects on
recording remain unknown. No reset, deletion, firmware update or PIN was sent.

The filter is available only through explicit CLI `--all-notebooks`; the GUI
and ordinary CLI connections do not write it. Nine framework-independent checks,
including the filter packet layout, and the full ARM64 package build passed.

A subsequent ordinary reconnect, without another filter write, confirmed all
six subscriptions but received neither `2AB5` nor status during the 30-second
CLI window. This does not establish why `2AB5=00` appeared during the filter
test. The previous filter value cannot be read back through the observed
write-only characteristic; whether the all-notebooks setting persisted is unknown.

## USB investigation

The F110 exposes a 95,610,880-byte FAT16 volume named `N2` over USB. The
accessible files were copied to [the initial snapshot](USB-research/N2-2026-12-29/).
After the user disconnected the pen, made a mark on confirmed Ncode paper
and reconnected it, they were copied to [the second snapshot](USB-research/N2-2026-12-29-after-handwriting/).
Both snapshots were verified against the mounted source with checksum-based
`rsync` comparison. macOS denied access to `.Spotlight-V100`, which was
excluded from both copies; no attempt was made to bypass that restriction.

* `Data/` was empty in both snapshots. The common system and Windows metadata
  files had identical SHA-256 hashes. `System/system.ini` identifies the F110
  and firmware `1.05.0158`; `System/remote.inf` is an unidentified 512-byte
  binary, and `System/._system.ini` is AppleDouble metadata.
* The only changed common file was `log.txt`: the original was an exact prefix
  of the second, which added one `OFF` and one `ON` entry. The entries are
  dated January 2014; their relationship to actual time or stroke timestamps
  is unverified. macOS `.fseventsd` metadata also changed.
* No accessible copied file contained a ZIP local-header signature or the
  `LN` marker used by the original SDK's legacy stroke decoder. The
  [legacy parser](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommParser.m)
  opens a received offline ZIP, while its
  [format definitions](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NeoPenService.h)
  describe page identity, stroke times, coordinates, pressure and dot deltas.
  Absence of these markers does not rule out another encoding or storage area.

**Conclusion:** This test found no directly accessible USB handwriting file.
It does not prove that the pen recorded the test mark, that it contains no
offline strokes, or that USB export is impossible. The earlier notebook-filter
test's effect on recording remains unknown. Bluetooth offline listing and
retrieval remain untested.

Each snapshot was taken with the confirmed F110 volume mounted read-only and
`noatime`. macOS had initially mounted it read-write after each connection,
so host-side changes before the read-only remount cannot be excluded. No pen
files were deliberately modified, deleted, repaired or formatted. The volume
remained read-only after the comparison.

## F110 registration and inventory investigation

The original SDK 2.0 sample supports two distinct pen protocols. For F110
(`18F*`), its registration stores the selected peripheral identity locally;
the inspected registration path does not send a separate registration packet.
The [NeoStudio user guide](https://userguide.neostudio.io/) describes turning
the pen on, registering and selecting it, but does not document these wire
commands; its data-sync guide describes app-to-cloud synchronization.

The legacy SDK subscribes to live, state, ready and password notifications.
On discovery of `18F5/2AB2`, it asks the sample to send accepted notebook
IDs. The sample loads `note_support_list.plist`, installs notebook definition
archives, adds section 3/owner 27/notebook 625, and sends catalog-derived
type-1/type-2 filters. The SDK also exposes a type-3 all-notebooks filter.
The monitor now sends that latter filter on connection; unlike the sample's
catalog list, its effect on this F110 is unverified. This avoids restricting
the user's unknown paper to the sample application's notebook IDs.

After a legacy `2AB0` status notification, the sample compares pen time and
timezone with the host and uses `2AB1` to write time and operating settings
when necessary. The monitor implements this only when all required settings
fields are present. It follows the SDK's color flag and hover value of 2,
preserves the other reported settings, and zeroes reserved bytes. The SDK
adds daylight-saving offset to an offset that already includes it; the monitor
uses the actual current timezone offset instead. No clock write occurs without
the required status. An acknowledgement does not prove the setting took effect.
The sample's manual “Pen Status” action calls `setPenState`, which writes
settings rather than reading a status characteristic; its no-status branch
leaves some fields uninitialized. The monitor does not send that packet blindly.

The SDK's explicit `offlineOnOff` setting belongs to its newer `19F*` protocol;
no equivalent F110 setting was established in the inspected legacy structures.
Paper definitions are used by the sample to build its selective filter and
interpret pages; they are not required to construct the SDK's all-notebooks
command or decode the raw inventory IDs. Whether the all-notebooks mode
enables recording for a particular paper on this firmware is unknown.

The monitor requests an inventory with `18F2/2AC1 = 00` after the filter write
is acknowledged and the `2AC2` notification subscription is confirmed. It
reports section, owner and notebook IDs and distinguishes partial, complete
and timed-out responses. Unlike the original sample, it does not wait for a
status notification before requesting the list; Refresh permits another request.
It does not use the legacy list parser, which can automatically delete data
for certain seal-section entries. No offline strokes, deletion, reset or firmware
operations are requested. To avoid missing early ready or password notifications,
the monitor waits for its requested subscriptions to be confirmed before
writing the filter; the original sample schedules it during discovery.

**Hardware result:** Three F110 CLI attempts connected and read firmware
`1.05.0158`. In each, CoreBluetooth acknowledged the all-notebooks filter and
the list request, but no inventory packet arrived before the 15-second timeout.
The final attempt confirmed all requested live, state, ready, offline and
password subscriptions before writing the filter. No ready request, status or
password request arrived in these tests. No clock/settings packet or PIN was
sent. The result is **inventory unavailable**, not an empty inventory; the
cause remains unknown.

Build 4 compiles and its app bundle verifies as ARM64. Twelve standalone
protocol checks pass, including packet decoding and subscription ordering.
`swift test --disable-xctest` remains blocked by the selected Command Line
Tools' missing `Testing` module. Hardware clock synchronization, filter effect
and inventory decoding remain unverified.

## Windows Protocol V1 and Bluetooth Classic investigation

The following unmodified reference repositories were cloned with their
original `origin` remotes:

* [Windows F110 application](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/)
  at `366577f360eefb81a87ecc5fdc56ddbb84ddfc08`.
* [Original iOS SDK 2.0](references/IOS-SDK2.0/) at
  `c595710361c4627881a8fc0d6435a67a148c52a6`.

### Transport and initialization

The Windows [Bluetooth adapter](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/Neosmartpen.Net/Neosmartpen/Net/Bluetooth/BluetoothAdapter.cs)
uses Bluetooth **Classic RFCOMM Serial Port**, not BLE GATT. The application
selects its [Protocol V1 implementation](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/Neosmartpen.Net.Protocol.v1/Neosmartpen/Net/Protocol/v1/PenCommV1.cs)
for the F110. It pairs through Windows and opens the Serial Port service. Its
adapter removes an existing Windows pairing before reconnecting; that behavior
was not used or copied.

The V1 stream uses length-framed packets, separate from the iOS SDK's `18F*`
GATT characteristics. The Windows pen-on handler responds to command `01`
with `02` and clock command `03`. A password challenge may follow; status
`25` is treated as authentication success. The demo then sends the
all-notebooks filter, requests an offline notebook list, and requests status.
The Windows implementation automatically tries a default password. Its V1
callback documentation warns that reaching the retry limit deletes all data
in the pen; do not guess a PIN or reproduce automatic attempts.

NeoSmartpenMac and the iOS SDK use CoreBluetooth and GATT for their legacy
path. NeoLegacyKit currently implements only that BLE path. Its acknowledged
GATT writes did not produce the expected ready, status or list notifications.
The Windows code demonstrates a different, working candidate transport; its
commands cannot simply be written to the BLE characteristics.

The newly cloned iOS sample at `c595710` calls `setAllNoteIdList` in its
initialization callback. The older `b745657` sample examined above instead
calls the catalog-based filter; the earlier finding applies to that revision.
Neither establishes which transport this physical F110 prefers.

### Physical F110 observations

macOS has a paired Classic device named `NWP-F110` whose address matches the
USB snapshot's device address. Its cached SDP record lists Serial Port UUID
`1101` on RFCOMM channel 5. A fresh asynchronous SDP query did not complete
within 30 seconds; using the cached record, a native IOBluetooth probe opened
the channel and received a V1 `01` pen-on packet. The reported macOS device
class was `0x2500`; the Windows agent compares against `0x0500`, so that
comparison must not be copied blindly across platforms.

A second, temporary probe sent the SDK-style `02` ready response and `03`
clock synchronization. The pen returned `04` and a `0D` password request.
No PIN was sent or guessed; no status or inventory was received. The clock
command was sent, but its effect was not independently verified. No notebook
filter, offline transfer, deletion, reset or firmware command was sent in
this Classic test. A password request alone does not establish whether the
pen has a custom PIN.

**Conclusion:** Classic RFCOMM and V1 framing are confirmed on this physical
F110, and the missing transport was a fundamental omission in NeoLegacyKit.
The remaining authentication and offline inventory are not yet verified.
The next step is a native Classic backend with explicit, secure PIN entry and
non-destructive inventory; retain the existing BLE backend for other pens.
The SDP timeout and appropriate cache fallback require further investigation.

### Classic authentication and inventory follow-up

The user subsequently approved erasing the pen to start fresh. The pen
reported zero failed PIN attempts and a reset threshold of 11. Two separate
Classic sessions each sent the SDK's default PIN once; both received a
40-byte V1 `25` status response, which the Windows implementation treats
as authenticated. Each response reported a raw used-memory value of 1; the
battery field reported 100 in one session and 90 in the other. The user heard
two beeps during the attempts; their meaning has not been verified.

After authentication, each session sent the all-notebooks filter and an
inventory request. The `46` response had final status `01`, a notebook count
of zero and 40 trailing zero bytes. Thus the V1 inventory reports no offline
notebooks; it does not prove that the pen's entire memory or settings were
factory-reset. Both sessions also sent the clock synchronization command.

No deletion or factory-reset command was sent. A complete factory-reset
procedure for this F110 has not been verified. This authentication result
supersedes the earlier Classic PIN blocker; it does not validate the BLE
backend or constitute offline stroke retrieval.

### Offline data and safety

Windows requests the V1 offline list with command `45` and receives `46`.
Offline transfer uses separate file-info and chunk/acknowledgement messages;
the [serializer](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/Neosmartpen.Net.Protocol.v1/Neosmartpen/Net/Protocol/v1/OfflineDataSerializer.cs)
assembles indexed chunks. Its
[parser](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/Neosmartpen.Net.Protocol.v1/Neosmartpen/Net/Protocol/v1/OfflineDataParser.cs)
expects a 64-byte footer, `LN` records and eight-byte dots, including pressure,
coordinates and time deltas. It applies a paper filter and substitutes the
stroke end time for the final dot; it should not be assumed lossless.

Do not run the Windows sample against valuable pen data: its
[offline worker](references/Windows-Interface-for-Interacting-with-Neo-SmartPen-NWP-F110/Neosmartpen.Net.Protocol.v1/Neosmartpen/Net/Protocol/v1/OfflineWorker.cs)
can issue a section-4 deletion request after a transfer result, including a
failed result, and its parser deletes local intermediate files.

### Licensing

The Windows application repository contains no identified project license;
do not incorporate its code without establishing rights. The
[official historical Windows SDK](https://github.com/NeoSmartpen/Windows-SDK2.0/tree/d1fb24d34bf6aea711c3d2bbb4c6816da47df42c)
contains a V1 implementation and a GPL-3.0 license; its README also describes
a separate commercial license. The iOS SDK includes GPL-3.0 and describes
commercial licensing. Any future reuse requires provenance, attribution and
license review, including the Windows binaries' separate dependencies. No
Windows application source was incorporated into NeoLegacyKit.
