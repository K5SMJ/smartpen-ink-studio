# Phase 00: Neo smartpen N2 technical audit

Date: 2026-12-29

## Executive summary

**Recommendation:** first build a small, standalone, explicitly non-destructive F110
offline-retrieval utility, with a modern Swift communication/decoding core and fixture
tests; integrate that core behind a backend boundary in Open Smart Pen only after
the raw data has been independently validated. Use the existing legacy code and
original SDK sample as references, subject to a licensing review. Do not run either
existing application against the valuable pen as-is.

The NeoSmartpenMac README explicitly identifies the N2 **NWP-F110**, but its sample
only wires live events; it does not implement the offline delegate. Its library
contains transfer machinery, not a complete ready-to-use offline capture pipeline.
The original SDK 2.0 sample supplies a decoder missing from that macOS sample.
The SDK 3.0 supported-model list calls out N2 **F120/F121**, not F110, and its
discovery and transfer paths differ from the legacy path. N2 branding alone is not
evidence of protocol interchangeability.

**Critical safety finding:** Open Smart Pen's default is to delete offline notes
after a successful publish, including a local-only publish. Legacy PenLib also
requests deletion for a special section while listing. Neither behavior meets this
project's non-destructive default. The pen was not contacted during this audit.

**Confidence:** source and tool-output findings below are verified at the commits
listed; F110 behavior, data completeness, pen clock accuracy, and modern hardware
compatibility are not hardware-verified.

## Repository initialization

Both forks were created using the existing authenticated GitHub account; `gh` was
not installed, so the existing Git credential helper and GitHub API were used. Both
forks were created with all branches, cloned with normal history, and configured
with fetch/push remotes:

| Repository | Initial branch and commit | `origin` | `upstream` |
|---|---|---|---|
| [opensmartpen](opensmartpen/) | `main`, `f7310dae2e6bd2002eb1762bfacfad21d157c870` | https://github.com/K5SMJ/opensmartpen.git | https://github.com/opensmartpen/opensmartpen.git |
| [NeoSmartpenMac](NeoSmartpenMac/) | `master`, `b11b9c6fcfd44438e7105e2fad4ebe7e0f2ede6b` | https://github.com/K5SMJ/NeoSmartpenMac.git | https://github.com/StudioProcess/NeoSmartpenMac.git |

Remote branch heads matched their upstream counterparts at initialization. Open
Smart Pen tags: `v0.2.0`, `v0.2.1`, `v0.2.2`, `v0.3.0`, `v0.3.1`,
`v0.4.0`, `v0.4.1`; NeoSmartpenMac: no tags. These are Git tags, not a claim
that each has a GitHub Release. Both worktrees remain clean. No parent repository,
submodule, source change, commit, or push was created.

## Environment and baseline

| Item | Observed result |
|---|---|
| OS / CPU | macOS 27.3.1, build 26C91; `arm64` |
| Apple tools | Command Line Tools selected; `xcodebuild` cannot run without full Xcode; macOS SDK 26.2 |
| Compiler | Apple Swift 6.2.4, clang 17.0.0; CMake 4.4.3; Git 2.50.1 |
| Open Smart Pen core | `swift build --target OpenSmartPenCore`: **passed** |
| Open Smart Pen executable | `swift build --product opensmartpen`: **passed** as a SwiftPM product; not packaged, launched, signed, or hardware-tested |
| Open Smart Pen tests | `swift test --filter StrokeAssemblerTests`: **failed before tests ran**, `no such module 'XCTest'` under CLT |
| PenLib / PenTest | `xcodebuild` attempts for both: **blocked** because full Xcode is absent; no legacy tests were run |
| PenTest manifest | `swift package dump-package`: **failed**, implicit Swift tools 3.1 is unsupported by installed Swift |

Builds used a session-local scratch directory. The first SwiftPM test attempt failed
because Git's `safe.bareRepository=explicit` rejects SwiftPM's bare cache; the
retry allowed bare repositories **only for that process** and did not change Git
configuration. SwiftPM resolved dependencies and linked the app while building
tests, but XCTest was unavailable. The executable and core builds then passed
separately. Observed warnings included SDK 3.0's deprecated iOS 10 deployment
declaration, two unnecessary `try?` warnings in Open Smart Pen telemetry, and
SwiftPM's deprecated `--skip-update` flag. No source was changed to address them.

