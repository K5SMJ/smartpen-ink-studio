# SmartPen Ink Studio development instructions

SmartPen Ink Studio is a local-first smartpen notebook application. Use American spelling ("color"). macOS is the current target. Keep the existing native interface and Classic F110 backend working. Other pens are experimental and stay behind `Sources/InkStudioNeo`.

- Start with the [Phase 06 final report](docs/research/PHASE-06-FINAL-REPORT.md): code map, invariants and pitfalls.
- KISS: avoid unnecessary abstractions, rewrites, permanent UI clutter and framework migrations.
- Keep diagnostics directly accessible. Use contextual information and warnings, not hidden controls or false error messages.
- Preserve raw handwriting, page IDs, coordinates, pressure, timing and stroke boundaries; edits and export selections are non-destructive.
- Never send explicit pen deletion, firmware flashing, calibration or reset commands during development. Acknowledgments may themselves consume pen data: establish durable local archival and document uncertainty before changing transfer behavior.
- Do not commit credentials, personal writing, raw user logs, proprietary APKs, firmware or unlicensed paper assets.
- Preserve upstream notices and GPL obligations.
- Verify changes with appropriate tests and report real-device verification separately from inferred behavior. Do not claim hardware testing that did not occur.
- Keep portable data formats and core logic independent of OS APIs where practical; do not rewrite the working macOS app just to anticipate Windows.
- Maintain a concise status, known limitations and release blockers. Historical investigations belong in docs/research after privacy review.
- Phase 04 is migration, reliability and release preparation; Phase 05 is non-destructive editing and export.
- Verify with `scripts/check.sh` and `scripts/build-app.sh`; keep `docs/status.md` current.
