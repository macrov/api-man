# Api Man Product Spec v0

## Positioning

Api Man is a native macOS API client for developers who repeatedly debug the
same internal APIs with many saved parameter combinations.

The product is not a smaller Postman clone. The main product idea is:

> Requests describe APIs. Cases describe reusable business scenarios.

Api Man should feel fast, local-first, native, and friendly to both humans and
AI agents.

## Primary Problems

1. Postman treats a request as the main saved unit, but internal debugging often
   needs many saved parameter combinations under the same API.
2. Postman is broad and heavy. Api Man should optimize for the common local
   debugging loop.
3. AI coding agents need a structured way to discover, understand, and safely
   run known internal requests.

## Target Users

- Backend engineers debugging internal services.
- Frontend engineers reproducing API states.
- QA and support engineers collecting diagnostic information.
- AI agents operating under developer supervision.

## Product Principles

- Case-first: parameter combinations are first-class objects.
- Local-first: the app works without an account or cloud service.
- Native-first: the macOS app is built with SwiftUI and URLSession.
- CLI-friendly: developers can install and launch from npm.
- AI-readable: requests expose structured names, descriptions, params,
  headers, body, auth, and human-written AI Notes.
- Fast by default: avoid broad platform features in v0.

## Core Objects

### Workspace

A local container for collections, environments, history, and settings.

### Collection

A named group of folders and requests.

### Folder

An optional hierarchy inside a collection.

### Request

The canonical API definition:

- Stable ID.
- Name.
- HTTP method.
- URL template.
- Default headers, query params, auth, and body template.
- Documentation notes.
- AI Notes.

Requests should not be duplicated just to preserve different parameters.

### Case

A saved scenario under one request:

- Name.
- Description.
- Parameter values.
- Header/body overrides.
- Environment variable overrides.
- Example identity or state.
- Run preferences.

Cases are the main unit users switch between while debugging.

### Environment

A set of variables for a runtime target, such as local, dev, test, staging, or
prod. Secrets are stored outside SQLite in macOS Keychain.

### History Entry

A saved execution record containing request, case, environment, response
summary, timing, status, and redacted request/response snapshots.

## v0 Scope

### macOS App

- Native SwiftUI app.
- Local SQLite storage.
- Collection and folder tree.
- Request editor.
- Case list attached to each request.
- Create, duplicate, rename, delete, lock, and unlock cases.
- Send HTTP request through URLSession.
- JSON response viewer with formatting.
- Raw response viewer.
- Response headers and timing.
- Environment variable resolution.
- Request history.
- Import from curl with preview, parser warnings, URL variable extraction, and
  duplicate handling that can turn repeated URLs into additional cases.
- Export/import local workspace bundle.
- AI Notes panel per request.

### npm CLI

Install and launch:

```sh
npm install -g api-man
api-man
```

On macOS, npm `postinstall` installs the bundled SwiftUI app into the user's
Applications folder. The package also exposes `api-man open`, `api-man update`,
and `api-man doctor` for launch, reinstall, and diagnostics. Source rebuild is
available as an explicit fallback, but the default dogfood path should not need
SwiftPM network access during install.

v0 commands:

```sh
api-man open
api-man version
api-man update
api-man import-curl "<curl command>"
api-man list
api-man search <query>
api-man inspect <request-name-or-id>
api-man run <request-name-or-id> --case <case-name-or-id> --env <env-name> --json
api-man mcp
```

The npm package acts as installer, launcher, and CLI bridge. It should not turn
the app into an Electron-style Node desktop app.

### AI Access

Api Man exposes a controlled access layer for AI agents:

- List requests.
- Search requests.
- Inspect request metadata.
- List cases.
- Run request cases.
- Read selected response history.

AI execution is controlled by local environment selection and redaction rules.
The AI-facing contract is built around collection path, request name, case name,
description, AI Notes, method, URL, variables, headers, body, and auth.

## v0 Non-Goals

- Cloud sync.
- Team accounts.
- Public documentation hosting.
- Mock server.
- Complex test scripting.
- Plugin marketplace.
- Full Postman collection compatibility.
- Browser automation.

## User Experience Shape

The first screen should be the usable client, not a marketing screen.

Suggested layout:

- Left: collections, folders, requests.
- Middle: request editor and case selector.
- Right or bottom: response viewer and history.
- Top toolbar: environment selector, send button, import button, search.

Case switching should feel like changing tabs. Users should be able to compare
two cases and quickly duplicate a case before editing values.

## First Usable Loop

1. User opens app with `api-man`.
2. User imports a curl command or creates a request.
3. User creates multiple cases under the request.
4. User selects an environment.
5. User sends a selected case.
6. Response is displayed and history is saved.
7. CLI or MCP can list and run the saved case.

## Open Decisions

- App name spelling: `Api Man`, `API Man`, or another final brand.
- SQLite wrapper choice in Swift.
- Whether v0 should support encrypted workspace export.
- Whether request IDs should ever be user-visible outside debugging tools.
