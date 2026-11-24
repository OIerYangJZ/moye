#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
APP="$PROJECT_ROOT/build/墨页.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$PROJECT_ROOT/build/module-cache"
if [[ ! -f Resources/Preview/vendor/katex.min.js ]]; then
  echo 'Missing vendored resources. Run Scripts/vendor.py after downloading the pinned archives.' >&2
  exit 1
fi
swiftc -swift-version 5 -O -module-name Moye \
  -module-cache-path "$PROJECT_ROOT/build/module-cache" \
  -target "$(uname -m)-apple-macosx14.0" \
  -framework AppKit -framework WebKit -framework UniformTypeIdentifiers \
  Sources/Moye/*.swift -o "$APP/Contents/MacOS/Moye"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Welcome.md "$APP/Contents/Resources/Welcome.md"
ditto Resources/Preview "$APP/Contents/Resources/Preview"
if [[ ! -f "$PROJECT_ROOT/build/AppIcon.icns" || Scripts/icon.swift -nt "$PROJECT_ROOT/build/AppIcon.icns" ]]; then
  swift -module-cache-path "$PROJECT_ROOT/build/module-cache" Scripts/icon.swift "$PROJECT_ROOT/build/AppIcon.iconset"
  iconutil -c icns "$PROJECT_ROOT/build/AppIcon.iconset" -o "$PROJECT_ROOT/build/AppIcon.icns"
fi
cp "$PROJECT_ROOT/build/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
plutil -lint "$APP/Contents/Info.plist"
echo "Built: $APP"
