#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc Sources/InkfolioKit/*/*.swift \
  Tests/InkfolioKitTests/ProtocolChecks.swift \
  Tests/InkfolioKitTests/HandwritingChecks.swift Checks/main.swift \
  -o .build/inkfolio-checks
.build/inkfolio-checks "$@"
