#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc Sources/InkStudioKit/*/*.swift \
  Tests/InkStudioKitTests/ProtocolChecks.swift \
  Tests/InkStudioKitTests/HandwritingChecks.swift Checks/main.swift \
  -o .build/ink-studio-checks
.build/ink-studio-checks "$@"
swiftc -parse-as-library Sources/InkStudio/SelectionKeys.swift Checks/SelectionKeyChecks.swift \
  -o .build/selection-key-checks
.build/selection-key-checks
