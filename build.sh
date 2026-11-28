#!/bin/bash
# Собирает build/Notchius.app и подписывает локально (ad-hoc) с песочницей.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Notchius"

APP=build/Notchius.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Notchius"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - --options runtime \
  --entitlements Resources/Notchius.entitlements "$APP"

echo "Готово: $APP"
