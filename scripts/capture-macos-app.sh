#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="${1:-/tmp/apiman-window.png}"
APP_DIR="$("$ROOT_DIR/scripts/build-macos-app.sh")"
APP_EXEC="$APP_DIR/Contents/MacOS/ApiMan"
LOG_FILE="${OUTPUT}.log"
CAPTURE_ERROR="${OUTPUT}.screencapture.err"

find_app_pid() {
  pgrep -f "$APP_EXEC" | head -1 || true
}

find_window_id() {
  local pid="$1"
  swift -e 'import CoreGraphics; let pid = Int32(CommandLine.arguments[1])!; let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], CGWindowID(0)) as? [[String: Any]] ?? []; for window in windows { if let ownerPID = window[kCGWindowOwnerPID as String] as? Int32, ownerPID == pid, let layer = window[kCGWindowLayer as String] as? Int, layer == 0, let number = window[kCGWindowNumber as String] as? Int, let bounds = window[kCGWindowBounds as String] as? [String: Any], let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double, width > 200, height > 200 { print(number); break } }' "$pid"
}

wait_for_window_id() {
  local pid="$1"
  local window_id=""

  for _ in $(seq 1 80); do
    window_id="$(find_window_id "$pid")"
    if [[ -n "$window_id" ]]; then
      echo "$window_id"
      return 0
    fi
    sleep 0.25
  done

  return 1
}

self_capture_fallback() {
  pkill -f "$APP_EXEC" 2>/dev/null || true
  rm -f "$OUTPUT" "$LOG_FILE"

  API_MAN_CAPTURE_PATH="$OUTPUT" API_MAN_EXIT_AFTER_CAPTURE=1 "$APP_EXEC" >"$LOG_FILE" 2>&1 &
  APP_PID="$!"

  for _ in $(seq 1 80); do
    if [[ -s "$OUTPUT" ]]; then
      wait "$APP_PID" 2>/dev/null || true
      echo "$OUTPUT"
      exit 0
    fi

    if ! kill -0 "$APP_PID" 2>/dev/null; then
      break
    fi

    sleep 0.25
  done

  cat "$LOG_FILE" >&2 || true
  echo "ApiMan self-capture did not produce $OUTPUT" >&2
  exit 1
}

rm -f "$OUTPUT" "$LOG_FILE" "$CAPTURE_ERROR"

APP_PID="$(find_app_pid)"
if [[ -z "$APP_PID" ]]; then
  "$ROOT_DIR/scripts/run-macos-app.sh" >/dev/null
  APP_PID="$(find_app_pid)"
fi

if [[ -z "$APP_PID" ]]; then
  echo "ApiMan is not running and could not be launched." >&2
  exit 1
fi

WINDOW_ID="$(wait_for_window_id "$APP_PID" || true)"
if [[ -z "$WINDOW_ID" ]]; then
  echo "No visible ApiMan window was found for pid $APP_PID." >&2
  exit 1
fi

if screencapture -x -l "$WINDOW_ID" "$OUTPUT" 2>"$CAPTURE_ERROR" && [[ -s "$OUTPUT" ]]; then
  rm -f "$CAPTURE_ERROR"
  echo "$OUTPUT"
  exit 0
fi

cat "$CAPTURE_ERROR" >&2 || true
echo "macOS Screen Recording permission is required for screencapture." >&2

if [[ "${API_MAN_CAPTURE_FALLBACK_SELF:-0}" == "1" ]]; then
  self_capture_fallback
fi

exit 1
