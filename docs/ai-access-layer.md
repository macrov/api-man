# Api Man AI Access Layer v0

## Goal

Expose saved API knowledge to AI agents in a structured, searchable way.

The AI access layer lets an agent answer questions like:

- Which requests exist?
- What is this request used for?
- Which cases are available?
- Which case matches this debugging task?
- What happened when it ran?

## Access Surfaces

Api Man exposes the same core capabilities through two surfaces:

1. CLI commands for shell-based agents and humans.
2. MCP tools for coding agents that support tool discovery.

The macOS app remains the owner of local storage, permissions, and secrets.

## CLI Commands

### List requests

```sh
api-man list
api-man list --json
```

Returns request IDs, request names, collection/folder paths, methods,
auth/body summary, AI Notes, and case summaries.

### Search requests

```sh
api-man search user
api-man search "refund status" --json
```

Searches collection paths, folder paths, request names, request descriptions,
AI Notes, case names, and case descriptions.

### Inspect request

```sh
api-man inspect "Get user profile"
api-man inspect "Get user profile" --json
```

Returns request metadata, collection/folder path, cases, variables, headers,
body, auth, and AI Notes. Secrets are redacted.

### Run request case

```sh
api-man run "Get user profile" --case "Normal user" --env test --json
```

Runs a saved case after resolving environment variables and case variables.
If `--env` is omitted, the workspace default environment is used.
The result includes the resolved URL, redacted headers/body, case variables,
response preview, and history ID.

Raw secret values are never printed.

Compatibility-only storage fields are internal details. AI/CLI output should
use request names, case names, collection paths, descriptions, params, headers,
body, auth, and AI Notes.

### Start MCP server

```sh
api-man mcp
```

Runs a local MCP server backed by the user's Api Man workspace.

## MCP Tools

### `list_requests`

Input:

```json
{
  "collectionId": "optional",
  "includeArchived": false
}
```

Output:

```json
{
  "requests": [
    {
      "requestId": "req_123",
      "requestName": "Get user profile",
      "description": "Fetch profile, account status, and verification fields.",
      "method": "GET",
      "collectionId": "col_user",
      "collectionName": "Demo API",
      "folderPath": "User",
      "collectionPath": "Demo API / User",
      "urlTemplate": "{{host}}/api/users/:userId/profile",
      "auth": { "type": "none" },
      "body": { "mode": "none" },
      "aiNotes": "Use this request to inspect profile and account status fields.",
      "caseCount": 2,
      "cases": [
        {
          "caseId": "case_001",
          "caseName": "Normal user",
          "description": "Registered and verified user.",
          "variables": {
            "userId": "10001"
          },
          "isDefault": true,
          "isLocked": true
        }
      ]
    }
  ]
}
```

### `search_requests`

Input:

```json
{
  "query": "frozen user",
  "limit": 10
}
```

Output:

```json
{
  "matches": [
    {
      "requestId": "req_123",
      "requestName": "Get user profile",
      "description": "Fetch profile, account status, and verification fields.",
      "method": "GET",
      "collectionId": "col_user",
      "collectionName": "Demo API",
      "folderPath": "User",
      "collectionPath": "Demo API / User",
      "urlTemplate": "{{host}}/api/users/:userId/profile",
      "aiNotes": "Use this request to inspect profile and account status fields.",
      "cases": [
        {
          "caseId": "case_001",
          "caseName": "Normal user",
          "description": "Registered and verified user.",
          "variables": {
            "userId": "10001"
          }
        }
      ],
      "matchedFields": ["case.description", "aiNotes", "collectionPath"],
      "score": 0.93
    }
  ]
}
```

### `get_request_detail`

Input:

```json
{
  "request": "Get user profile"
}
```

