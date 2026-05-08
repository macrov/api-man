#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/apiman-npm.XXXXXX")"
PREFIX_DIR="$TMP_DIR/prefix"
APP_INSTALL_DIR="$TMP_DIR/Applications"
SUPPORT_DIR="$TMP_DIR/Application Support/ApiMan"
APP_EXEC="$APP_INSTALL_DIR/ApiMan.app/Contents/MacOS/ApiMan"

cleanup() {
  pkill -f "$APP_EXEC" 2>/dev/null || true
  pkill -f "$TMP_DIR/Applications/ApiMan.app/Contents/MacOS/ApiMan" 2>/dev/null || true
  pkill -f "/private${TMP_DIR}/Applications/ApiMan.app/Contents/MacOS/ApiMan" 2>/dev/null || true
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

"$ROOT_DIR/scripts/package-macos-app.sh" >/dev/null
TGZ_NAME="$(npm pack --pack-destination "$TMP_DIR" --silent --ignore-scripts "$ROOT_DIR")"
TGZ_PATH="$TMP_DIR/$TGZ_NAME"

API_MAN_APP_INSTALL_DIR="$APP_INSTALL_DIR" \
API_MAN_SUPPORT_DIR="$SUPPORT_DIR" \
API_MAN_REQUIRE_NATIVE_INSTALL=1 \
npm install -g --prefix "$PREFIX_DIR" "$TGZ_PATH" >/dev/null

REAL_APP_EXEC="$(cd "$APP_INSTALL_DIR" && pwd -P)/ApiMan.app/Contents/MacOS/ApiMan"

BIN="$PREFIX_DIR/bin/api-man"

API_MAN_APP_INSTALL_DIR="$APP_INSTALL_DIR" API_MAN_SUPPORT_DIR="$SUPPORT_DIR" "$BIN" doctor --json >"$TMP_DIR/doctor.json"
node - "$TMP_DIR/doctor.json" "$APP_INSTALL_DIR" "$SUPPORT_DIR" <<'NODE'
const fs = require("node:fs");
const path = require("node:path");
const [doctorPath, installDir, supportDir] = process.argv.slice(2);
const doctor = JSON.parse(fs.readFileSync(doctorPath, "utf8"));
const expectedPath = fs.realpathSync(path.join(installDir, "ApiMan.app"));
const actualPath = fs.realpathSync(doctor.appPath);
const manifestPath = path.join(supportDir, "npm-native-app.json");
const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));

if (!doctor.installed) {
  throw new Error("Expected npm install to install the native app.");
}
if (doctor.ready !== true || !Array.isArray(doctor.issues) || doctor.issues.length !== 0) {
  throw new Error(`Expected doctor to report a ready install, got ${JSON.stringify(doctor.issues)}`);
}
if (!Array.isArray(doctor.actions) || !doctor.actions.some((action) => action.includes("api-man open"))) {
  throw new Error(`Expected doctor to include open guidance, got ${JSON.stringify(doctor.actions)}`);
}
if (actualPath !== expectedPath) {
  throw new Error(`Unexpected native app path: ${doctor.appPath}`);
}
if (doctor.packageVersion !== "0.1.0" || doctor.nativeAppVersion !== "0.1.0") {
  throw new Error(`Expected package/app version 0.1.0, got ${doctor.packageVersion}/${doctor.nativeAppVersion}`);
}
if (doctor.currentSchemaVersion !== 1 || doctor.storage.currentSchemaVersion !== 1) {
  throw new Error("Expected doctor to expose schema version 1.");
}
if (manifest.packageVersion !== "0.1.0" || manifest.nativeAppVersion !== "0.1.0" || manifest.schemaVersion !== 1) {
  throw new Error(`Unexpected install manifest: ${JSON.stringify(manifest)}`);
}
if (manifest.nativeAppSource !== "bundled-artifact") {
  throw new Error(`Expected npm install to use bundled artifact, got ${manifest.nativeAppSource}`);
}
if (fs.realpathSync(manifest.appPath) !== expectedPath) {
  throw new Error(`Manifest appPath mismatch: ${manifest.appPath}`);
}
if (!doctor.swiftAvailable) {
  throw new Error("Expected Swift to be available for source-built npm install check.");
}
NODE

