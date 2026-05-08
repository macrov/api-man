#!/usr/bin/env node

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  createCase as createStoredCase,
  createRequest as createStoredRequest,
  CURRENT_SCHEMA_VERSION,
  defaultDatabasePath,
  loadWorkspace,
  storageStatus
} from "../lib/workspace-store.js";
import {
  buildCurlCommand,
  draftFromCurl,
  parseCurlCommand
} from "../lib/curl.js";
import {
  getRequestDetail as getRequestDetailAccess,
  getResponseHistory as getResponseHistoryAccess,
  listCases as listCasesAccess,
  listRequests as listRequestsAccess,
  runRequestCase as runRequestCaseAccess,
  searchRequests as searchRequestsAccess,
  UserFacingError
} from "../lib/ai-access.js";
import {
  installNativeApp,
  nativeAppStatus,
  openNativeApp,
  uninstallNativeApp
} from "../lib/native-app.js";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const args = process.argv.slice(2);
const command = args[0] ?? "open";

let workspaceCache;

switch (command) {
  case "help":
  case "--help":
  case "-h":
    printHelp();
    break;
  case "version":
  case "--version":
  case "-v":
    printVersion();
    break;
  case "open":
    openApp();
    break;
  case "install-app":
    installApp();
    break;
  case "uninstall-app":
    uninstallApp();
    break;
  case "update":
    updateApp();
    break;
  case "doctor":
    printDoctor();
    break;
  case "storage":
    printStorage();
    break;
  case "import-curl":
    importCurl(args);
    break;
  case "export-curl":
    exportCurl(args);
    break;
  case "list":
    listRequests(args);
    break;
  case "search":
    searchRequests(args);
    break;
  case "inspect":
    inspectRequest(args);
    break;
  case "run":
    await runRequest(args);
    break;
  case "mcp":
    runMCPServer().catch((error) => {
      console.error(errorMessage(error));
      process.exitCode = 1;
    });
    break;
  default:
    console.error(`Unknown command: ${command}`);
    printHelp();
    process.exitCode = 1;
}

const MCP_PROTOCOL_VERSION = "2025-11-25";

const MCP_TOOLS = [
  {
    name: "list_requests",
    title: "List APIMan requests",
    description: "List saved requests with collection/folder paths, names, methods, AI notes, and case summaries.",
    inputSchema: {
      type: "object",
      properties: {
        collectionId: {
          type: "string",
          description: "Optional collection ID filter."
        },
        includeArchived: {
          type: "boolean",
          description: "Reserved for future archived items; ignored in v0."
        }
      },
      additionalProperties: false
    }
  },
  {
    name: "search_requests",
    title: "Search APIMan requests",
    description: "Search collection paths, folder paths, request names, descriptions, AI notes, case names, and case descriptions.",
    inputSchema: {
      type: "object",
      properties: {
        query: {
          type: "string",
          description: "Search query."
        },
        limit: {
          type: "number",
          description: "Maximum number of matches to return."
        }
      },
      required: ["query"],
      additionalProperties: false
    }
  },
  {
    name: "get_request_detail",
    title: "Get request detail",
    description: "Return AI-readable request metadata, collection path, variables, headers, body, auth, AI notes, and cases.",
    inputSchema: {
      type: "object",
      properties: {
        request: {
          type: "string",
          description: "Request ID or exact request name."
        }
      },
      required: ["request"],
      additionalProperties: false
    }
  },
  {
    name: "list_cases",
    title: "List request cases",
    description: "List reusable cases for a request, including case names, descriptions, variables, headers, body overrides, and lock state.",
    inputSchema: {
      type: "object",
      properties: {
        request: {
          type: "string",
          description: "Request ID or exact request name."
        }
      },
      required: ["request"],
      additionalProperties: false
    }
  },
  {
    name: "run_request_case",
    title: "Run request case",
    description: "Run a saved request case in the selected environment and return resolved request details, case variables, response, and history ID.",
    inputSchema: {
      type: "object",
      properties: {
        request: {
          type: "string",
          description: "Request ID or exact request name."
        },
        case: {
          type: "string",
          description: "Case ID or exact case name. Defaults to the request default case."
        },
        environment: {
          type: "string",
          description: "Environment slug, ID, or name. Defaults to the workspace default environment."
        },
      },
      required: ["request"],
      additionalProperties: false
    }
  },
  {
    name: "get_response_history",
    title: "Get response history",
    description: "Return recent redacted response history for a request or one of its cases.",
    inputSchema: {
      type: "object",
      properties: {
        request: {
          type: "string",
          description: "Request ID or exact request name."
        },
        case: {
          type: "string",
          description: "Optional case ID or exact case name."
        },
        limit: {
          type: "number",
          description: "Maximum number of history rows to return."
        }
      },
      required: ["request"],
      additionalProperties: false
    }
  }
];

