# Api Man Data Model v0

## Storage Overview

Primary storage is local SQLite:

```text
~/Library/Application Support/ApiMan/apiman.sqlite
```

Secrets are stored in macOS Keychain. SQLite stores only references to secret
values.

All primary IDs are stable text IDs. Users, CLI output, and AI tools work with
request names, case names, collection paths, descriptions, params, headers,
body, auth, and AI Notes. Compatibility columns in the SQL schema are retained
only for migrations and internal lookup.

## Design Rules

- A request owns many cases.
- A request stores the canonical API shape.
- A case stores scenario-specific values and overrides.
- Environments provide named variable sets.
- Runtime resolution is layered:
  1. Request defaults.
  2. Environment variables.
  3. Case values and overrides.
  4. One-off runtime overrides.
- AI-visible fields must be explicitly redacted before leaving the app process.

## Tables

### workspaces

```sql
CREATE TABLE workspaces (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

### collections

```sql
CREATE TABLE collections (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

### folders

```sql
CREATE TABLE folders (
  id TEXT PRIMARY KEY,
  collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
  parent_folder_id TEXT REFERENCES folders(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

### requests

```sql
CREATE TABLE requests (
  id TEXT PRIMARY KEY,
  collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
  folder_id TEXT REFERENCES folders(id) ON DELETE SET NULL,
  alias TEXT UNIQUE,
  name TEXT NOT NULL,
  description TEXT,
  method TEXT NOT NULL,
  url_template TEXT NOT NULL,
  auth JSON,
  headers JSON NOT NULL DEFAULT '{}',
  query_params JSON NOT NULL DEFAULT '{}',
  path_params JSON NOT NULL DEFAULT '{}',
  body_template JSON,
  body_mode TEXT NOT NULL DEFAULT 'none',
  ai_summary TEXT,
  ai_tags JSON NOT NULL DEFAULT '[]',
  ai_param_notes JSON NOT NULL DEFAULT '{}',
  ai_response_notes JSON NOT NULL DEFAULT '{}',
  safety_level TEXT NOT NULL DEFAULT 'internal-debug',
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

Notes:

- `alias` is a legacy internal lookup key kept for compatibility. New UI,
  CLI, and AI output should use `requestId`, `requestName`, and
  collection/folder context.
- `url_template` can contain variables like `{{host}}` and path placeholders
  like `:userId`.
- `auth` is a structured object, but secret values must be Keychain references.
- `body_template` stores the default body shape when applicable.

### request_cases

```sql
CREATE TABLE request_cases (
  id TEXT PRIMARY KEY,
  request_id TEXT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  alias TEXT,
  name TEXT NOT NULL,
  description TEXT,
  variables JSON NOT NULL DEFAULT '{}',
  header_overrides JSON NOT NULL DEFAULT '{}',
  query_overrides JSON NOT NULL DEFAULT '{}',
  path_overrides JSON NOT NULL DEFAULT '{}',
  body_override JSON,
  body_mode_override TEXT,
  expected_notes TEXT,
  ai_notes TEXT,
  safety_override TEXT,
  is_default INTEGER NOT NULL DEFAULT 0,
  is_favorite INTEGER NOT NULL DEFAULT 0,
  is_locked INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(request_id, alias)
);
```

Notes:

- Case aliases are legacy internal lookup keys and are not user-facing.
- `expected_notes`, `safety_override`, and `is_favorite` are legacy
  compatibility fields. The v0 product language uses case description, lock
  state, params, headers, body, auth, and AI Notes instead.
- `is_locked` prevents accidental edits to a saved parameter scenario. A locked
  case must be explicitly unlocked before its values can be changed.
- v0 should prevent multiple default cases per request at the application layer.

### environments

```sql
CREATE TABLE environments (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
  slug TEXT NOT NULL,
  name TEXT NOT NULL,
  safety_zone TEXT NOT NULL DEFAULT 'non-prod',
  variables_json TEXT NOT NULL DEFAULT '{}',
  is_default INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(workspace_id, slug)
);
```

`safety_zone` is a legacy environment classification retained for migration
compatibility. The v0 UI presents environments by name, key, default status,
and variables.

Rules:

- `variables_json` stores normal values directly.
- Secret values are stored in macOS Keychain. `variables_json` stores only a
  `keychain://dev.apiman.ApiMan/env/...` reference.
- Exactly one environment per workspace should have `is_default = 1`; the app
  promotes another environment if the default is deleted.
- AI access must never expose raw secret values.

### request_history

```sql
CREATE TABLE request_history (
  id TEXT PRIMARY KEY,
  request_id TEXT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  case_id TEXT REFERENCES request_cases(id) ON DELETE SET NULL,
  environment_id TEXT REFERENCES environments(id) ON DELETE SET NULL,
  method TEXT NOT NULL,
  url TEXT NOT NULL,
  case_name TEXT,
  case_description TEXT NOT NULL DEFAULT '',
  case_variables_json TEXT NOT NULL DEFAULT '{}',
  case_header_overrides_json TEXT NOT NULL DEFAULT '{}',
  status_code INTEGER,
  duration_ms INTEGER,
  request_headers_json TEXT NOT NULL DEFAULT '{}',
  request_body_text TEXT NOT NULL DEFAULT '',
  response_headers_json TEXT NOT NULL DEFAULT '{}',
  response_body_text TEXT NOT NULL DEFAULT '',
  response_body_preview TEXT NOT NULL DEFAULT '',
  response_size_bytes INTEGER,
  error_message TEXT,
  redaction_report_json TEXT NOT NULL DEFAULT '{}',
  created_at TEXT NOT NULL
);
```

History stores redacted request and response snapshots so the app and AI tools
can explain exactly what was sent and received without leaking secrets.

### app_settings

```sql
CREATE TABLE app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

Current required settings:

- `schema_version`: monotonically increasing integer string. v0 dogfood writes
  `1`; older app/CLI builds must refuse to open a database with a higher value.
- `schema_owner`: `api-man`, used as a simple sanity marker for diagnostics.

## Suggested Indexes

```sql
CREATE INDEX idx_collections_workspace_id ON collections(workspace_id);
CREATE INDEX idx_folders_collection_id ON folders(collection_id);
CREATE INDEX idx_requests_collection_id ON requests(collection_id);
CREATE INDEX idx_requests_folder_id ON requests(folder_id);
CREATE INDEX idx_request_cases_request_id ON request_cases(request_id);
CREATE INDEX idx_env_vars_environment_id ON environment_variables(environment_id);
CREATE INDEX idx_history_request_id_created_at
  ON request_history(request_id, created_at DESC);
```

## Request Detail JSON for AI

The AI-facing request card should be derived from SQLite, not stored as an
independent source of truth.

Example:

```json
{
  "requestId": "req_123",
  "requestName": "Get user profile",
  "description": "Fetch profile, account status, and verification fields.",
  "collectionId": "col_user",
  "collectionName": "Demo API",
  "folderPath": "User",
  "collectionPath": "Demo API / User",
  "method": "GET",
  "urlTemplate": "{{host}}/api/users/:userId/profile",
  "auth": { "type": "none" },
  "headers": { "accept": "application/json" },
  "body": {
    "mode": "none",
    "templatePreview": ""
  },
  "aiNotes": "Use this request to inspect profile and account status fields.",
  "cases": [
    {
      "caseId": "case_001",
      "caseName": "Normal user",
      "description": "Registered and verified user.",
      "variables": {
        "userId": "10001"
      },
      "headerOverrides": {},
      "body": {
        "modeOverride": null,
        "overridePreview": ""
      },
      "isDefault": true,
      "isLocked": true
    }
  ]
}
```

## Migration Policy

- Use monotonically increasing schema versions.
- Store current schema version in `app_settings`.
- Each migration must be idempotent at the application level.
- Avoid destructive migrations in v0.