The project's [build instructions](opensmartpen/app/README.md) require full Xcode
and Swift 6.4 and say CLT alone only builds the core. This machine also built the
executable product with Swift 6.2.4; that observation does **not** establish a
functional app, complete release build, or supported replacement for the documented
toolchain. The test target covers domain, store, routing, UI image, and other logic,
but does not demonstrate F110 communication.

## Open Smart Pen: architecture and data path

The [Swift package](opensmartpen/app/Package.swift) separates Foundation-oriented
`OpenSmartPenCore`, SwiftUI `OpenSmartPenUI`, the executable's SDK and lifecycle
wiring, and design fixtures. The executable pins NeoLAB `NISDK3` **1.1.5**
(`a53a01ec43a36f3eaad22d73d31f67672349fc08` in
[Package.resolved](opensmartpen/app/Package.resolved)), Sparkle, and OpenTelemetry.

* [PenSession](opensmartpen/app/Sources/OpenSmartPen/PenSession.swift) owns SDK
  discovery, Bluetooth authorization handling, pairing/identity, reconnect and
  sleep handling, then creates a [PenConnection](opensmartpen/app/Sources/OpenSmartPen/PenConnection.swift)
  per connected pen. Authorization requests are tied to scanning.
* Once authorized, PenConnection requests version/settings, sets the pen clock,
  subscribes to notes and requests the offline notebook list. It drains notebooks
  one at a time with `deleteOnFinished` set to false, receives SDK events, maps
  each batch, and publishes completed notebook pages. It also forwards live dots.
* [SDKMapping](opensmartpen/app/Sources/OpenSmartPen/SDKMapping.swift) maps the
  SDK's section, owner, note and page into `PageID`; offline strokes get their SDK
  down time and cumulative point deltas. [StrokeAssembler](opensmartpen/app/Sources/OpenSmartPenCore/StrokeAssembler.swift)
  assembles live down/move/up events and flushes an incomplete stroke.
* [Models](opensmartpen/app/Sources/OpenSmartPenCore/Models.swift) and
  [stroke-format.md](opensmartpen/docs/stroke-format.md) describe per-page,
  append-only JSONL: epoch-ms start/end; ordered `[x,y,force,dt,tiltX,tiltY,twist]`
  samples; source, pen and firmware. Coordinates are Ncode cells, force is
  normalized, and `dt` is integer milliseconds. Raw file paths encode the surface,
  a generated physical-copy ID and page.
* [PageRouter](opensmartpen/app/Sources/OpenSmartPenCore/PageRouter.swift) applies
  copy heuristics and intentionally drops a one-point, zero-duration speck on a
  previously unknown surface. [RawStore](opensmartpen/app/Sources/OpenSmartPenCore/RawStore.swift)
  groups and sorts strokes within an append by start time and deduplicates by point
  count, first/last coordinates and a 500 ms start window. Arrival order across
  appends is not guaranteed chronological. These heuristics and format rounding
  mean the present pipeline is not automatically a lossless evidence archive.

The UI already uses an app-owned pen abstraction, but discovery and session
handling are concretely tied to `PenFinder`, `PenController` and NISDK3. A backend
boundary should return app-owned identity, stroke, progress, failure and capability
values while retaining the existing NISDK3 backend unchanged. Offline import needs
an explicit success/failure result and stable import identity, not merely a set of
pages.

### SDK 3.0 versus the legacy protocol

