#!/usr/bin/env node

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const args = new Set(process.argv.slice(2));

const rootPackagePath = path.join(rootDir, "package.json");
const cliPackagePath = path.join(rootDir, "cli/package.json");
const infoPlistPath = path.join(rootDir, "macos/ApiMan/Support/Info.plist");
const jsStorePath = path.join(rootDir, "cli/lib/workspace-store.js");
const swiftStorePath = path.join(rootDir, "macos/ApiMan/Sources/ApiManApp/Storage/SQLiteWorkspaceStore.swift");
const releaseDocPath = path.join(rootDir, "docs/release.md");
const roadmapPath = path.join(rootDir, "docs/roadmap.md");
const readmePath = path.join(rootDir, "README.md");

const rootPackage = readJSON(rootPackagePath);
const cliPackage = readJSON(cliPackagePath);
const infoPlist = fs.readFileSync(infoPlistPath, "utf8");
const readme = fs.readFileSync(readmePath, "utf8");
const releaseDoc = fs.readFileSync(releaseDocPath, "utf8");
const roadmap = fs.readFileSync(roadmapPath, "utf8");
const appVersion = plistStringValue(infoPlist, "CFBundleShortVersionString");
const nodeSchemaVersion = numericMatch(
  fs.readFileSync(jsStorePath, "utf8"),
  /export const CURRENT_SCHEMA_VERSION = (\d+);/,
  "Node CURRENT_SCHEMA_VERSION"
);
const swiftSchemaVersion = numericMatch(
  fs.readFileSync(swiftStorePath, "utf8"),
  /static let currentSchemaVersion = (\d+)/,
  "Swift currentSchemaVersion"
);

expect(rootPackage.name === "api-man", "Root package should publish as api-man for the first dogfood channel.");
expect(!rootPackage.private, "package.json must not set private=true before npm publish.");
expect(isSemver(rootPackage.version), `Invalid package version: ${rootPackage.version}`);
expect(cliPackage.version === rootPackage.version, "cli/package.json version must match the root package.");
expect(appVersion === rootPackage.version, "macOS app version must match the npm package version.");
expect(nodeSchemaVersion === swiftSchemaVersion, `Node schema ${nodeSchemaVersion} must match Swift schema ${swiftSchemaVersion}.`);
expect(rootPackage.scripts?.prepack === "./scripts/package-macos-app.sh", "prepack must build the native app artifact.");
expect(rootPackage.scripts?.postinstall === "node ./scripts/npm-postinstall.mjs", "postinstall must install the native app.");
expect(rootPackage.scripts?.["release:check"], "package.json must expose release:check.");
expect(rootPackage.scripts?.["release:ready"], "package.json must expose release:ready.");
expect(rootPackage.files?.includes("dist/ApiMan.app.zip"), "npm files must include the bundled native app artifact.");
expect(rootPackage.files?.includes("docs"), "npm files must include docs for dogfood users and AI tooling.");
expect(rootPackage.os?.includes("darwin"), "Dogfood package should stay macOS-only.");
expect(rootPackage.engines?.node === ">=18", "Node compatibility floor should remain explicit.");

for (const requiredReadmeText of [
  "npm install -g api-man",
  "api-man doctor",
  "api-man update",
  "api-man uninstall-app",
  "npm run release:ready"
]) {
  expect(readme.includes(requiredReadmeText), `README is missing release/install text: ${requiredReadmeText}`);
}

for (const requiredReleaseText of [
  "Dogfood Publish",
  "Version Compatibility",
  "Data Compatibility",
  "Rollback",
  "npm publish"
]) {
  expect(releaseDoc.includes(requiredReleaseText), `docs/release.md is missing section/text: ${requiredReleaseText}`);
}

expect(
  roadmap.includes("- [x] GitHub Release or private npm registry checklist."),
  "Roadmap should mark the dogfood publish checklist as complete."
);

if (args.has("--strict-git")) {
  assertCleanGit();
}

if (args.has("--registry-check")) {
  assertRegistryVersionAvailable(rootPackage.name, rootPackage.version);
}

console.log(`Release readiness checks passed for ${rootPackage.name}@${rootPackage.version} with schema ${nodeSchemaVersion}.`);

function readJSON(filePath) {
  return JSON.parse(fs.readFileSync(filePath, "utf8"));
}

function isSemver(value) {
  return /^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(value);
}

function numericMatch(source, pattern, label) {
  const match = source.match(pattern);
  if (!match) {
    throw new Error(`Could not find ${label}.`);
  }
  return Number(match[1]);
}

function plistStringValue(source, key) {
  const escapedKey = key.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = source.match(new RegExp(`<key>\\s*${escapedKey}\\s*</key>\\s*<string>([^<]*)</string>`));
  return match?.[1] ?? null;
}

function assertCleanGit() {
  const status = spawnSync("git", ["status", "--porcelain"], {
    cwd: rootDir,
    encoding: "utf8"
  });
  if (status.error) {
    throw status.error;
  }
  if (status.status !== 0) {
    throw new Error(status.stderr || "Could not inspect git status.");
  }
  if (status.stdout.trim()) {
    throw new Error(`Release requires a clean git tree:\n${status.stdout}`);
  }
}

function assertRegistryVersionAvailable(packageName, version) {
  const view = spawnSync("npm", ["view", packageName, "versions", "--json"], {
    cwd: rootDir,
    encoding: "utf8",
    maxBuffer: 1024 * 1024
  });

  if (view.status !== 0) {
    if (view.stderr.includes("E404") || view.stdout.includes("E404")) {
      return;
    }
    throw new Error(view.stderr || view.stdout || `Could not query npm registry for ${packageName}.`);
  }

  const parsed = JSON.parse(view.stdout);
  const versions = Array.isArray(parsed) ? parsed : [parsed].filter(Boolean);
  if (versions.includes(version)) {
    throw new Error(`${packageName}@${version} already exists in the configured npm registry.`);
  }
}

function expect(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}
