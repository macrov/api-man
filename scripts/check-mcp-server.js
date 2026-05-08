#!/usr/bin/env node

const { spawn } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "apiman-mcp."));
const databasePath = path.join(tempDir, "apiman.sqlite");

const server = spawn(process.execPath, [path.join(rootDir, "cli/bin/api-man.js"), "mcp"], {
  cwd: rootDir,
  env: {
    ...process.env,
    API_MAN_STRICT_STORAGE: "1",
    API_MAN_DB_PATH: databasePath
  },
  stdio: ["pipe", "pipe", "pipe"]
});

let stdout = "";
let stderr = "";

server.stdout.on("data", (chunk) => {
  stdout += chunk.toString("utf8");
});

server.stderr.on("data", (chunk) => {
  stderr += chunk.toString("utf8");
});

const messages = [
  {
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: {
      protocolVersion: "2025-11-25",
      capabilities: {},
      clientInfo: {
        name: "api-man-smoke",
        version: "0"
      }
    }
  },
  {
    jsonrpc: "2.0",
    method: "notifications/initialized"
  },
  {
    jsonrpc: "2.0",
    id: 2,
    method: "tools/list"
  },
  {
    jsonrpc: "2.0",
    id: 3,
    method: "tools/call",
    params: {
      name: "search_requests",
      arguments: {
        query: "user",
        limit: 5
      }
    }
  },
  {
    jsonrpc: "2.0",
    id: 4,
    method: "tools/call",
    params: {
      name: "get_request_detail",
      arguments: {
        request: "Get demo user"
      }
    }
  },
  {
    jsonrpc: "2.0",
    id: 5,
    method: "tools/call",
    params: {
      name: "list_cases",
      arguments: {
        request: "Get demo user"
      }
    }
  },
  {
    jsonrpc: "2.0",
    id: 6,
    method: "tools/call",
    params: {
      name: "run_request_case",
      arguments: {
        request: "Get demo user",
        case: "Leanne Graham",
        environment: "demo"
      }
    }
  },
  {
    jsonrpc: "2.0",
    id: 7,
    method: "tools/call",
    params: {
      name: "get_response_history",
      arguments: {
        request: "Get demo user",
        limit: 3
      }
    }
  }
];

for (const message of messages) {
  server.stdin.write(`${JSON.stringify(message)}\n`);
}
server.stdin.end();

const timeout = setTimeout(() => {
  server.kill("SIGTERM");
  fail("MCP smoke timed out.");
}, 15_000);

server.on("exit", (code) => {
  clearTimeout(timeout);

  if (code !== 0) {
    fail(`MCP server exited with ${code}.\n${stderr}`);
  }

  try {
    verify(stdout);
    console.log("MCP server check passed.");
  } catch (error) {
    fail(error instanceof Error ? error.message : String(error));
  }
});

function verify(output) {
  const rows = output
    .trim()
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line));

  if (rows.length !== 7) {
    throw new Error(`Expected 7 MCP responses, got ${rows.length}.\n${output}`);
  }

  const byId = Object.fromEntries(rows.map((row) => [row.id, row]));
  if (byId[1].result.serverInfo.name !== "api-man") {
    throw new Error("initialize response is missing api-man server info.");
  }

  if (!byId[2].result.tools.some((tool) => tool.name === "run_request_case")) {
    throw new Error("tools/list did not expose run_request_case.");
  }

  const userMatch = byId[3].result.structuredContent.matches.find((match) => match.requestName === "Get demo user");
  if (!userMatch) {
    throw new Error("search_requests did not find Get demo user.");
  }
  if (userMatch.collectionPath !== "Demo API / User" || userMatch.folderPath !== "User") {
    throw new Error(`search_requests returned the wrong path: ${userMatch.collectionPath}`);
  }

  const detail = byId[4].result.structuredContent;
  assertNoLegacyKeys(detail, "get_request_detail");
  if (detail.requestName !== "Get demo user") {
    throw new Error("get_request_detail returned the wrong request.");
  }
  if ("name" in detail || detail.cases.some((requestCase) => "name" in requestCase)) {
    throw new Error("get_request_detail should use requestName/caseName instead of ambiguous name fields.");
  }
  if (detail.collectionPath !== "Demo API / User" || detail.cases[0].variables.userId !== "1") {
    throw new Error("get_request_detail did not expose the expected path and case variables.");
  }
  if (detail.cases[0].caseName !== "Leanne Graham") {
    throw new Error("get_request_detail did not expose caseName.");
  }

  const listCases = byId[5].result.structuredContent;
  assertNoLegacyKeys(listCases, "list_cases");
  if (listCases.request.requestName !== "Get demo user" || listCases.cases[0].caseName !== "Leanne Graham") {
    throw new Error("list_cases should include requestName and caseName.");
  }

  const run = byId[6].result.structuredContent;
  assertNoLegacyKeys(run, "run_request_case");
  if (run.status !== "executed") {
    throw new Error("run_request_case did not execute the safe demo request.");
  }
  if (run.request.collectionPath !== "Demo API / User" || run.case.variables.userId !== "1") {
    throw new Error("run_request_case did not expose the expected path and case variables.");
  }
  if (run.request.requestName !== "Get demo user" || run.case.caseName !== "Leanne Graham") {
    throw new Error("run_request_case should expose requestName and caseName.");
  }

  if (!run.historyId) {
    throw new Error("run_request_case did not record history.");
  }

  const history = byId[7].result.structuredContent.history;
  if (history.length < 1) {
    throw new Error("get_response_history did not return the recorded run.");
  }
  if (!history[0].request || history[0].request.headers.accept !== "application/json") {
    throw new Error("get_response_history should expose the redacted request snapshot.");
  }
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

function fail(message) {
  try {
    server.kill("SIGTERM");
  } catch {}
  console.error(message);
  process.exit(1);
}
