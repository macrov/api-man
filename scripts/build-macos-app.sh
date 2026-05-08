#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PACKAGE_DIR="$ROOT_DIR/macos/ApiMan"
APP_DIR="$PACKAGE_DIR/.build/ApiMan.app"
EXECUTABLE="$PACKAGE_DIR/.build/debug/ApiMan"
INFO_PLIST="$PACKAGE_DIR/Support/Info.plist"

cd "$PACKAGE_DIR"
swift build >&2

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/ApiMan"
chmod +x "$APP_DIR/Contents/MacOS/ApiMan"
cp "$INFO_PLIST" "$APP_DIR/Contents/Info.plist"

if [[ -f "$PACKAGE_DIR/Support/AppIcon.icns" ]]; then
  cp "$PACKAGE_DIR/Support/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

echo "$APP_DIR"
