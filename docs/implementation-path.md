# Api Man Implementation Path v0

This document keeps the build aligned with the product direction.

## Guardrails

- Native macOS first: the desktop app stays SwiftUI/AppKit/URLSession, not
  Electron.
- Case-first: every meaningful request should have saved cases. New requests
  created in the app must start with a default case.
- Local-first: SQLite is the source of truth for v0.
- CLI shares app storage: npm provides install/launch/automation access, not a
  separate data silo.
- AI-readable: request names, case names, descriptions, params, headers, body,
  auth, and AI Notes remain structured data.
- Internal IDs may exist for storage compatibility, but they are not product
  concepts users should manage.

## Current Route

1. Product contract
   - Product spec, SQLite model, and AI access layer are documented.

2. Native app shell
   - SwiftUI app renders collections, requests, cases, environments, and
     responses.
   - App starts from local SQLite and seeds sample data when empty.

3. Shared local data
   - macOS app and CLI use the same SQLite schema.
   - CLI can list, search, inspect, and resolve request/case execution plans.

4. Request execution
   - Swift app resolves variables and sends requests through URLSession.
   - Secrets are redacted before output is made AI-visible.

5. Creation loop
   - Swift app can create a request with an initial default case.
   - Swift app can add additional cases to an existing request.

6. Edit loop
   - Edit request name, description, URL, params, headers, body, auth, and AI
     Notes.
   - Edit case name, description, variables, header overrides, and body
     overrides.
   - Lock saved cases so parameter sets cannot be overwritten accidentally.
   - Duplicate cases and save edited values as a new case.

7. History loop
   - Persist request run history.
   - Show recent responses per request/case.
   - Redact secrets before storing AI-visible previews.

8. CLI execution
   - Make `api-man run` perform real HTTP execution for saved request cases.
   - Use request/case names as the primary human-facing lookup keys.

9. MCP server
   - `api-man mcp` exposes list/search/inspect/list-cases/run-case/history
     tools over MCP stdio.
   - Tool calls use structured request/case names and record redacted history
     into the shared SQLite workspace.

10. Request body/auth editing
   - Request body modes and auth config are stored in shared SQLite.
   - Swift URLSession, CLI run, and MCP run all resolve body/auth with case
     overrides and redacted AI-visible output.
  - The native request editor exposes Params, Headers, Body, Auth, and AI Notes;
    the selected case is edited in the case panel above those request details.

11. Import/export loop
   - `api-man import-curl` parses common cURL commands into saved requests with
     an editable imported case.
   - cURL import now extracts URL path IDs and query values into case variables,
     previews the generated URL template, and surfaces parser warnings before
     import.
   - Re-importing the same method + URL template defaults to adding a new case
     to the existing request; CLI callers can choose `case`, `new`, `skip`, or
     `error` duplicate handling.
   - `api-man export-curl` emits runnable cURL for a saved
     request/case/environment.
   - The native cURL button copies the resolved command with actual headers and
     body values.
   - The native add menu can import cURL into the current collection/folder
     context.

12. Public HTTP demo set
   - Seed JSONPlaceholder examples for business-shaped GET payloads.
   - Seed httpbin.org examples for params, JSON body, and Bearer auth demos.

13. Regression checks
   - `scripts/e2e-smoke.sh` now layers static UI language/contrast checks,
     fixed screenshot regression checks, CLI contract checks, native runner
     checks, and isolated store regression checks.
   - AX click automation remains opportunistic; store/CLI/runner/snapshot
     checks carry the required coverage when Accessibility automation is
     unavailable.

14. npm installer
   - The repository root is now the publishable `api-man` package.
   - `npm prepack` builds `dist/ApiMan.app.zip` for the package.
   - `npm postinstall` installs the bundled app artifact into the user
     Applications directory, with source build kept as an explicit fallback.
   - `api-man` / `api-man open` launch the installed app, and `api-man update`
     rebuilds/reinstalls it.
   - CLI/native storage writes schema version `1` and rejects future schema
     versions so dogfood upgrades fail loudly instead of mutating unknown data.
   - `scripts/check-npm-install-flow.sh` verifies the real pack/install/open
     flow with a temporary npm prefix.

## Next Route

1. First dogfood npm publish
   - Log in to the target npm registry.
   - Run `npm run release:ready:strict`.
   - Publish `api-man@0.1.0` or the chosen scoped private package.
   - Tag the published commit.

2. Environment management
   - Finish environment add/delete/default variable editing.
   - Decide and implement the Keychain-backed secret path.

3. Native cURL import QA
   - Add AX coverage for the native Import cURL sheet when Accessibility
     permissions are available.

The longer product roadmap is tracked in [`roadmap.md`](roadmap.md).

## Things To Avoid For Now

- Cloud sync.
- Team accounts.
- Mock server.
- Plugin system.
- Complex scripting engine.
- Full Postman compatibility.
- Premature app notarization/release automation.
