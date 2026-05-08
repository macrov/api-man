#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_EXEC_PATTERN="$ROOT_DIR/macos/ApiMan/.build/ApiMan.app/Contents/MacOS/ApiMan"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/apiman-e2e.XXXXXX")"
DB_PATH="$TMP_DIR/apiman-e2e.sqlite"
APP_LOG="$TMP_DIR/app.log"
APP_PID=""

cleanup() {
  if [[ -n "$APP_PID" ]] && kill -0 "$APP_PID" 2>/dev/null; then
    kill "$APP_PID" 2>/dev/null || true
    wait "$APP_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

pkill -f "$APP_EXEC_PATTERN" 2>/dev/null || true

APP_DIR="$("$ROOT_DIR/scripts/build-macos-app.sh")"
node "$ROOT_DIR/scripts/check-ui-contrast.js"
node "$ROOT_DIR/scripts/check-editor-experience-rules.js"
node "$ROOT_DIR/scripts/check-ui-product-language.js"
node "$ROOT_DIR/scripts/check-cli-contracts.js"
node "$ROOT_DIR/scripts/check-release-package.js"

SNAPSHOT_PATH="$TMP_DIR/ui-regression.png"
SNAPSHOT_LOG="$TMP_DIR/ui-regression.log"
API_MAN_DB_PATH="$DB_PATH" \
  API_MAN_CAPTURE_PATH="$SNAPSHOT_PATH" \
  API_MAN_EXIT_AFTER_CAPTURE=1 \
  "$APP_DIR/Contents/MacOS/ApiMan" >"$SNAPSHOT_LOG" 2>&1 || {
    cat "$SNAPSHOT_LOG" >&2
    echo "ApiMan self-capture failed during screenshot regression check." >&2
    exit 1
  }
swift "$ROOT_DIR/scripts/check-ui-snapshot-regression.swift" "$SNAPSHOT_PATH"

API_MAN_DB_PATH="$DB_PATH" "$APP_DIR/Contents/MacOS/ApiMan" >"$APP_LOG" 2>&1 &
APP_PID="$!"

sleep 0.5
if ! kill -0 "$APP_PID" 2>/dev/null; then
  cat "$APP_LOG" >&2
  echo "ApiMan process exited during e2e startup." >&2
  exit 1
fi

swift "$ROOT_DIR/scripts/check-macos-window.swift" "$APP_PID"

if [[ ! -f "$DB_PATH" ]]; then
  cat "$APP_LOG" >&2
  echo "Expected SQLite database was not created: $DB_PATH" >&2
  exit 1
fi

request_count="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM requests;")"
case_count="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM request_cases;")"
history_schema="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'request_history';")"
settings_schema="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'app_settings';")"
schema_version="$(sqlite3 "$DB_PATH" "SELECT value FROM app_settings WHERE key = 'schema_version';")"
case_lock_column="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM pragma_table_info('request_cases') WHERE name = 'is_locked';")"
locked_case_count="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM request_cases WHERE is_locked = 1;")"
history_response_body_column="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM pragma_table_info('request_history') WHERE name = 'response_body_text';")"

[[ "$request_count" == "5" ]] || { echo "Expected 5 seeded requests, got $request_count" >&2; exit 1; }
[[ "$case_count" == "9" ]] || { echo "Expected 9 seeded cases, got $case_count" >&2; exit 1; }
[[ "$history_schema" == "1" ]] || { echo "request_history table is missing" >&2; exit 1; }
[[ "$settings_schema" == "1" ]] || { echo "app_settings table is missing" >&2; exit 1; }
[[ "$schema_version" == "1" ]] || { echo "Expected schema_version 1, got $schema_version" >&2; exit 1; }
[[ "$case_lock_column" == "1" ]] || { echo "request_cases.is_locked column is missing" >&2; exit 1; }
[[ "$locked_case_count" == "9" ]] || { echo "Expected 9 locked seeded cases, got $locked_case_count" >&2; exit 1; }
[[ "$history_response_body_column" == "1" ]] || { echo "request_history.response_body_text column is missing" >&2; exit 1; }

