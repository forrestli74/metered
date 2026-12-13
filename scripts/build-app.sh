#!/bin/bash
# Builds a runnable, ad-hoc signed menu bar app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/metered.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

cp .build/release/metered "$APP/Contents/MacOS/metered"
cp scripts/Info.plist "$APP/Contents/Info.plist"

mkdir -p "$APP/Contents/Resources"
swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "$PWD/$APP"
