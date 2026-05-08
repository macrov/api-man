#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_EXEC="$ROOT_DIR/macos/ApiMan/.build/ApiMan.app/Contents/MacOS/ApiMan"

pkill -f "$APP_EXEC" 2>/dev/null || true
APP_DIR="$("$ROOT_DIR/scripts/build-macos-app.sh")"

open -n "$APP_DIR"
sleep 0.5
osascript -e 'tell application id "dev.apiman.ApiMan" to activate' >/dev/null 2>&1 || true
echo "Opened $APP_DIR"
