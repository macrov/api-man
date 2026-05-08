#!/usr/bin/env node

const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const rootPackagePath = path.join(rootDir, "package.json");
const cliPackagePath = path.join(rootDir, "cli/package.json");
const infoPlistPath = path.join(rootDir, "macos/ApiMan/Support/Info.plist");

const rootPackage = readJSON(rootPackagePath);
const cliPackage = readJSON(cliPackagePath);
const appVersion = plistStringValue(fs.readFileSync(infoPlistPath, "utf8"), "CFBundleShortVersionString");

expect(rootPackage.name === "api-man", "Root package must publish as api-man.");
expect(rootPackage.version !== "0.0.0", "Root package version must be a real semver before publishing.");
expect(/^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(rootPackage.version), `Invalid package version: ${rootPackage.version}`);
expect(cliPackage.version === rootPackage.version, "cli/package.json version must match the root package.");
expect(appVersion === rootPackage.version, "macOS Info.plist CFBundleShortVersionString must match the npm package version.");
expect(rootPackage.bin?.["api-man"] === "cli/bin/api-man.js", "Package must expose the api-man binary.");
expect(rootPackage.scripts?.postinstall === "node ./scripts/npm-postinstall.mjs", "Package must keep the native app postinstall hook.");
expect(rootPackage.scripts?.prepack === "./scripts/package-macos-app.sh", "Package must build the native artifact before pack/publish.");
expect(rootPackage.os?.includes("darwin"), "Package should stay macOS-only until another native app exists.");
expect(rootPackage.engines?.node === ">=18", "Package should declare the Node.js compatibility floor.");

const packageApp = spawnSync(path.join(rootDir, "scripts/package-macos-app.sh"), {
  cwd: rootDir,
  encoding: "utf8",
  maxBuffer: 10 * 1024 * 1024
});
if (packageApp.error) {
  throw packageApp.error;
}
if (packageApp.status !== 0) {
  throw new Error(packageApp.stderr || packageApp.stdout || "Could not prepare bundled ApiMan.app artifact.");
}
expect(fs.existsSync(path.join(rootDir, "dist/ApiMan.app.zip")), "Native app artifact should exist before packing.");

const dryRun = spawnSync("npm", ["pack", "--dry-run", "--json", "--ignore-scripts"], {
  cwd: rootDir,
  encoding: "utf8",
  maxBuffer: 10 * 1024 * 1024
});

if (dryRun.error) {
  throw dryRun.error;
}
if (dryRun.status !== 0) {
  throw new Error(dryRun.stderr || dryRun.stdout || "npm pack --dry-run failed.");
}

const [pack] = JSON.parse(dryRun.stdout);
expect(pack.name === rootPackage.name, "Packed package name should match package.json.");
expect(pack.version === rootPackage.version, "Packed package version should match package.json.");

const packedFiles = new Set(pack.files.map((file) => file.path));
for (const requiredFile of [
  "package.json",
  "README.md",
  "dist/ApiMan.app.zip",
  "cli/bin/api-man.js",
  "cli/lib/native-app.js",
  "cli/lib/workspace-store.js",
  "scripts/npm-postinstall.mjs",
  "scripts/build-macos-app.sh",
  "scripts/package-macos-app.sh",
  "macos/ApiMan/Package.swift",
  "macos/ApiMan/Package.resolved",
  "macos/ApiMan/Support/Info.plist",
  "macos/ApiMan/Support/AppIcon.icns",
  "macos/ApiMan/Sources/ApiManApp/ApiManApp.swift"
]) {
  expect(packedFiles.has(requiredFile), `Packed npm tarball is missing ${requiredFile}.`);
}

expect(!packedFiles.has("scripts/check-release-package.js"), "Release check script should not be part of the runtime tarball.");
expect(pack.unpackedSize < 80 * 1024 * 1024, `Packed source install is unexpectedly large: ${pack.unpackedSize} bytes.`);

console.log(`Release package checks passed for ${rootPackage.name}@${rootPackage.version}.`);

function readJSON(filePath) {
  return JSON.parse(fs.readFileSync(filePath, "utf8"));
}

function plistStringValue(source, key) {
  const escapedKey = key.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = source.match(new RegExp(`<key>\\s*${escapedKey}\\s*</key>\\s*<string>([^<]*)</string>`));
  return match?.[1] ?? null;
}

function expect(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}
