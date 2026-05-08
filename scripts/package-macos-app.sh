#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$("$ROOT_DIR/scripts/build-macos-app.sh")"
DIST_DIR="$ROOT_DIR/dist"
ARCHIVE="$DIST_DIR/ApiMan.app.zip"

mkdir -p "$DIST_DIR"
rm -f "$ARCHIVE"

(
  cd "$(dirname "$APP_DIR")"
  ditto -c -k --keepParent "$(basename "$APP_DIR")" "$ARCHIVE"
)

echo "$ARCHIVE"