pkill -f "/ApiMan.app/Contents/MacOS/ApiMan" 2>/dev/null || true
API_MAN_APP_INSTALL_DIR="$APP_INSTALL_DIR" API_MAN_SUPPORT_DIR="$SUPPORT_DIR" "$BIN" open --json >"$TMP_DIR/open.json"
node - "$TMP_DIR/open.json" "$APP_INSTALL_DIR" <<'NODE'
const fs = require("node:fs");
const path = require("node:path");
const [openPath, installDir] = process.argv.slice(2);
const opened = JSON.parse(fs.readFileSync(openPath, "utf8"));
const expectedPath = fs.realpathSync(path.join(installDir, "ApiMan.app"));
const actualPath = fs.realpathSync(opened.appPath);

if (opened.status !== "opened") {
  throw new Error(`Expected app to open, got ${opened.status}`);
}
if (actualPath !== expectedPath) {
  throw new Error(`Opened the wrong app path: ${opened.appPath}`);
}
NODE

APP_PID=""
for _ in $(seq 1 40); do
  APP_PID="$(pgrep -f "$REAL_APP_EXEC" | head -1 || true)"
  if [[ -n "$APP_PID" ]]; then
    swift "$ROOT_DIR/scripts/check-macos-window.swift" "$APP_PID"
    break
  fi
  sleep 0.25
done

if [[ -z "$APP_PID" ]]; then
  echo "Expected npm-installed ApiMan app to launch." >&2
  exit 1
fi

API_MAN_APP_INSTALL_DIR="$APP_INSTALL_DIR" API_MAN_SUPPORT_DIR="$SUPPORT_DIR" "$BIN" uninstall-app --json >"$TMP_DIR/uninstall.json"
node - "$TMP_DIR/uninstall.json" "$APP_INSTALL_DIR" "$SUPPORT_DIR" <<'NODE'
const fs = require("node:fs");
const path = require("node:path");
const [uninstallPath, installDir, supportDir] = process.argv.slice(2);
const result = JSON.parse(fs.readFileSync(uninstallPath, "utf8"));
const appPath = path.join(installDir, "ApiMan.app");
const manifestPath = path.join(supportDir, "npm-native-app.json");

if (result.status !== "uninstalled") {
  throw new Error(`Expected uninstall status, got ${result.status}`);
}
if (!result.removedApp || fs.existsSync(appPath)) {
  throw new Error("Expected uninstall-app to remove the native app bundle.");
}
if (!result.removedManifest || fs.existsSync(manifestPath)) {
  throw new Error("Expected uninstall-app to remove the install manifest.");
}
NODE

API_MAN_APP_INSTALL_DIR="$APP_INSTALL_DIR" API_MAN_SUPPORT_DIR="$SUPPORT_DIR" "$BIN" doctor --json >"$TMP_DIR/doctor-after-uninstall.json"
node - "$TMP_DIR/doctor-after-uninstall.json" <<'NODE'
const fs = require("node:fs");
const [doctorPath] = process.argv.slice(2);
const doctor = JSON.parse(fs.readFileSync(doctorPath, "utf8"));

if (doctor.ready !== false || doctor.installed !== false) {
  throw new Error(`Expected doctor to report a missing native app, got ready=${doctor.ready} installed=${doctor.installed}`);
}
if (!doctor.issues.some((issue) => issue.code === "native_app_missing")) {
  throw new Error(`Expected native_app_missing issue, got ${JSON.stringify(doctor.issues)}`);
}
if (!doctor.actions.some((action) => action.includes("api-man update"))) {
  throw new Error(`Expected update recovery action, got ${JSON.stringify(doctor.actions)}`);
}
NODE

echo "npm install flow check passed."
