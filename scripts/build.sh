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
# Start from an empty bundle so files dropped from the project do not linger inside the app.
rm -rf "$bundle_dir"
mkdir -p "$bundle_dir/Contents/MacOS" "$bundle_dir/Contents/Resources"
cp "$binary_dir/DockPalette" "$bundle_dir/Contents/MacOS/DockPalette"
cp Resources/Info.plist "$bundle_dir/Contents/Info.plist"
swift scripts/GenerateIcon.swift "$project_dir/build"
iconutil -c icns "$project_dir/build/AppIcon.iconset" -o "$bundle_dir/Contents/Resources/AppIcon.icns"
# An ad-hoc signature changes with every build, so macOS forgets the Accessibility grant each time.
# Set SIGN_IDENTITY to a local or Apple Development certificate to keep the grant across rebuilds.
sign_identity="${SIGN_IDENTITY:--}"
codesign --force --sign "$sign_identity" --identifier local.jacky.DockPalette "$bundle_dir"
codesign --verify --strict "$bundle_dir"
echo "Built: $bundle_dir"
