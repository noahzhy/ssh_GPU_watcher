#!/bin/zsh
set -e
cd "$(dirname "$0")"

APP="sshWatcher"

swiftc -O -target arm64-apple-macosx13.0 \
  -framework AppKit -framework SwiftUI -framework Combine -framework ServiceManagement \
  -o "$APP" Sources/*.swift

rm -rf "$APP.app"
mkdir -p "$APP.app/Contents/MacOS"
cp "$APP" "$APP.app/Contents/MacOS/$APP"
cp Info.plist "$APP.app/Contents/Info.plist"
mkdir -p "$APP.app/Contents/Resources"
cp AppIcon.icns "$APP.app/Contents/Resources/AppIcon.icns"
find "$APP.app" -type f -exec xattr -c {} \; 2>/dev/null || true

echo "Built: $(pwd)/$APP.app"
