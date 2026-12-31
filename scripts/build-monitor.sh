#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --product neo-legacy-monitor
binary="$(swift build --show-bin-path)/neo-legacy-monitor"
app=".build/Neo Legacy Monitor.app"
mkdir -p "$app/Contents/MacOS"
cp MonitorInfo.plist "$app/Contents/Info.plist"
cp "$binary" "$app/Contents/MacOS/neo-legacy-monitor"
python3 scripts/bundle-notebook-covers.py "$app"
rm -rf "$app/Contents/Resources/NotebookChrome" "$app/Contents/Resources/NotebookCovers"
codesign --force --sign - "$app"
echo "Built $app"
