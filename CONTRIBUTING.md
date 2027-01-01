# Contributing

Bug reports, ideas and pen compatibility reports are as welcome as code; use the issue forms. The most
needed help is trying an [experimental pen](docs/devices/README.md). Prefer small, testable changes that
preserve existing behavior.

- Read AGENTS.md and the architecture and device notes.
- Keep platform-neutral handwriting logic separate from operating-system services where practical.
- Add regression tests using synthetic or explicitly redistributable fixtures.
- Report the exact pen model, firmware, OS, app version and reproduction steps. Remove personal handwriting, device identifiers, PINs and sensitive logs before sharing.
- Never introduce deletion, firmware, calibration or reset commands as part of ordinary testing.
- Preserve upstream attribution and verify asset redistribution rights.
- Document actual hardware verification separately from simulated or static tests.

Build and check with the commands in [docs/release.md](docs/release.md).