async function runMCPServer() {
  let buffer = "";

  for await (const chunk of process.stdin) {
    buffer += chunk.toString("utf8");
    let newlineIndex = buffer.indexOf("\n");

    while (newlineIndex !== -1) {
      const line = buffer.slice(0, newlineIndex).trim();
      buffer = buffer.slice(newlineIndex + 1);

      if (line) {
        await handleMCPLine(line);
      }

      newlineIndex = buffer.indexOf("\n");
    }
  }
}

async function handleMCPLine(line) {
  let message;
  try {
    message = JSON.parse(line);
  } catch (error) {
    writeMCP(errorResponse(null, -32700, "Parse error", String(error)));
    return;
  }

  if (Array.isArray(message)) {
    const responses = [];
    for (const item of message) {
      const response = await handleMCPMessage(item);
      if (response) {
        responses.push(response);
      }
    }
    if (responses.length > 0) {
      writeMCP(responses);
    }
    return;
  }

  const response = await handleMCPMessage(message);
  if (response) {
    writeMCP(response);
  }
}

async function handleMCPMessage(message) {
  if (!message || message.jsonrpc !== "2.0" || typeof message.method !== "string") {
    return errorResponse(message?.id ?? null, -32600, "Invalid Request");
  }

  const hasID = Object.hasOwn(message, "id");

  try {
    switch (message.method) {
      case "initialize":
        return successResponse(message.id, {
          protocolVersion: message.params?.protocolVersion ?? MCP_PROTOCOL_VERSION,
          capabilities: {
            tools: {
              listChanged: false
            }
          },
          serverInfo: {
            name: "api-man",
            title: "APIMan",
            version: readPackageVersion()
          }
        });
      case "notifications/initialized":
        return undefined;
      case "ping":
        return hasID ? successResponse(message.id, {}) : undefined;
      case "tools/list":
        return successResponse(message.id, { tools: MCP_TOOLS });
      case "tools/call":
        return successResponse(message.id, await callMCPTool(message.params ?? {}));
      default:
        return hasID ? errorResponse(message.id, -32601, `Method not found: ${message.method}`) : undefined;
    }
  } catch (error) {
    return hasID ? errorResponse(message.id, -32603, "Internal error", errorMessage(error)) : undefined;
  }
}

async function callMCPTool(params) {
  const name = params.name;
  const input = params.arguments ?? {};

  try {
    switch (name) {
      case "list_requests":
        return toolResult({ requests: listRequestsAccess(input) });
      case "search_requests":
        return toolResult({ matches: searchRequestsAccess(input) });
      case "get_request_detail":
        return toolResult(getRequestDetailAccess(input));
      case "list_cases":
        return toolResult(listCasesAccess(input));
      case "run_request_case":
        return toolResult(await runRequestCaseAccess(input));
      case "get_response_history":
        return toolResult({ history: getResponseHistoryAccess(input) });
      default:
        throw new UserFacingError("TOOL_NOT_FOUND", `Unknown tool: ${name}`);
    }
  } catch (error) {
    if (error instanceof UserFacingError) {
      return toolResult({
        code: error.code,
        message: error.message
      }, true);
    }

    return toolResult({
      code: "INTERNAL_ERROR",
      message: errorMessage(error)
    }, true);
  }
}

function toolResult(value, isError = false) {
  return {
    content: [
      {
        type: "text",
        text: JSON.stringify(value, null, 2)
      }
    ],
    structuredContent: value,
    isError
  };
}

function successResponse(id, result) {
  return {
    jsonrpc: "2.0",
    id,
    result
  };
}

function errorResponse(id, code, message, data) {
  return {
    jsonrpc: "2.0",
    id,
    error: {
      code,
      message,
      ...(data === undefined ? {} : { data })
    }
  };
}