API_MAN_STRICT_STORAGE=1 API_MAN_DB_PATH="$DB_PATH" node "$ROOT_DIR/cli/bin/api-man.js" list --json >"$TMP_DIR/list.json"
API_MAN_STRICT_STORAGE=1 API_MAN_DB_PATH="$DB_PATH" node "$ROOT_DIR/cli/bin/api-man.js" inspect "Get demo user" --json >"$TMP_DIR/inspect.json"
API_MAN_STRICT_STORAGE=1 API_MAN_DB_PATH="$DB_PATH" node "$ROOT_DIR/cli/bin/api-man.js" run "Get demo post" --case "First post" --env demo --json >"$TMP_DIR/run.json"
API_MAN_STRICT_STORAGE=1 API_MAN_DB_PATH="$DB_PATH" node "$ROOT_DIR/cli/bin/api-man.js" run "Echo bearer auth" --case "Demo token" --env demo --json >"$TMP_DIR/run-bearer.json"
(
  cd "$ROOT_DIR"
  API_MAN_STRICT_STORAGE=1 API_MAN_DB_PATH="$DB_PATH" node --input-type=module <<'NODE'
import { loadHistory, loadWorkspace, recordHistory } from "./cli/lib/workspace-store.js";

const workspace = loadWorkspace();
const request = flattenRequests(workspace)
  .find((item) => item.request.name === "Get demo user" && item.collectionPath === "Demo API / User")?.request;

if (!request) {
  throw new Error("Missing Demo API / User / Get demo user request for history storage check.");
}

const requestCase = request.cases[0];
const responseBody = "{\n  \"historyResult\": true\n}";
recordHistory({
  requestID: request.id,
  caseID: requestCase.id,
  environmentID: workspace.environments[0]?.id ?? null,
  method: request.method,
  url: "https://example.test/history",
  caseAlias: requestCase.alias,
  caseName: requestCase.name,
  caseDescription: requestCase.description,
  caseVariables: requestCase.variables ?? {},
  caseHeaderOverrides: requestCase.headerOverrides ?? {},
  caseExpectedNotes: requestCase.expectedNotes ?? "",
  caseSafetyOverride: null,
  requestHeaders: { "accept": "application/json" },
  requestBody: "{\n  \"historyRequest\": true\n}",
  statusCode: 207,
  durationMs: 19,
  responseHeaders: { "content-type": "application/json" },
  responseBody,
  responseBodyPreview: responseBody,
  responseSizeBytes: Buffer.byteLength(responseBody),
  errorMessage: null
});

const [entry] = loadHistory({ requestID: request.id, caseID: requestCase.id, limit: 1 });
if (!entry || entry.responseBody !== responseBody) {
  throw new Error("History should preserve full response body.");
}
if (entry.responseHeaders["content-type"] !== "application/json") {
  throw new Error("History should preserve response headers.");
}
if (entry.requestHeaders.accept !== "application/json" || !entry.requestBody.includes("historyRequest")) {
  throw new Error("History should preserve request snapshot headers and body.");
}

function flattenRequests(workspace) {
  return workspace.collections.flatMap((collection) => {
    const rows = [];
    const appendRequests = (requests = [], folderNames = []) => {
      for (const request of requests) {
        rows.push({
          request,
          collectionPath: [collection.name, ...folderNames].join(" / ")
        });
      }
    };
    const walkFolders = (folders = [], parentNames = []) => {
      for (const folder of folders) {
        const names = [...parentNames, folder.name];
        appendRequests(folder.requests ?? [], names);
        walkFolders(folder.folders ?? [], names);
      }
    };

    appendRequests(collection.requests ?? [], []);
    walkFolders(collection.folders ?? [], []);
    return rows;
  });
}
NODE
)
node "$ROOT_DIR/scripts/check-mcp-server.js"
node "$ROOT_DIR/scripts/check-curl-cli.js"
swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Support/CurlImportParser.swift" \
  "$ROOT_DIR/scripts/check-native-curl-parser.swift" \
  -o "$TMP_DIR/check-native-curl-parser"
"$TMP_DIR/check-native-curl-parser"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteDatabase.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift" \
  "$ROOT_DIR/scripts/check-environment-store.swift" \
  -o "$TMP_DIR/check-environment-store" \
  -lsqlite3
"$TMP_DIR/check-environment-store" "$DB_PATH"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteDatabase.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift" \
  "$ROOT_DIR/scripts/check-folder-store.swift" \
  -o "$TMP_DIR/check-folder-store" \
  -lsqlite3
"$TMP_DIR/check-folder-store" "$DB_PATH"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteDatabase.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift" \
  "$ROOT_DIR/scripts/check-request-editor-store.swift" \
  -o "$TMP_DIR/check-request-editor-store" \
  -lsqlite3
"$TMP_DIR/check-request-editor-store" "$DB_PATH"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteDatabase.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift" \
  "$ROOT_DIR/scripts/check-history-store.swift" \
  -o "$TMP_DIR/check-history-store" \
  -lsqlite3
"$TMP_DIR/check-history-store" "$DB_PATH"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Networking/RequestResolver.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Networking/RequestRunner.swift" \
  "$ROOT_DIR/scripts/check-native-request-runner.swift" \
  -o "$TMP_DIR/check-native-request-runner" \
  -framework Network
"$TMP_DIR/check-native-request-runner"

swiftc \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Models/APIModels.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteDatabase.swift" \
  "$ROOT_DIR/macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift" \
  "$ROOT_DIR/scripts/check-store-regressions.swift" \
  -o "$TMP_DIR/check-store-regressions" \
  -lsqlite3
"$TMP_DIR/check-store-regressions" "$TMP_DIR/store-regressions.sqlite"

