# Api Man

Api Man is a native macOS API client built around saved request cases.

The core idea:

> Requests describe APIs. Cases describe reusable business scenarios.

This repo currently contains the v0 product docs plus a SwiftUI macOS app, an
npm-installable launcher/CLI, and fixture data.

## Repository Layout

```text
docs/                 Product, data model, and AI access specs
macos/ApiMan/         Native SwiftUI macOS app package
cli/                  npm CLI package and future installer bridge
fixtures/             Example workspace/request/case data
scripts/              Build, install-flow, CLI, store, runner, and visual checks
```

## Run the macOS App Skeleton

```sh
./scripts/run-macos-app.sh
```

The app starts a native SwiftUI window backed by local SQLite. On first launch
it seeds runnable public demo requests:

- `Get demo user`, with `Leanne Graham` and `Clementine Bauch` cases.
- `Get demo post`, with `First post` and `Second post` cases.
- `Echo query`, `Echo JSON body`, and `Echo bearer auth` backed by
  [httpbin.org](https://httpbin.org) for params, body, and auth demos.

What to try in the app:

- Switch between cases under `Get demo user`.
- Locked cases show a lock badge; unlock and save before editing saved values.
- Use `Duplicate Case` or `Save as New` when a new parameter set should not
  overwrite the old one.
- Click `New Request` and create a request with a default case.
- Click `Add Case` on a request.
- Edit the selected case plus Params, Headers, Body, Auth, and AI Notes inline
  in the request editor.
- Click `Send` to see the URLSession response panel.
- After sending, check the `History` section in the response pane.

## Install Like a User

The public package root is the repository root:

```sh
npm install -g api-man
api-man
```

On macOS, npm `postinstall` installs the bundled native SwiftUI app to:

```text
~/Applications/ApiMan.app
```

The package keeps the Swift source as a fallback, but normal installs use the
bundled `dist/ApiMan.app.zip` artifact and do not need to fetch Swift package
dependencies. Set `API_MAN_FORCE_SOURCE_BUILD=1` only when you intentionally
want postinstall to rebuild the app from source.

Useful commands:

```sh
api-man open
api-man update
api-man uninstall-app
api-man doctor --json
api-man storage --json
api-man list
api-man run "Get demo post" --case "First post" --env demo --json
```

For local verification without touching your real global npm prefix:

```sh
./scripts/check-npm-install-flow.sh
```

Set `API_MAN_SKIP_NATIVE_INSTALL=1` to install only the CLI, or
`API_MAN_APP_INSTALL_DIR=/path/to/Applications` to change where the app is
copied.

Dogfood recovery commands:

```sh
api-man doctor
api-man storage
api-man update
api-man uninstall-app
```

`doctor` prints install status, app/package versions, schema compatibility, and
plain next steps such as `api-man update` when the native app is missing or
stale. Add `--json` when an AI/tooling workflow needs the same data as a
structured contract.

`uninstall-app` removes the npm-installed `ApiMan.app` and install manifest. It
does not delete the local workspace database at
`~/Library/Application Support/ApiMan/apiman.sqlite`.

Before publishing a dogfood build:

```sh
npm run release:ready
```

This verifies version compatibility, release docs, npm tarball contents, native
app packaging, install/open/uninstall flow, and recovery guidance. For the final
publish preflight, use `npm run release:ready:strict` after logging in to the
target npm registry.

The release checklist and compatibility policy live in
[`docs/release.md`](docs/release.md).

## Run the CLI During Development

```sh
node cli/bin/api-man.js list
node cli/bin/api-man.js search user
node cli/bin/api-man.js inspect "Get demo user"
node cli/bin/api-man.js run "Get demo post" --case "First post" --env demo --json
node cli/bin/api-man.js run "Echo bearer auth" --case "Demo token" --env demo --json
node cli/bin/api-man.js import-curl "curl -H 'Accept: application/json' https://example.com/users/1"
node cli/bin/api-man.js export-curl "Get demo user" --case "Leanne Graham" --env demo
```

The CLI reads the same local SQLite database as the native app:

```text
~/Library/Application Support/ApiMan/apiman.sqlite
```

For isolated development runs, point it at a temporary database:

```sh
API_MAN_DB_PATH=/tmp/apiman-dev.sqlite api-man list --json
```

`api-man run` resolves the selected request, case, and environment, executes the
HTTP call, and returns redacted output.

`api-man import-curl` parses common cURL commands into a saved request and case.
It supports method, URL, headers, Bearer/Basic auth, and raw request bodies. URL
IDs and query values are promoted into case variables so repeated imports like
`/users/1` and `/users/2` become one request with multiple cases. If the URL
template already exists in the target collection, import defaults to adding a
case; use `--duplicate new|skip|error` to change that behavior. `--dry-run`
shows the import preview and parser warnings without writing to the workspace.
`api-man export-curl` emits a runnable command for a saved
request/case/environment.

AI-capable tools can connect over MCP stdio:

```sh
api-man mcp
```

The MCP server exposes request discovery, search, inspection, case listing,
safe case execution, and redacted response history through the same local
SQLite workspace.

AI/CLI JSON uses product-facing names rather than legacy storage fields:
`requestName`, `caseName`, `collectionPath`, `description`, `aiNotes`,
`method`, `urlTemplate`/`resolvedUrl`, `variables`, `headers`, `body`, and
`auth`.

## Run E2E Smoke Test

```sh
./scripts/e2e-smoke.sh
```

The smoke test builds the dev `.app`, starts it with an isolated temporary
SQLite database, verifies a real on-screen macOS window exists, checks the
seeded SQLite schema/data, captures a fixed screenshot for visual regression
checks, runs focused store/CLI/runner checks, and confirms the CLI can read the
same database. AX click automation is still attempted when available, but the
non-AX checks now carry the core regression coverage.

The npm install flow test builds a packed npm tarball with the bundled app
artifact, installs it with a temporary global prefix, verifies the postinstall
native app install, and opens the installed app:

```sh
./scripts/check-npm-install-flow.sh
```

## Capture App Screenshot

```sh
./scripts/capture-macos-app.sh /tmp/apiman-window.png
```

macOS requires Screen Recording permission for the terminal/Codex host process.
If permission is missing, the script reports the TCC capture error instead of
silently passing. For CI-like environments without capture permission, set
`API_MAN_CAPTURE_FALLBACK_SELF=1` to use the app's internal fallback capture.

## Current Milestones

1. Define v0 product, data, and AI access contracts.
2. Scaffold native SwiftUI shell and npm CLI.
3. Implement shared SQLite storage.
4. Implement URLSession request runner.
5. Connect CLI to local workspace storage.
6. Implement request/case creation in the native app.
7. Add request history.
8. Add MCP server backed by the same access layer.
9. Add request body/auth editing and execution support.
10. Add cURL import/export for migration and sharing.
11. Package app installation/update flow behind the npm entry point.

The implementation route is tracked in
[`docs/implementation-path.md`](docs/implementation-path.md).
