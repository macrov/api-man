#!/usr/bin/env node

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "apiman-cli-contracts."));
const databasePath = path.join(tempDir, "apiman.sqlite");
const cliPath = path.join(rootDir, "cli/bin/api-man.js");

const env = {
  ...process.env,
  API_MAN_STRICT_STORAGE: "1",
  API_MAN_DB_PATH: databasePath
};

try {
  const list = runJSON(["list", "--json"]);
  assertNoLegacyKeys(list, "list");
  expect(Array.isArray(list.requests), "list should return a requests array.");
  expect(list.requests.length === 5, `list should expose 5 seeded requests, got ${list.requests.length}.`);

  for (const request of list.requests) {
    assertNoLegacyKeys(request, "list.request");
    expect(!Object.prototype.hasOwnProperty.call(request, "name"), "list requests should use requestName, not name.");
    expect(typeof request.collectionPath === "string" && request.collectionPath.length > 0, "list requests should include collectionPath.");
    expect(typeof request.requestName === "string" && request.requestName.length > 0, "list requests should include requestName.");
    expect(typeof request.method === "string" && request.method.length > 0, "list requests should include method.");
    expect(Array.isArray(request.cases), "list requests should include cases.");

    for (const requestCase of request.cases) {
      assertNoLegacyKeys(requestCase, "list.case");
      expect(!Object.prototype.hasOwnProperty.call(requestCase, "name"), "list cases should use caseName, not name.");
      expect(typeof requestCase.caseName === "string" && requestCase.caseName.length > 0, "list cases should include caseName.");
      expect(typeof requestCase.description === "string", "list cases should include description.");
      expect(requestCase.variables && typeof requestCase.variables === "object", "list cases should include variables.");
    }
  }

  const search = runJSON(["search", "bearer token", "--json"]);
  assertNoLegacyKeys(search, "search");
  expect(search.matches.some((item) => item.requestName === "Echo bearer auth"), "search should find Echo bearer auth by AI notes/case text.");
  for (const match of search.matches) {
    assertNoLegacyKeys(match, "search.match");
    expect(!Object.prototype.hasOwnProperty.call(match, "name"), "search matches should use requestName, not name.");
    expect(Array.isArray(match.matchedFields), "search matches should explain matched fields.");
    expect(match.matchedFields.every((field) => !field.includes(".name")), "matched fields should use requestName/caseName language.");
  }

  const inspect = runJSON(["inspect", "Echo JSON body", "--json"]);
  assertNoLegacyKeys(inspect, "inspect");
  expect(inspect.requestName === "Echo JSON body", "inspect should expose requestName.");
  expect(!Object.prototype.hasOwnProperty.call(inspect, "name"), "inspect should use requestName, not name.");
  expect(inspect.collectionPath === "HTTP Echo / Echo", `inspect should return collectionPath, got ${inspect.collectionPath}.`);
  expect(inspect.body.mode === "json", "inspect should expose request body mode.");
  expect(inspect.cases.length === 2, "inspect should expose both Echo JSON cases.");
  expect(inspect.cases.every((requestCase) => requestCase.isLocked === true), "seeded cases should remain locked.");
  expect(inspect.cases.every((requestCase) => requestCase.caseName), "inspect cases should expose caseName.");

  const run = runJSON(["run", "Echo bearer auth", "--case", "Demo token", "--env", "demo", "--json"]);
  assertNoLegacyKeys(run, "run");
  assertNoLegacyKeys(run.request, "run.request");
  assertNoLegacyKeys(run.case, "run.case");
  expect(run.status === "executed", `run should execute successfully, got ${run.status}.`);
  expect(run.request.requestName === "Echo bearer auth", "run should expose requestName.");
  expect(run.case.caseName === "Demo token", "run should expose caseName.");
  expect(run.request.headers.Authorization === "[REDACTED]", "run should redact Authorization.");
  expect(run.response.bodyPreview.includes('"authenticated": true'), "run should preserve useful response body preview.");

  const importPreview = runJSON([
    "import-curl",
    "curl 'https://api.example.test/users/42?include=posts'",
    "--dry-run",
    "--json"
  ]);
  expect(importPreview.status === "parsed", "import dry-run should not write.");
  expect(importPreview.draft.urlTemplate === "https://api.example.test/users/:userId?include=:include", "import dry-run should expose URL template.");
  expect(importPreview.draft.initialCase.variables.userId === "42", "import dry-run should expose path variables.");
  expect(importPreview.draft.initialCase.variables.include === "posts", "import dry-run should expose query variables.");
  expect(importPreview.duplicate.found === false, "first import preview should not mark duplicate.");

  const firstImport = runJSON([
    "import-curl",
    "curl 'https://api.example.test/accounts/1001?status=active'",
    "--name",
    "Imported account",
    "--json"
  ]);
  const secondImport = runJSON([
    "import-curl",
    "curl 'https://api.example.test/accounts/1002?status=paused'",
    "--json"
  ]);
  expect(secondImport.status === "case-created", "duplicate import should add a case by default.");
  expect(secondImport.requestId === firstImport.requestId, "duplicate import should reuse the existing request.");
  expect(secondImport.duplicate.action === "add-case", "duplicate import output should describe add-case action.");

  const skippedImport = runJSON([
    "import-curl",
    "curl 'https://api.example.test/accounts/1003?status=closed'",
    "--duplicate",
    "skip",
    "--json"
  ]);
  expect(skippedImport.status === "skipped", "duplicate skip should not create a request or case.");

  const storage = runJSON(["storage", "--json"]);
  expect(storage.schemaVersion === 1, `storage should expose schema version 1, got ${storage.schemaVersion}.`);
  expect(storage.currentSchemaVersion === 1, `storage should expose current schema version 1, got ${storage.currentSchemaVersion}.`);
  expect(storage.compatible === true, "storage should mark schema 1 compatible.");

  const updateSchema = spawnSync("sqlite3", [
    databasePath,
    "UPDATE app_settings SET value = '999' WHERE key = 'schema_version';"
  ], {
    encoding: "utf8",
    maxBuffer: 1024 * 1024
  });
  if (updateSchema.status !== 0) {
    throw new Error(updateSchema.stderr || "Could not set future schema version.");
  }

  const futureSchemaRun = spawnSync(process.execPath, [cliPath, "list", "--json"], {
    cwd: rootDir,
    env,
    encoding: "utf8",
    maxBuffer: 10 * 1024 * 1024
  });
  expect(futureSchemaRun.status !== 0, "Older CLI should reject future APIMan schema versions.");
  expect(
    /schema 999/.test(futureSchemaRun.stderr) || /schema 999/.test(futureSchemaRun.stdout),
    `Future schema error should name the schema version, got stdout=${futureSchemaRun.stdout} stderr=${futureSchemaRun.stderr}`
  );

  console.log("CLI contract checks passed.");
} finally {
  fs.rmSync(tempDir, { recursive: true, force: true });
}

function runJSON(args) {
  return JSON.parse(runText(args));
}

function runText(args) {
  const result = spawnSync(process.execPath, [cliPath, ...args], {
    cwd: rootDir,
    env,
    encoding: "utf8",
    maxBuffer: 10 * 1024 * 1024
  });

  if (result.status !== 0) {
    throw new Error(result.stderr || result.stdout || `Command failed: api-man ${args.join(" ")}`);
  }

  return result.stdout.trim();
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

function expect(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}
