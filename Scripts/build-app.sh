#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
temp_dir=$(mktemp -d)
trap 'rm -rf "$temp_dir"' EXIT

swift build -c release
binary_dir=$(swift build -c release --show-bin-path)
app="$temp_dir/拾贴.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$temp_dir/AppIcon.iconset"
cp "$binary_dir/ClipShelf" "$app/Contents/MacOS/ClipShelf"

swift Scripts/AppIcon.swift "$temp_dir/icon.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$temp_dir/icon.png" --out "$temp_dir/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$temp_dir/icon.png" --out "$temp_dir/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$temp_dir/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
    <key>CFBundleDisplayName</key><string>拾贴</string>
    <key>CFBundleExecutable</key><string>ClipShelf</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>local.clipshelf.app</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>拾贴</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
mkdir -p dist
ditto "$app" "dist/拾贴.app"
printf '%s\n' "$PWD/dist/拾贴.app"