function writeMCP(message) {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

function printHelp() {
  console.log(`api-man

Usage:
  api-man open
  api-man install-app
  api-man uninstall-app
  api-man version
  api-man update
  api-man doctor [--json]
  api-man storage [--json] [--init]
  api-man import-curl "<curl command>" [--collection <id>] [--name <name>] [--case-name <name>] [--duplicate case|new|skip|error] [--dry-run] [--json]
  api-man export-curl <request-name-or-id> --case <case-name-or-id> [--env <env-slug>] [--json]
  api-man list [--json]
  api-man search <query> [--json]
  api-man inspect <request-name-or-id> [--json]
  api-man run <request-name-or-id> --case <case-name-or-id> [--env <env-slug>] [--json]
  api-man mcp
`);
}

function printVersion() {
  console.log(readPackageVersion());
}

function readPackageVersion() {
  const pkgPath = [
    path.resolve(__dirname, "../../package.json"),
    path.resolve(__dirname, "../package.json")
  ].find((candidate) => fs.existsSync(candidate));

  if (!pkgPath) {
    return "0.0.0";
  }

  const pkg = JSON.parse(fs.readFileSync(pkgPath, "utf8"));
  return pkg.version;
}

function errorMessage(error) {
  return error instanceof Error ? error.message : String(error);
}

function openApp() {
  try {
    const appPath = openNativeApp({ installIfMissing: true });
    if (hasFlag(args, "--json")) {
      printJson({ status: "opened", appPath });
    } else {
      console.log(`Opened APIMan native app: ${appPath}`);
    }
  } catch (error) {
    if (hasFlag(args, "--json")) {
      printJson({ status: "failed", error: errorMessage(error) });
    } else {
      console.error(errorMessage(error));
      console.error("Run `api-man update` to reinstall the native app.");
    }
    process.exitCode = 1;
  }
}

function installApp() {
  try {
    const appPath = installNativeApp({ force: true, quiet: hasFlag(args, "--json") });
    if (hasFlag(args, "--json")) {
      printJson({ status: "installed", appPath });
    }
  } catch (error) {
    if (hasFlag(args, "--json")) {
      printJson({ status: "failed", error: errorMessage(error) });
    } else {
      console.error(errorMessage(error));
    }
    process.exitCode = 1;
  }
}

function uninstallApp() {
  try {
    const result = uninstallNativeApp({ quiet: hasFlag(args, "--json") });
    if (hasFlag(args, "--json")) {
      printJson({
        status: result.removedApp || result.removedManifest ? "uninstalled" : "not-installed",
        ...result
      });
    }
  } catch (error) {
    if (hasFlag(args, "--json")) {
      printJson({ status: "failed", error: errorMessage(error) });
    } else {
      console.error(errorMessage(error));
    }
    process.exitCode = 1;
  }
}

function updateApp() {
  installApp();
}

function printDoctor() {
  const status = nativeAppStatus();
  const swift = spawnSync("swift", ["--version"], { encoding: "utf8" });
  let storage;
  try {
    storage = storageStatus();
  } catch (error) {
    storage = {
      databasePath: defaultDatabasePath(),
      fixtureMode: process.env.API_MAN_USE_FIXTURE === "1",
      currentSchemaVersion: CURRENT_SCHEMA_VERSION,
      error: errorMessage(error)
    };
  }
  const doctor = {
    ...status,
    packageVersion: readPackageVersion(),
    swiftAvailable: swift.status === 0,
    swiftVersion: swift.status === 0 ? swift.stdout.split("\n")[0] : null,
    storage
  };
  const guidedDoctor = addDoctorGuidance(doctor);

  if (hasFlag(args, "--json")) {
    printJson(guidedDoctor);
    return;
  }

  console.log(`Status: ${guidedDoctor.ready ? "ready" : "needs attention"}`);
  console.log(`Platform: ${guidedDoctor.platform}`);
  console.log(`Native app: ${guidedDoctor.installed ? guidedDoctor.appPath : "not installed"}`);
  console.log(`Package: ${guidedDoctor.packageVersion}`);
  console.log(`App version: ${guidedDoctor.nativeAppVersion ?? "not installed"}`);
  console.log(`Install dir: ${guidedDoctor.installDir}`);
  console.log(`Swift: ${guidedDoctor.swiftVersion ?? "not available"}`);
  console.log(`Database: ${guidedDoctor.storage.databasePath}`);
  console.log(`Schema: ${guidedDoctor.storage.schemaVersion ?? "not initialized"} / ${guidedDoctor.storage.currentSchemaVersion}`);

  if (guidedDoctor.issues.length > 0) {
    console.log("");
    console.log("Issues:");
    for (const issue of guidedDoctor.issues) {
      console.log(`- ${issue.message}`);
    }
  }

  console.log("");
  console.log("Next steps:");
  for (const action of guidedDoctor.actions) {
    console.log(`- ${action}`);
  }
}

function addDoctorGuidance(doctor) {
  const issues = doctorIssues(doctor);
  return {
    ...doctor,
    ready: issues.length === 0,
    issues,
    actions: doctorActions(issues)
  };
}

function doctorIssues(doctor) {
  const issues = [];

  if (!doctor.supported) {
    issues.push({
      code: "platform_unsupported",
      severity: "error",
      message: "The native APIMan app only runs on macOS."
    });
  }

  if (doctor.supported && !doctor.installed) {
    issues.push({
      code: "native_app_missing",
      severity: "warning",
      message: `The native app is not installed under ${doctor.installDir}.`
    });
  }

  if (
    doctor.supported &&
    !doctor.installed &&
    !doctor.bundledAppAvailable &&
    !doctor.swiftAvailable
  ) {
    issues.push({
      code: "native_build_unavailable",
      severity: "error",
      message: "No bundled app artifact was found, and Swift is not available for a source build."
    });
  }

  if (
    doctor.installed &&
    doctor.packageVersion &&
    doctor.nativeAppVersion &&
    doctor.packageVersion !== doctor.nativeAppVersion
  ) {
    issues.push({
      code: "native_app_version_mismatch",
      severity: "warning",
      message: `The CLI package is ${doctor.packageVersion}, but the installed app is ${doctor.nativeAppVersion}.`
    });
  }

  if (doctor.storage.error) {
    issues.push({
      code: "storage_check_failed",
      severity: "error",
      message: `Storage check failed: ${doctor.storage.error}`
    });
  } else if (doctor.storage.compatible === false) {
    issues.push({
      code: "storage_schema_too_new",
      severity: "error",
      message: `The workspace database schema is ${doctor.storage.schemaVersion}, but this package supports ${doctor.storage.currentSchemaVersion}.`
    });
  }

  return issues;
}

function doctorActions(issues) {
  if (issues.length === 0) {
    return ["No action needed. Run `api-man open` to start APIMan."];
  }

  const actions = [];
  const codes = new Set(issues.map((issue) => issue.code));

  if (codes.has("platform_unsupported")) {
    actions.push("Use the native app on macOS. CLI inspection commands can still run where supported.");
  }
  if (codes.has("native_app_missing") || codes.has("native_app_version_mismatch")) {
    actions.push("Run `api-man update` to install or refresh ApiMan.app.");
  }
  if (codes.has("native_build_unavailable")) {
    actions.push("Install a package with `dist/ApiMan.app.zip`, or install Xcode Command Line Tools for Swift builds.");
  }
  if (codes.has("storage_schema_too_new")) {
    actions.push("Install a newer APIMan package before opening this workspace.");
  }
  if (codes.has("storage_check_failed")) {
    actions.push("Run `api-man storage --init` to initialize storage, then rerun `api-man doctor`.");
  }

  return [...new Set(actions)];
}

function importCurl(argv) {
  const curlCommand = argv[1] ?? "";
  if (!curlCommand.trim()) {
    console.error("Missing curl command.");
    process.exitCode = 1;
    return;
  }

  try {
    const { draft, parsed } = draftFromCurl(curlCommand, {
      collectionId: getOption(argv, "--collection"),
      name: getOption(argv, "--name"),
      caseName: getOption(argv, "--case-name")
    });
    const duplicateMode = importDuplicateMode(argv);
    const duplicate = findDuplicateImportRequest(draft);

    if (hasFlag(argv, "--dry-run")) {
      const result = {
        status: "parsed",
        draft: requestDraftOutput(draft),
        duplicate: duplicateImportOutput(duplicate, duplicateMode),
        warnings: parsed.warnings
      };
      if (hasFlag(argv, "--json")) {
        printJson(result);
      } else {
        printImportSummary(result);
      }
      return;
    }

    if (duplicate && duplicateMode === "error") {
      throw new Error(`Duplicate request found: ${duplicate.request.name}. Use --duplicate case, new, or skip.`);
    }

    if (duplicate && duplicateMode === "skip") {
      const result = {
        status: "skipped",
        requestId: duplicate.request.id,
        collectionId: duplicate.collection.id,
        request: {
          id: duplicate.request.id,
          name: duplicate.request.name,
          method: duplicate.request.method,
          urlTemplate: duplicate.request.urlTemplate
        },
        duplicate: duplicateImportOutput(duplicate, duplicateMode),
        warnings: parsed.warnings
      };

      if (hasFlag(argv, "--json")) {
        printJson(result);
        return;
      }

      printImportSummary(result);
      return;
    }

    if (duplicate && duplicateMode === "case") {
      const created = createStoredCase(draft.initialCase, duplicate.request.id);
      const result = {
        status: "case-created",
        requestId: duplicate.request.id,
        caseId: created.caseId,
        collectionId: duplicate.collection.id,
        request: {
          id: duplicate.request.id,
          name: duplicate.request.name,
          method: duplicate.request.method,
          urlTemplate: duplicate.request.urlTemplate,
          authType: duplicate.request.auth?.type ?? "none",
          bodyMode: duplicate.request.bodyMode ?? "none"
        },
        case: {
          id: created.caseId,
          name: draft.initialCase.name,
          variables: draft.initialCase.variables
        },
        duplicate: duplicateImportOutput(duplicate, duplicateMode),
        warnings: parsed.warnings
      };

      if (hasFlag(argv, "--json")) {
        printJson(result);
        return;
      }

      printImportSummary(result);
      return;
    }

    const created = createStoredRequest(draft);
    const result = {
      status: "created",
      requestId: created.requestId,
      caseId: created.caseId,
      collectionId: created.collectionId,
      request: {
        id: created.requestId,
        name: draft.name,
        method: draft.method,
        urlTemplate: draft.urlTemplate,
        authType: draft.auth.type,
        bodyMode: draft.bodyMode
      },
      duplicate: duplicateImportOutput(duplicate, duplicateMode),
      warnings: parsed.warnings
    };

    if (hasFlag(argv, "--json")) {
      printJson(result);
      return;
    }

    printImportSummary(result);
  } catch (error) {
    console.error(errorMessage(error));
    process.exitCode = 1;
  }
}

function printImportSummary(result) {
  if (result.status === "created") {
    console.log(`Created ${result.request.method} ${result.request.name}`);
    console.log(`Request ID: ${result.requestId}`);
    console.log(`Case ID: ${result.caseId}`);
  } else if (result.status === "case-created") {
    console.log(`Added case ${result.case.name} to ${result.request.method} ${result.request.name}`);
    console.log(`Request ID: ${result.requestId}`);
    console.log(`Case ID: ${result.caseId}`);
  } else if (result.status === "skipped") {
    console.log(`Skipped duplicate ${result.request.method} ${result.request.name}`);
    console.log(`Request ID: ${result.requestId}`);
  } else {
    console.log(`${result.draft.method} ${result.draft.name}`);
    console.log(`URL: ${result.draft.urlTemplate}`);
    console.log(`Auth: ${result.draft.auth.type}`);
    console.log(`Body: ${result.draft.body.mode}`);
    if (result.duplicate?.found) {
      console.log(`Duplicate: ${result.duplicate.request.method} ${result.duplicate.request.name}`);
      console.log(`Action: ${result.duplicate.action}`);
    }
  }

  for (const warning of result.warnings ?? []) {
    console.log(`Warning: ${warning}`);
  }
}

function requestDraftOutput(draft) {
  return {
    collectionID: draft.collectionID,
    name: draft.name,
    description: draft.description,
    method: draft.method,
    urlTemplate: draft.urlTemplate,
    auth: draft.auth,
    headers: draft.headers,
    body: {
      mode: draft.bodyMode,
      template: draft.bodyTemplate
    },
    aiNotes: draft.aiSummary,
    initialCase: {
      name: draft.initialCase?.name ?? "Draft",
      description: draft.initialCase?.description ?? "",
      variables: draft.initialCase?.variables ?? {},
      headerOverrides: draft.initialCase?.headerOverrides ?? {},
      body: {
        modeOverride: draft.initialCase?.bodyModeOverride ?? null,
        override: draft.initialCase?.bodyOverride ?? ""
      },
      isLocked: draft.initialCase?.isLocked ?? false
    }
  };
}

function importDuplicateMode(argv) {
  const mode = (getOption(argv, "--duplicate") ?? getOption(argv, "--on-duplicate") ?? "case").toLowerCase();
  if (!["case", "new", "skip", "error"].includes(mode)) {
    throw new Error(`Unsupported duplicate mode: ${mode}. Use case, new, skip, or error.`);
  }
  return mode;
}

function findDuplicateImportRequest(draft) {
  const workspace = getWorkspace();
  const collectionID = draft.collectionID ?? draft.collectionId ?? workspace.collections[0]?.id;
  if (!collectionID) {
    return null;
  }

  return flattenRequests(workspace).find(({ collection, request }) =>
    collection.id === collectionID
      && request.method === draft.method
      && normalizeURLTemplate(request.urlTemplate) === normalizeURLTemplate(draft.urlTemplate)
  ) ?? null;
}

function duplicateImportOutput(duplicate, action) {
  if (!duplicate) {
    return {
      found: false,
      action: "create-request"
    };
  }

  return {
    found: true,
    action: action === "case" ? "add-case" : action,
    request: {
      id: duplicate.request.id,
      name: duplicate.request.name,
      method: duplicate.request.method,
      urlTemplate: duplicate.request.urlTemplate,
      collectionPath: duplicate.collectionPath
    }
  };
}

function normalizeURLTemplate(value) {
  return String(value ?? "")
    .trim()
    .replace(/[?&]$/, "")
    .replace(/\/+$/, "");
}

function exportCurl(argv) {
  const requestIdOrAlias = argv[1];
  const caseIdOrAlias = getOption(argv, "--case");
  const envSlug = getOption(argv, "--env");

  if (!requestIdOrAlias) {
    console.error("Missing request name or ID.");
    process.exitCode = 1;
    return;
  }

  const found = findRequest(requestIdOrAlias);
  if (!found) {
    console.error(`Request not found: ${requestIdOrAlias}`);
    process.exitCode = 1;
    return;
  }

  const workspace = getWorkspace();
  const environment = findEnvironment(workspace, envSlug);
  if (!environment) {
    console.error(`Environment not found: ${envSlug ?? "default"}`);
    process.exitCode = 1;
    return;
  }

  const request = found.request;
  const requestCase = caseIdOrAlias
    ? findCase(request, caseIdOrAlias)
    : request.cases.find((item) => item.isDefault) ?? request.cases[0];

  if (!requestCase) {
    console.error(`Case not found: ${caseIdOrAlias}`);
    process.exitCode = 1;
    return;
  }

  const resolved = resolveRequest(request, requestCase, environment);
  const command = buildCurlCommand({
    method: request.method,
    url: resolved.url,
    headers: resolved.headers,
    body: resolved.body
  });

  if (hasFlag(argv, "--json")) {
    printJson({
      request: {
        id: request.id,
        name: request.name
      },
      case: {
        id: requestCase.id,
        name: requestCase.name
      },
      environment: environment.slug,
      command
    });
    return;
  }

  console.log(command);
}

function printStorage() {
  const storage = storageStatus({ initialize: hasFlag(args, "--init") });

  if (hasFlag(args, "--json")) {
    printJson(storage);
    return;
  }

  console.log(`Database: ${storage.databasePath}`);
  console.log(`Fixture mode: ${storage.fixtureMode ? "on" : "off"}`);
  console.log(`Exists: ${storage.exists ? "yes" : "no"}`);
  console.log(`Schema: ${storage.schemaVersion ?? "not initialized"} / ${storage.currentSchemaVersion}`);
  console.log(`Compatible: ${storage.compatible ? "yes" : "no"}`);
}

function listRequests(argv) {
  const rows = listRequestsAccess({});

  if (hasFlag(argv, "--json")) {
    printJson({ requests: rows });
    return;
  }

  for (const row of rows) {
    console.log(`${row.method.padEnd(6)} ${row.requestName} · ${row.collectionPath} · ${row.caseCount} cases`);
    if (row.description) {
      console.log(`       ${row.description}`);
    }
  }
}

function searchRequests(argv) {
  const query = argv.slice(1).filter((arg) => !arg.startsWith("--")).join(" ").trim();
  if (!query) {
    console.error("Missing search query.");
    process.exitCode = 1;
    return;
  }

  const matches = searchRequestsAccess({ query });

  if (hasFlag(argv, "--json")) {
    printJson({ matches });
    return;
  }

  if (matches.length === 0) {
    console.log("No matches.");
    return;
  }

  for (const match of matches) {
    console.log(`${match.method.padEnd(6)} ${match.requestName} · ${match.collectionPath}`);
    if (match.description) {
      console.log(`       ${match.description}`);
    }
  }
}

function inspectRequest(argv) {
  const requestIdOrAlias = argv[1];
  if (!requestIdOrAlias) {
    console.error("Missing request name or ID.");
    process.exitCode = 1;
    return;
  }

  let detail;
  try {
    detail = getRequestDetailAccess({ request: requestIdOrAlias });
  } catch (error) {
    console.error(errorMessage(error));
    process.exitCode = 1;
    return;
  }

  if (hasFlag(argv, "--json")) {
    printJson(detail);
    return;
  }

  console.log(`${detail.method} ${detail.requestName}`);
  console.log(`Path: ${detail.collectionPath}`);
  console.log(detail.description);
  console.log(`URL: ${detail.urlTemplate}`);
  console.log(`Auth: ${detail.auth.type}`);
  console.log(`Body: ${detail.body.mode}`);
  if (detail.aiNotes) {
    console.log(`AI Notes: ${detail.aiNotes}`);
  }
  console.log("");
  console.log("Cases:");
  for (const requestCase of detail.cases) {
    const marker = requestCase.isDefault ? "*" : "-";
    const lock = requestCase.isLocked ? " [locked]" : "";
    console.log(`  ${marker} ${requestCase.caseName}${lock} - ${requestCase.description}`);
  }
}

async function runRequest(argv) {
  const requestIdOrAlias = argv[1];
  const caseIdOrAlias = getOption(argv, "--case");
  const envSlug = getOption(argv, "--env");

  if (!requestIdOrAlias) {
    console.error("Missing request name or ID.");
    process.exitCode = 1;
    return;
  }

  try {
    const result = await runRequestCaseAccess({
      request: requestIdOrAlias,
      case: caseIdOrAlias,
      environment: envSlug
    });

    if (hasFlag(argv, "--json")) {
      printJson(result);
      return;
    }

    if (result.status !== "executed") {
      console.error(`${result.request.method} ${result.request.resolvedUrl}`);
      console.error(`Failed after ${result.response.durationMs} ms: ${result.response.errorMessage}`);
      process.exitCode = 1;
      return;
    }

    console.log(`${result.request.method} ${result.request.resolvedUrl}`);
    console.log(`Path: ${result.request.collectionPath}`);
    console.log(`Case: ${result.case.caseName}`);
    console.log(`Environment: ${result.environment.environmentName ?? result.environment.environmentKey}`);
    console.log(`Status: ${result.response.statusCode} ${result.response.statusText} (${result.response.durationMs} ms)`);
    console.log(result.response.bodyPreview);
  } catch (error) {
    if (hasFlag(argv, "--json")) {
      printJson({
        status: "failed",
        error: errorMessage(error)
      });
    } else {
      console.error(errorMessage(error));
    }

    process.exitCode = 1;
  }
}

function flattenRequests(data) {
  return data.collections.flatMap((collection) => {
    const rows = [];
    const appendRequests = (requests = [], folderNames = []) => {
      for (const request of requests) {
        rows.push({
          collection,
          folderPath: folderNames.join(" / "),
          collectionPath: [collection.name, ...folderNames].join(" / "),
          request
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

function findRequest(requestIdOrAlias) {
  const normalized = String(requestIdOrAlias ?? "").toLowerCase();
  return flattenRequests(getWorkspace()).find(({ request }) =>
    request.id === requestIdOrAlias
      || request.alias === requestIdOrAlias
      || request.name.toLowerCase() === normalized
  );
}

function findCase(request, caseIdOrAlias) {
  const normalized = String(caseIdOrAlias ?? "").toLowerCase();
  return request.cases.find((item) =>
    item.id === caseIdOrAlias
      || item.alias === caseIdOrAlias
      || item.name.toLowerCase() === normalized
  );
}

function getWorkspace() {
  workspaceCache ??= loadWorkspace();
  return workspaceCache;
}

function findEnvironment(workspace, environmentRef) {
  if (!environmentRef) {
    return workspace.environments.find((env) => env.isDefault) ?? workspace.environments[0];
  }

  return workspace.environments.find((env) =>
    env.slug === environmentRef || env.id === environmentRef || env.name === environmentRef
  );
}

function toAIRequestCard(request) {
  return {
    id: request.id,
    name: request.name,
    description: request.description,
    method: request.method,
    urlTemplate: request.urlTemplate,
    auth: authSummary(request.auth),
    headers: redactHeaders(request.headers ?? {}),
    body: {
      mode: request.bodyMode ?? "none",
      templatePreview: previewBodyTemplate(request.bodyTemplate ?? "")
    },
    aiNotes: request.aiSummary,
    cases: request.cases.map((requestCase) => ({
      id: requestCase.id,
      name: requestCase.name,
      description: requestCase.description,
      variables: requestCase.variables ?? {},
      headerOverrides: redactHeaders(requestCase.headerOverrides ?? {}),
      body: {
        modeOverride: requestCase.bodyModeOverride ?? null,
        overridePreview: previewBodyTemplate(requestCase.bodyOverride ?? "")
      },
      isDefault: requestCase.isDefault,
      isLocked: requestCase.isLocked
    }))
  };
}

function resolveRequest(request, requestCase, environment) {
  const variables = {
    ...(environment.variables ?? {}),
    ...(requestCase.variables ?? {})
  };

  let url = request.urlTemplate;
  for (const [key, value] of Object.entries(variables)) {
    url = url.replaceAll(`{{${key}}}`, value);
    url = url.replaceAll(`:${key}`, encodeURIComponent(value));
  }

  const headers = {
    ...(request.headers ?? {}),
    ...(requestCase.headerOverrides ?? {})
  };

  for (const [key, value] of Object.entries(headers)) {
    headers[key] = String(value).replace(/\{\{([^}]+)\}\}/g, (_, name) => variables[name] ?? `{{${name}}}`);
  }
  applyAuth(request.auth ?? { type: "none" }, headers, variables);

  const bodyMode = requestCase.bodyModeOverride ?? request.bodyMode ?? "none";
  const bodyTemplate = String(requestCase.bodyOverride ?? "").trim()
    ? requestCase.bodyOverride
    : request.bodyTemplate ?? "";
  const body = resolveBody(bodyTemplate, bodyMode, headers, variables);

  return {
    url,
    headers,
    displayHeaders: redactHeaders(headers),
    body,
    bodyMode,
    displayBody: body === undefined ? null : previewBodyTemplate(body)
  };
}

function applyAuth(auth, headers, variables) {
  switch (auth?.type ?? "none") {
    case "none":
      return;
    case "bearer": {
      const token = resolveInlineTemplate(auth.bearerToken ?? "", variables).trim();
      if (token) {
        headers.Authorization = `Bearer ${token}`;
      }
      return;
    }
    case "basic": {
      const username = resolveInlineTemplate(auth.username ?? "", variables);
      const password = resolveInlineTemplate(auth.password ?? "", variables);
      const raw = `${username}:${password}`;
      if (raw.trim()) {
        headers.Authorization = `Basic ${Buffer.from(raw, "utf8").toString("base64")}`;
      }
      return;
    }
    case "api-key-header": {
      const name = resolveInlineTemplate(auth.apiKeyHeader ?? "", variables).trim();
      const value = resolveInlineTemplate(auth.apiKeyValue ?? "", variables);
      if (name) {
        headers[name] = value;
      }
      return;
    }
    default:
      return;
  }
}

function resolveBody(template, mode, headers, variables) {
  if (!mode || mode === "none") {
    return undefined;
  }

  const body = resolveInlineTemplate(template, variables);
  if (!body.trim()) {
    return undefined;
  }

  switch (mode) {
    case "json":
      ensureHeader(headers, "content-type", "application/json");
      break;
    case "text":
      ensureHeader(headers, "content-type", "text/plain; charset=utf-8");
      break;
    case "form-url-encoded":
      ensureHeader(headers, "content-type", "application/x-www-form-urlencoded");
      break;
    default:
      break;
  }

  return body;
}

function ensureHeader(headers, key, value) {
  const exists = Object.keys(headers).some((item) => item.toLowerCase() === key.toLowerCase());
  if (!exists) {
    headers[key] = value;
  }
}

function resolveInlineTemplate(template, variables) {
  return String(template ?? "").replace(/\{\{([^}]+)\}\}/g, (_, name) => variables[name] ?? `{{${name}}}`);
}

function authSummary(auth) {
  const type = auth?.type ?? "none";
  switch (type) {
    case "api-key-header":
      return {
        type,
        header: auth?.apiKeyHeader ?? ""
      };
    case "bearer":
    case "basic":
      return {
        type,
        configured: [
          auth?.bearerToken,
          auth?.username,
          auth?.password
        ].some((value) => String(value ?? "").trim().length > 0)
      };
    default:
      return { type: "none" };
  }
}

function previewBodyTemplate(value) {
  const redacted = redactSensitiveText(String(value ?? ""));
  return redacted.length > 1600 ? `${redacted.slice(0, 1600)}\n\n[preview truncated]` : redacted;
}

function redactHeaders(headers) {
  const redacted = {};
  for (const [key, value] of Object.entries(headers)) {
    if (isSensitiveHeaderName(key)) {
      redacted[key] = "[REDACTED]";
    } else {
      redacted[key] = value;
    }
  }
  return redacted;
}

function isSensitiveHeaderName(key) {
  const normalized = key.toLowerCase();
  return normalized === "authorization"
    || normalized === "cookie"
    || normalized === "set-cookie"
    || /(^|[-_])(token|secret|password|passwd|api[-_]?key|apikey|session)([-_]|$)/i.test(normalized);
}

function previewBody(body) {
  const redacted = redactSensitiveText(formatMaybeJSON(body));
  const maxLength = 8000;

  if (redacted.length <= maxLength) {
    return redacted;
  }

  return `${redacted.slice(0, maxLength)}\n\n[CLI preview truncated]`;
}

function formatMaybeJSON(body) {
  try {
    return JSON.stringify(JSON.parse(body), null, 2);
  } catch {
    return body;
  }
}

function redactSensitiveText(value) {
  return value
    .replace(/("?)(token|secret|password|passwd|api_key|apikey|session|credential)\1\s*[:=]\s*("[^"]+"|[^\s,}]+)/gi, "$1$2$1: [REDACTED]")
    .replace(/(authorization\s*[:=]\s*)(bearer\s+)?[^\s,}]+/gi, "$1[REDACTED]");
}

function getOption(argv, name) {
  const index = argv.indexOf(name);
  if (index === -1) {
    return undefined;
  }
  return argv[index + 1];
}

function hasFlag(argv, flag) {
  return argv.includes(flag);
}

function printJson(value) {
  console.log(JSON.stringify(value, null, 2));
}
