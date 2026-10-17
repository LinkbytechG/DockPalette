#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
configuration="${1:-release}"
if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
    echo "Usage: scripts/build.sh [release|debug]" >&2
    exit 2
fi
# Synced folders such as Synology Drive (~/Library/CloudStorage) tag every file with Finder and
# File Provider attributes, which codesign rejects. Build outside the project unless told otherwise.
build_root="${DOCKPALETTE_BUILD_DIR:-$HOME/Library/Caches/DockPalette}"
build_root="${build_root/#\~/$HOME}"
[[ "$build_root" == /* ]] || build_root="$project_dir/$build_root"
scratch_path="$build_root/swift"
swift build --scratch-path "$scratch_path" -c "$configuration"
binary_dir="$(swift build --scratch-path "$scratch_path" -c "$configuration" --show-bin-path)"
bundle_dir="$build_root/DockPalette.app"
# Start from an empty bundle so files dropped from the project do not linger inside the app.
rm -rf "$bundle_dir"
mkdir -p "$bundle_dir/Contents/MacOS" "$bundle_dir/Contents/Resources"
cp "$binary_dir/DockPalette" "$bundle_dir/Contents/MacOS/DockPalette"
cp Resources/Info.plist "$bundle_dir/Contents/Info.plist"
swift scripts/GenerateIcon.swift "$build_root"
iconutil -c icns "$build_root/AppIcon.iconset" -o "$bundle_dir/Contents/Resources/AppIcon.icns"
# codesign refuses bundles carrying com.apple.FinderInfo or resource forks; clear any that were copied in.
xattr -cr "$bundle_dir"
# An ad-hoc signature changes with every build, so macOS forgets the Accessibility grant each time.
# Set SIGN_IDENTITY to a local or Apple Development certificate to keep the grant across rebuilds.
sign_identity="${SIGN_IDENTITY:--}"
codesign --force --sign "$sign_identity" --identifier local.jacky.DockPalette "$bundle_dir"
codesign --verify --strict "$bundle_dir"
# Refresh a Finder alias in the project so the output folder is one double-click away, even after the cache is cleared.
if [[ "$build_root" != "$project_dir" && "$build_root" != "$project_dir"/* ]]; then
    swift scripts/MakeAlias.swift "$build_root" "$project_dir/构建产物" \
        || echo "Warning: could not create the 构建产物 alias in $project_dir" >&2
fi
echo "Built: $bundle_dir"
