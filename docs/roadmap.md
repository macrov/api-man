# APIMan Roadmap

This roadmap keeps product direction, dogfood priorities, and engineering work
visible. It is intentionally practical: each phase should leave the app more
usable for daily company API debugging.

## Product North Star

APIMan is a lightweight native macOS API client where:

- Requests describe API endpoints.
- Cases describe reusable business parameter sets.
- AI tools can inspect and run local requests through structured CLI/MCP
  access without scraping the UI.

## Long-Term Principles

- Stay native on macOS; avoid Electron-class weight.
- Keep the case workflow first-class instead of treating parameters as
  disposable tabs.
- Keep data local-first until the single-user tool is stable.
- Make CLI/MCP contracts product-facing: request name, case name, description,
  params, headers, body, auth, and AI Notes.
- Treat schema migrations and release flows as product features, not chores.

## Release Phases

### 0.1 Dogfood Installability

Goal: a small internal group can install, open, diagnose, update, and recover
APIMan without developer help.

Tasks:

- [x] Publishable npm package root.
- [x] Bundled `ApiMan.app.zip` install path, avoiding SwiftPM network fetches
  during normal npm install.
- [x] Schema version guard for CLI and native storage.
- [x] `api-man uninstall-app` removes the npm-installed app and manifest.
- [x] Human-readable `api-man doctor` guidance for common install failures.
- [x] Dogfood install/update/uninstall instructions in README.
- [x] GitHub Release or private npm registry checklist.

### 0.2 Editing Reliability

Goal: request and case editing feels predictable enough for daily debugging.

Tasks:

- [ ] Inline edit URL, method, params, headers, body, auth, and AI Notes.
- [ ] Locked cases keep all editable surfaces read-only until unlocked.
- [ ] Dirty cases show a clear state and prompt on case/request switch.
- [ ] Save, discard, and save-as-new paths work across all request sections.
- [ ] Regression tests cover lock/dirty/switch interactions.

### 0.3 Environment Management

Goal: switching between local/dev/staging/prod-like environments is dependable.

Tasks:

- [ ] Add, rename, delete, and set default environments.
- [ ] Add, edit, and delete environment variables.
- [ ] Store secret variables through Keychain references.
- [ ] Keep resolved request previews fresh after environment changes.
- [ ] Add store and UI tests for environment mutations.

### 0.4 History And Migration

Goal: existing debugging habits can move into APIMan with low friction.

Tasks:

- [ ] History detail panel for full response body and headers.
- [ ] Delete one history item and clear request history.
- [ ] Save history as case with predictable naming.
- [ ] Native cURL import preview, warnings, and duplicate handling QA.
- [ ] Export/import workspace bundle for backup and sharing.

### 0.5 AI-Native Workflow

Goal: AI can reliably understand the API workspace and operate it safely.

Tasks:

- [ ] Workspace summary command for collections, requests, cases, and envs.
- [ ] MCP resources for request details and recent history.
- [ ] Run explanations: what will be sent before execution.
- [ ] Response summaries and history comparison helpers.
- [ ] Redaction tests for headers, env secrets, request body, and history.

### 0.6 Beta Quality

Goal: APIMan can be shared beyond the immediate dogfood group.

Tasks:

- [ ] CI for CLI, Swift store checks, and release packaging.
- [ ] GitHub Release workflow with app artifact.
- [ ] Notarization/signing decision.
- [ ] Crash/error diagnostics.
- [ ] Backup/restore workflow and migration test matrix.

## Current Execution Queue

1. Publish the first npm dogfood build after registry login is available.
2. Complete 0.3 environment management.
3. Complete 0.2 editing reliability QA.
4. Improve 0.4 history and cURL migration.
5. Expand 0.5 AI-native workflows.

## Current Non-Goals

- Cloud sync.
- Team accounts.
- Mock server.
- Plugin system.
- Full Postman compatibility.
- Complex scripting engine.