node - "$TMP_DIR/list.json" "$TMP_DIR/inspect.json" "$TMP_DIR/run.json" "$TMP_DIR/run-bearer.json" <<'NODE'
const fs = require("node:fs");
const [listPath, inspectPath, runPath, runBearerPath] = process.argv.slice(2);
const list = JSON.parse(fs.readFileSync(listPath, "utf8"));
const inspect = JSON.parse(fs.readFileSync(inspectPath, "utf8"));
const run = JSON.parse(fs.readFileSync(runPath, "utf8"));
const runBearer = JSON.parse(fs.readFileSync(runBearerPath, "utf8"));

if (list.requests.length !== 5) {
  throw new Error(`Expected 5 CLI requests, got ${list.requests.length}`);
}
if (!list.requests.some((request) =>
  request.requestName === "Echo bearer auth" && request.collectionPath === "HTTP Echo / Echo"
)) {
  throw new Error("CLI list did not include the HTTP Echo / Echo demo request path.");
}
if (inspect.requestName !== "Get demo user" || inspect.cases.length !== 2) {
  throw new Error("CLI inspect did not return the seeded Get demo user request with cases.");
}
if (inspect.collectionPath !== "Demo API / User" || inspect.folderPath !== "User") {
  throw new Error(`CLI inspect returned the wrong collection path: ${inspect.collectionPath}`);
}
assertNoLegacyKeys(list, "list");
assertNoLegacyKeys(inspect, "inspect");
assertNoLegacyKeys(run, "run");
assertNoLegacyKeys(runBearer, "runBearer");
if (!inspect.cases.every((requestCase) => requestCase.isLocked === true)) {
  throw new Error("CLI inspect should expose seeded cases as locked.");
}
if (!inspect.cases.every((requestCase) => requestCase.caseName)) {
  throw new Error("CLI inspect should expose caseName for every case.");
}
if (run.request.resolvedUrl !== "https://jsonplaceholder.typicode.com/posts/1") {
  throw new Error(`Unexpected resolved demo URL: ${run.request.resolvedUrl}`);
}
if (run.request.collectionPath !== "Demo API / Post" || run.case.variables.postId !== "1") {
  throw new Error("CLI run did not expose the expected request path and case variables.");
}
if (run.status !== "executed" || run.response.statusCode !== 200) {
  throw new Error(`Expected executed 200 response, got ${run.status} ${run.response?.statusCode}`);
}
if (!run.response.bodyPreview.includes("sunt aut facere")) {
  throw new Error("CLI run did not return the expected JSONPlaceholder response preview.");
}
if (runBearer.status !== "executed" || !runBearer.response.bodyPreview.includes('"authenticated": true')) {
  throw new Error("Bearer auth demo did not execute successfully.");
}
if (runBearer.request.collectionPath !== "HTTP Echo / Echo") {
  throw new Error(`Bearer auth demo returned the wrong request path: ${runBearer.request.collectionPath}`);
}
if (runBearer.request.headers.Authorization !== "[REDACTED]") {
  throw new Error("Bearer auth demo should redact Authorization in AI-visible output.");
}

function assertNoLegacyKeys(value, context) {
  const legacyKeys = ["alias", "caseAlias", "safetyLevel", "safetyOverride", "expectedNotes", "isFavorite"];
  const stack = [{ value, path: context }];
  while (stack.length > 0) {
    const current = stack.pop();
    if (!current || current.value === null || typeof current.value !== "object") {
      continue;
    }
    if (Array.isArray(current.value)) {
      current.value.forEach((item, index) => stack.push({ value: item, path: `${current.path}[${index}]` }));
      continue;
    }
    for (const [key, nested] of Object.entries(current.value)) {
      if (legacyKeys.includes(key)) {
        throw new Error(`${current.path} should not expose legacy key ${key}.`);
      }
      stack.push({ value: nested, path: `${current.path}.${key}` });
    }
  }
}
NODE

if swift "$ROOT_DIR/scripts/check-case-actions-ui.swift" "$APP_PID" \
  && swift "$ROOT_DIR/scripts/check-request-tabs-ui.swift" "$APP_PID" \
  && swift "$ROOT_DIR/scripts/check-duplicate-case-ui.swift" "$APP_PID"; then
  case_count_after_duplicate="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM request_cases;")"
  duplicate_case_count="$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM request_cases WHERE alias = 'leanne-copy' AND name = 'Leanne Graham Copy' AND is_locked = 0;")"

  [[ "$case_count_after_duplicate" == "10" ]] || { echo "Expected duplicate UI action to create a tenth case, got $case_count_after_duplicate" >&2; exit 1; }
  [[ "$duplicate_case_count" == "1" ]] || { echo "Expected one unlocked leanne-copy case from duplicate UI action, got $duplicate_case_count" >&2; exit 1; }
else
  echo "AX UI automation unavailable; store, CLI, window, and visual checks completed."
fi

echo "E2E smoke passed."
