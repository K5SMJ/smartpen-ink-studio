# Migration checklist

This repository is a documentation scaffold. Latest source and history must be migrated from the local workspace, not reconstructed from reports.

1. Back up the local working tree and existing handwriting archive. Inspect and commit outstanding Build 33 changes after tests.
2. Audit existing history, tracked files, notices, paper assets and secrets. Do not push unreviewed history or proprietary resources.
3. Preserve relevant source history (e.g. reviewed subtree extraction) and incorporate this documentation scaffold without discarding either history. Avoid force-pushing shared branches.
4. Start with the working package structure; rename user-facing app identity to Smartpen Inkfolio. Bundle ID proposal: com.k5smj.smartpen-inkfolio. Confirm safe migration of Application Support, settings and credentials before changing identifiers.
5. Ensure the app builds from a fresh clone without a proprietary APK dependency; use lawful assets or optional user-provided resources as appropriate.
6. Verify build, standalone checks, archival durability, first-run experience and device capture on macOS. Record actual results.
7. Review release blockers and distribution rights before making the repository public or publishing releases.

Source, tests, resources and scripts are intentionally not populated with dummy code. The local agent should migrate actual files into the repository.
