#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
# ARCH=x86_64 runs the checks as Intel code (under Rosetta on Apple Silicon).
target="${ARCH:-$(uname -m)}-apple-macosx13.0"
swiftc -target "$target" Sources/InkStudioKit/*/*.swift \
  Tests/InkStudioKitTests/ProtocolChecks.swift \
  Tests/InkStudioKitTests/HandwritingChecks.swift \
  Tests/InkStudioKitTests/PenSelectionChecks.swift Checks/main.swift \
  -o .build/ink-studio-checks
.build/ink-studio-checks "$@"
swiftc -target "$target" -parse-as-library Sources/InkStudio/SelectionKeys.swift Checks/SelectionKeyChecks.swift \
  -o .build/selection-key-checks
.build/selection-key-checks
# Experimental pens: simulated packets through Neo's SDK.
swift run --triple "$target" InkStudioNeoChecks