Output:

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
  "headers": {
    "accept": "application/json"
  },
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
        "overridePreview": "",
        "hasOverride": false
      },
      "isDefault": true,
      "isLocked": true
    }
  ]
}
```

### `list_cases`

Input:

```json
{
  "request": "Get user profile"
}
```

Output:

```json
{
  "request": {
    "requestId": "req_123",
    "requestName": "Get user profile",
    "description": "Fetch profile, account status, and verification fields.",
    "method": "GET",
    "urlTemplate": "{{host}}/api/users/:userId/profile",
    "collectionPath": "Demo API / User",
    "folderPath": "User",
    "aiNotes": "Use this request to inspect profile and account status fields."
  },
  "cases": [
    {
      "caseId": "case_001",
      "caseName": "Normal user",
      "description": "Registered and verified user.",
      "isDefault": true,
      "isLocked": true,
      "body": {
        "modeOverride": null,
        "hasOverride": false
      }
    }
  ]
}
```

### `run_request_case`

Input:

```json
{
  "request": "Get user profile",
  "case": "Normal user",
  "environment": "test"
}
```

Output:

```json
{
  "status": "executed",
  "historyId": "hist_123",
  "request": {
    "requestId": "req_123",
    "requestName": "Get user profile",
    "description": "Fetch profile, account status, and verification fields.",
    "collectionPath": "Demo API / User",
    "folderPath": "User",
    "method": "GET",
    "urlTemplate": "{{host}}/api/users/:userId/profile",
    "resolvedUrl": "https://example.test/users/10001",
    "headers": {
      "accept": "application/json"
    },
    "body": {
      "mode": "none",
      "preview": null
    },
    "aiNotes": "Use this request to inspect profile and account status fields."
  },
  "case": {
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
    "isLocked": true
  },
  "environment": {
    "environmentId": "env_test",
    "environmentKey": "test",
    "environmentName": "Test"
  },
  "response": {
    "statusCode": 200,
    "durationMs": 83,
    "bodyPreview": "{\"id\":\"10001\",\"status\":\"active\"}"
  }
}
```

### `get_response_history`

Input:

```json
{
  "request": "Get user profile",
  "case": "Normal user",
  "limit": 5
}
```

Output:

```json
{
  "history": [
    {
      "id": "hist_123",
      "statusCode": 200,
      "durationMs": 83,
      "createdAt": "2026-04-24T10:00:00Z",
      "caseName": "Normal user",
      "request": {
        "headers": {
          "accept": "application/json"
        },
        "body": {
          "preview": ""
        }
      },
      "responseHeaders": {
        "content-type": "application/json"
      },
      "responseBody": "{\"id\":\"10001\",\"status\":\"active\"}",
      "responsePreview": "{\"id\":\"10001\",\"status\":\"active\"}"
    }
  ]
}
```

## AI Notes

Each request should expose a short AI-readable note:

- What this request is used for.
- Which business situation it helps debug.
- Parameter meanings.
- Response field meanings.
- Known caveats.
- Whether the request has side effects.

The app can later generate a draft from request shape, case names, and response
examples, but the human-edited note is authoritative.

## Redaction Rules

AI-visible output must redact:

- Authorization headers.
- Cookies.
- API keys.
- Tokens.
- Passwords.
- Secret environment variables.
- Fields matching configured sensitive names.

Suggested sensitive field patterns:

```text
authorization
cookie
token
secret
password
passwd
api_key
apikey
session
credential
```

## Error Codes

```text
REQUEST_NOT_FOUND
CASE_NOT_FOUND
ENVIRONMENT_NOT_FOUND
VARIABLE_MISSING
SECRET_UNAVAILABLE
HTTP_TIMEOUT
HTTP_NETWORK_ERROR
REDACTION_FAILED
```

## Agent Workflow

Recommended AI workflow:

1. Call `search_requests` with the user's debugging goal.
2. Call `get_request_detail` for the best match.
3. Call `list_cases` if the correct scenario is unclear.
4. Choose the matching case by name and description.
5. Call `run_request_case`.
6. Summarize the result with status, duration, and redacted response preview.

Agents should prefer existing cases over constructing new ad hoc requests.