The pinned [SDK 3 README](https://github.com/NeoSmartpen/iOS-SDK3.0/blob/a53a01ec43a36f3eaad22d73d31f67672349fc08/README.md)
lists N2 F120/F121, not F110. Its
[discovery constants](https://github.com/NeoSmartpen/iOS-SDK3.0/blob/a53a01ec43a36f3eaad22d73d31f67672349fc08/NISDK3/Classes/Common/Global.swift)
and finder use the newer `19F1` / 128-bit services; its offline implementation
uses framed SDK2-style requests and handles compressed and uncompressed payloads.
The legacy source separately defines `18F1`, `18F2`, and `18F3` services and
characteristics as well as `19F0`/`19F1` paths:
[NeoPenService.h](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NeoPenService.h).
PenLib selects between paths based on discovered service IDs. This is strong
source evidence that compatibility cannot be assumed; the precise service and
firmware path of the particular pen remains to be verified safely.

## NeoSmartpenMac and original SDK 2.0

[NeoSmartpenMac's README](NeoSmartpenMac/readme.txt) identifies F110 support and
states PenLib is based on NeoLAB SDK 2.0 commit
[`b745657e59faa11a930329f8189e0b03b9a700be`](https://github.com/NeoSmartpen/IOS-SDK2.0/tree/b745657e59faa11a930329f8189e0b03b9a700be).
That original revision was inspected independently.

### What the macOS source actually provides

* Objective-C `NJPenCommManager` uses CoreBluetooth discovery and services;
  `NJPenCommParser` handles live packets, settings, offline lists and transfer.
  Protocol structs, a notebook/paper manager, utility classes and `NJNode` are
  separate dependencies. The sample registers live, status and password delegates
  and broadcasts events through Kitura; it **does not register an offline delegate
  or request offline notes**: [main.swift](NeoSmartpenMac/PenTest/Sources/main.swift).
* The legacy list contains a packed section/owner ID and notebook IDs. Listing
  filters section/owner through known-paper metadata; unknown notebooks can be
  omitted. Requesting a notebook uses the list and the offline transfer service.
  Slices are assembled into packets, acknowledged and collected as a file.
* On completion the library writes `Documents/OfflineFile/offlineFile.zip`,
  opens its first entry with ZipZap, and passes the decompressed bytes to
  `parseOfflinePenData:` on the delegate. The library's old full decoder is inside
  `#if 0`, and the macOS sample has no implementation of that delegate. Therefore
  the repository alone does not demonstrate a working end-to-end offline export.
  See [list and transfer implementation](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NJPenCommParser.m).
* The separate newer SDK2-style packet path uses zlib and passes decompressed
  payloads to `parseSDK2OfflinePenData:`. In the inspected legacy parser its
  uncompressed branch acknowledges without delivering the payload to the delegate.
  This is a source limitation, not proof the F110 uses that path.
* The sample does not need its web server, browser client, Kitura or WebSocket to
  communicate with a pen. Firmware-update, voice and paper-rendering portions are
  also not inherently necessary for an offline retriever, although existing code
  has compile-time and runtime coupling that must be untangled.

The original [SDK 2.0 offline sample](https://github.com/NeoSmartpen/IOS-SDK2.0/blob/b745657e59faa11a930329f8189e0b03b9a700be/iOSSDK2.0_sample_code/n2sample/NJOfflineSyncViewController.m)
implements both delegate decoders. For the older file format, it reads the file
header at the end, extracts section/owner, notebook and page, iterates marked
stroke records, checks available byte counts and decodes dots. This establishes
that decoding source exists, not that it is production-ready or that this Mac
sample currently uses it. Its filters, page handling and long-stroke splitting
must not be treated as lossless without tests.

### Data and time fidelity

The old packed structures contain a 64-bit stroke start and end, a dot count,
8-bit per-dot time delta and force, 16-bit integer x/y and 8-bit fractional x/y;
the file header includes packed owner/section, note, page and sub-ID.
See [format structs](NeoSmartpenMac/PenLib/PenLib/n2base/penComm/NeoPenService.h).
The original sample treats stroke start as Unix epoch milliseconds and forwards
point deltas. This supports millisecond-represented timing and up to 255 in one
stored delta, but does **not** prove actual pen-clock accuracy, sampling precision,
overflow/long-gap semantics, first-dot semantics, or that end time equals
start plus deltas for this pen. Preserve original start, end, each raw delta,
record order, and any uncertainty; verify against actual data before conversion.

Legacy x/y are reconstructed as integer plus `0.01 * fraction`. Existing helpers
can subtract paper offsets and normalize pressure using device-dependent maxima;
raw force, raw coordinates, calibration, and converted values should be kept
distinct. The old point checker can discard outliers; sample code can split long
strokes and adjust start times. Do not silently use those transformations for
archival capture. Original headers contain more information than the current
JSONL schema necessarily retains, including an independently recorded end time
and sub-ID. The modern SDK mapping instead computes offline end from deltas and
sets the first dot's delta to zero. JSONL rounds x/y to two decimals and force to
three; preserve raw evidence separately if exact reconstruction is required.

## Data safety: mandatory gate before any hardware use

1. **Open Smart Pen deletion is on by default.** `deleteFromPenAfterPublish`
   defaults to `true` in [Config.swift](opensmartpen/app/Sources/OpenSmartPenCore/Config.swift).
   After an offline note is transferred, [PenConnection](opensmartpen/app/Sources/OpenSmartPen/PenConnection.swift)
   calls `requestDeleteOfflineDataNote` on publish success. With no S3 bucket,
   [S3Sync](opensmartpen/app/Sources/OpenSmartPenCore/S3Sync.swift) returns success
   without uploading, so local-only operation can still delete pen memory. The UI
   toggle is **“Free the pen's memory once its pages are synced”**; merely avoiding
   cloud configuration is not a safety measure.
2. **Legacy automatic deletion:** `parseOfflineFileList:` calls
   `requestDelOfflineFile:` for `SEAL_SECTION_ID` 4 when that section/owner passes
   the paper-info filter. Registering an offline delegate can initiate listing.
   The command is present even though the PenTest sample does not register that
   delegate. Do not activate that path on the valuable pen.
3. **Potential loss on errors:** `ingestOffline` logs storage errors and returns
   an empty page set, while PenConnection counts received strokes independently
   and may publish that set and treat success as permission to delete. Whether a
   particular failure triggers deletion depends on subsequent publishing; this
   source-level risk requires an explicit failing-write regression test and a
   fail-closed design before hardware work.
4. The sample changes pen power settings on connection, and both codebases contain
   clock/settings or firmware-update capabilities. The new retrieval path must
   avoid reset, firmware update, deletion and unsolicited setting/clock writes.
   Even a transfer or acknowledgment could have undocumented device effects:
   non-destructive behavior is a requirement to verify, not a proven guarantee.
5. Before any future connection, review every command and automatic callback,
   use a separate disposable test pen/data set if possible, preserve immutable raw
   transfer bytes and metadata, validate complete durable writes and inventory
   counts, and obtain explicit approval. Avoid password retries that may reset a pen.

## Modernization, dependencies, and licensing

PenLib is an Objective-C static-library Xcode target, targets macOS 10.11 and
imports Foundation, CoreBluetooth, zlib, paper/voice/utility code and ZipZap.
The bundled [libZipZap.a](NeoSmartpenMac/PenLib/lib/libZipZap.a) is **x86_64
only**, verified by `lipo -info`; it cannot be linked into a native ARM64 target.
Its headers carry Pixelglow redistribution notices. Replace or rebuild it from
appropriately licensed source, or use a maintained ZIP reader; do not assume zlib
alone implements a ZIP archive reader. The old sample's Swift 3/4 settings and
obsolete SwiftPM manifest and server dependencies require migration. CoreBluetooth
authorization, entitlement/usage description, packaging and modern deployment
targets must be revalidated with full Xcode and Apple Silicon. No claim is made
that these are the only compiler errors: the projects could not be built here.

[Open Smart Pen](opensmartpen/LICENSE) is Apache-2.0; both
[NeoSmartpenMac](NeoSmartpenMac/LICENSE) and
[original SDK 2.0](https://github.com/NeoSmartpen/IOS-SDK2.0/blob/b745657e59faa11a930329f8189e0b03b9a700be/LICENSE)
have GPL-3.0 license files; SDK 3.0 also contains GPL-3.0 and is already linked
by the app. Preserve all upstream attribution and third-party notices. A Swift
translation or extraction does not automatically remove derivative-work or GPL
obligations; a separate process is not automatically a licensing exemption.
Confirm provenance, exact version/notice terms and distribution obligations with
qualified counsel before selecting a distribution/license strategy. This is not
legal advice.

## Architecture options

| Approach | Complexity / dependencies | Maintainability and tests | Licensing and risk |
|---|---|---|---|
| 1. Modernize PenLib and integrate | Medium initial port, high untangling cost: Objective-C, old project, paper stack and x86-only ZIP library | Reuses existing transport, but global singleton, unsafe list filtering/deletion and incomplete delegate make isolation and fixture testing harder | GPL and third-party provenance review; greatest risk of inheriting destructive or lossy behavior |
| 2. Port essential legacy functions to Swift package | Higher initial protocol/decoder work; CoreBluetooth plus maintained ZIP support | Best long-term isolation, bounds checking, value types, deterministic fixture tests and explicit backend capabilities | Translation can remain derivative; requires source/license review and careful fidelity checks |
| 3. Minimal standalone retriever first | Additional temporary integration step; narrowest immediate transport and persistence surface | Safest path to validate inventory, decoded data, clock and durable export before touching existing app; fixtures can become package tests | Same license considerations; standalone packaging alone does not eliminate GPL obligations |

**Recommended sequence:** option 3 first, designed around the reusable core of
option 2. Keep transport, raw archive and decoding separate, with deletion absent
or impossible in the initial utility. Preserve the existing SDK3 path as-is.
After fixture and hardware acceptance, add an app-owned backend interface,
adapt legacy data explicitly, and integrate behind a disabled-by-default feature
gate. Address existing routing, precision, deduplication and failure semantics
before claiming complete capture. Option 1 remains a useful reference or
comparison harness, not a safe drop-in.

## Proposed subsequent phases and acceptance gates

1. **Safety and fixture design:** review licensing and commands, define immutable
   raw transfer format, explicit operation allowlist, no deletion/setting writes,
   error propagation and recovery. Obtain synthetic and legally usable example
   packets, including malformed/truncated data and multiple paper IDs.
2. **Offline decoder:** implement bounded ZIP/file parsing and tests for identity,
   ordered strokes, raw coordinates/force, exact start/end and every point delta,
   long strokes, invalid packets, unknown sections and repeat imports. Compare
   against independently verified original sample output without adopting its
   lossy filters.
3. **Standalone transport:** implement and test discovery, authorization, listing,
   transfer, acknowledgments, retries, interruption and durable archival with
   mocked CoreBluetooth. Confirm behavior first using expendable hardware and
   data, then only with explicit approval on the valuable pen.
4. **Application integration:** preserve SDK3 behavior; add a capability-aware
   backend, disable destructive defaults for this workflow, propagate storage
   failures, and reconcile page/copy identity, order, repeat imports, precision,
   raw provenance and offline-only operation. Run existing and new tests on full
   Xcode and native ARM64, including supported-pen regression tests.
5. **Presentation/export:** derive editable vector output and animation from the
   archived records, maintaining a reversible link to the original data; test
   timing and ordering separately from capture.

## Outstanding questions

* Which service path, firmware, password state, battery and memory status does this
  exact F110 expose? Are ACKs or successful downloads ever destructive on it?
* Does its clock retain accurate time after long disuse, power loss or reconnect?
  What do delta overflow, first point and stored end time mean in real samples?
* Are all section/owner values, pages, sub-IDs and multiple physical copies
  distinguishable? What happens with unknown paper and files exceeding 1024 dots?
* What are the raw pressure range, calibration and exact ZIP variants for this
  firmware? Can all byte streams and metadata be exported without rounding?
* Can a full inventory and repeated download be reconciled byte-for-byte, across
  interruptions and app restarts, without deletion or duplication?
* Does the requested Xcode/Swift toolchain build and test both projects on ARM64,
  and can a signed app preserve Bluetooth grants? What licenses and notices apply
  to every redistributed component?

No hardware validation, implementation, refactoring or source push was performed
in Phase 00.
