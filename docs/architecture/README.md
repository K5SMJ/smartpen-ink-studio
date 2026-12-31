# Architecture

Target boundaries, not a mandated immediate module rename:

- Core: notebook/page identity, raw and decoded strokes, geometry, timing, archival, deduplication and export selections.
- Device adapters: Classic V1 (F110), USB import and future BLE/other backends.
- macOS app: SwiftUI, OS-specific Bluetooth, Keychain, storage, OCR and media services.
- Diagnostics: accessible in the existing device interface; separate technical logs from everyday status.

Document and version the archive format after inspecting the existing implementation. Preserve original files and full precision. Keep playback/export edits separate from original handwriting. Create synthetic portable decoder fixtures.

A future Windows implementation can replace OS-specific services; a web viewer can consume a portable archive. Neither is currently supported. Keep current package structure until migration tests establish a safe refactor.
