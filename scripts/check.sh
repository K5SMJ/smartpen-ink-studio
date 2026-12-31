#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc Sources/NeoLegacyKit/*.swift \
  Tests/NeoLegacyKitTests/ProtocolChecks.swift \
  Tests/NeoLegacyKitTests/HandwritingChecks.swift Checks/main.swift \
  -o .build/neo-legacy-checks
.build/neo-legacy-checks "$@"
