#!/usr/bin/env node

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "apiman-curl."));
const databasePath = path.join(tempDir, "apiman.sqlite");
const cliPath = path.join(rootDir, "cli/bin/api-man.js");

const env = {
  ...process.env,
  API_MAN_STRICT_STORAGE: "1",
  API_MAN_DB_PATH: databasePath
};

const command = "curl -X POST https://api.example.test/users "
  + "-H 'Content-Type: application/json' "
  + "-H 'Authorization: Bearer secret-token' "
  + "--data-raw '{\"name\":\"Ada\",\"token\":\"secret-token\"}'";

const imported = runJSON([
  cliPath,
  "import-curl",
  command,
  "--name",
  "Create user",
  "--json"
]);

if (imported.status !== "created") {
  fail("import-curl did not create a request.");
}
if (imported.request.name !== "Create user") {
  fail("import-curl returned the wrong request name.");
}
if (imported.request.authType !== "bearer") {
  fail("import-curl did not extract bearer auth.");
}
if (imported.request.bodyMode !== "json") {
  fail("import-curl did not infer JSON body mode.");
}

const preview = runJSON([
  cliPath,
  "import-curl",
  "curl 'https://api.example.test/users/42?include=posts'",
  "--dry-run",
  "--json"
]);

if (preview.draft.urlTemplate !== "https://api.example.test/users/:userId?include=:include") {
  fail(`import-curl did not extract URL variables: ${preview.draft.urlTemplate}`);
}
if (preview.draft.initialCase.variables.userId !== "42" || preview.draft.initialCase.variables.include !== "posts") {
  fail("import-curl did not populate case variables from URL.");
}

const duplicateFirst = runJSON([
  cliPath,
  "import-curl",
  "curl 'https://api.example.test/accounts/1001?status=active'",
  "--name",
  "Imported account",
  "--json"
]);

const duplicateSecond = runJSON([
  cliPath,
  "import-curl",
  "curl 'https://api.example.test/accounts/1002?status=paused'",
  "--json"
]);

if (duplicateSecond.status !== "case-created") {
  fail(`duplicate import should create a case, got ${duplicateSecond.status}`);
}
if (duplicateSecond.requestId !== duplicateFirst.requestId) {
  fail("duplicate import did not attach the case to the existing request.");
}
if (duplicateSecond.case.variables.accountId !== "1002" || duplicateSecond.case.variables.status !== "paused") {
  fail("duplicate import did not preserve imported URL variables on the new case.");
}

const detail = runJSON([cliPath, "inspect", "Create user", "--json"]);
if (detail.auth.type !== "bearer") {
  fail("inspect did not expose bearer auth summary.");
}
if (detail.body.mode !== "json") {
  fail("inspect did not expose JSON body mode.");
}
if (!detail.body.templatePreview.includes("[REDACTED]")) {
  fail("inspect did not redact sensitive body values.");
}

const exported = runText([
  cliPath,
  "export-curl",
  "Create user",
  "--case",
  "Imported",
  "--env",
  "demo"
]);

if (!exported.includes("curl")) {
  fail("export-curl did not return a curl command.");
}
if (!exported.includes("--data-raw")) {
  fail("export-curl did not include the imported body.");
}
if (!exported.includes("Authorization: Bearer secret-token")) {
  fail("export-curl did not include resolved auth.");
}

console.log("cURL CLI check passed.");

function runJSON(args) {
  return JSON.parse(runText(args));
}

function runText(args) {
  const result = spawnSync(process.execPath, args, {
    cwd: rootDir,
    env,
    encoding: "utf8",
    maxBuffer: 10 * 1024 * 1024
  });

  if (result.status !== 0) {
    fail(result.stderr || result.stdout || `Command failed: ${args.join(" ")}`);
  }

  return result.stdout.trim();
}

function fail(message) {
  console.error(message);
  process.exit(1);
}
