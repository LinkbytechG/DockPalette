#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
configuration="${1:-release}"
if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
    echo "Usage: scripts/build.sh [release|debug]" >&2
    exit 2
fi
swift build --scratch-path build/swift -c "$configuration"
binary_dir="$(swift build --scratch-path build/swift -c "$configuration" --show-bin-path)"
bundle_dir="$project_dir/build/DockPalette.app"
mkdir -p "$bundle_dir/Contents/MacOS" "$bundle_dir/Contents/Resources"
cp "$binary_dir/DockPalette" "$bundle_dir/Contents/MacOS/DockPalette"
cp Resources/Info.plist "$bundle_dir/Contents/Info.plist"
swift scripts/GenerateIcon.swift "$project_dir/build"
iconutil -c icns "$project_dir/build/AppIcon.iconset" -o "$bundle_dir/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier local.jacky.DockPalette "$bundle_dir"
codesign --verify --strict "$bundle_dir"
echo "Built: $bundle_dir"
