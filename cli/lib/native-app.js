import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { CURRENT_SCHEMA_VERSION } from "./workspace-store.js";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const bundleIdentifier = "dev.apiman.ApiMan";
const appName = "ApiMan.app";

export function nativeAppStatus() {
  const appPath = findNativeApp();
  const manifest = readInstallManifest();

  return {
    platform: process.platform,
    supported: process.platform === "darwin",
    installed: Boolean(appPath),
    appPath,
    installDir: defaultInstallDir(),
    packageVersion: readPackageVersion(),
    nativeAppVersion: appPath ? readAppBundleVersion(appPath) : null,
    bundledAppAvailable: fs.existsSync(path.join(packageRoot(), "dist/ApiMan.app.zip")),
    currentSchemaVersion: CURRENT_SCHEMA_VERSION,
    manifest
  };
}

export function findNativeApp() {
  const candidates = [
    envAppPath(),
    installedAppPath(),
    path.join(packageRoot(), "macos/ApiMan/.build/ApiMan.app")
  ].filter(Boolean);

  return candidates.find((candidate) => appExists(candidate)) ?? null;
}

export function installNativeApp({ force = false, quiet = false } = {}) {
  if (process.platform !== "darwin") {
    throw new Error("APIMan native app installation is only supported on macOS.");
  }

  const existing = installedAppPath();
  if (!force && appExists(existing)) {
    if (!quiet) {
      console.log(`APIMan native app already installed at ${existing}`);
    }
    return existing;
  }

  const prepared = prepareNativeAppSource({ quiet });

  const installDir = defaultInstallDir();
  const targetPath = path.join(installDir, appName);
  fs.mkdirSync(installDir, { recursive: true });
  fs.rmSync(targetPath, { recursive: true, force: true });
  fs.cpSync(prepared.appPath, targetPath, { recursive: true });
  prepared.cleanup?.();
  writeInstallManifest(targetPath, prepared.source);

  if (!quiet) {
    console.log(`Installed APIMan native app at ${targetPath}`);
  }

  return targetPath;
}

export function uninstallNativeApp({ quiet = false } = {}) {
  if (process.platform !== "darwin") {
    throw new Error("APIMan native app uninstall is only supported on macOS.");
  }

  const targetPath = installedAppPath();
  const filePath = manifestPath();
  const removedApp = appExists(targetPath);
  const removedManifest = fs.existsSync(filePath);

  if (removedApp) {
    stopNativeAppAt(targetPath);
    fs.rmSync(targetPath, { recursive: true, force: true });
  }
  if (removedManifest) {
    fs.rmSync(filePath, { force: true });
  }

  if (!quiet) {
    if (removedApp || removedManifest) {
      console.log(`Uninstalled APIMan native app from ${targetPath}`);
    } else {
      console.log(`APIMan native app was not installed at ${targetPath}`);
    }
  }

  return {
    appPath: targetPath,
    removedApp,
    manifestPath: filePath,
    removedManifest
  };
}

export function openNativeApp({ installIfMissing = true } = {}) {
  if (process.platform !== "darwin") {
    throw new Error("APIMan native app can only be launched on macOS.");
  }

  let appPath = findNativeApp();
  if (!appPath && installIfMissing) {
    appPath = installNativeApp({ force: false, quiet: false });
  }

  if (!appPath) {
    throw new Error("APIMan native app is not installed. Run `api-man update` to install it.");
  }

  const opened = spawnSync("open", ["-n", appPath], { encoding: "utf8" });
  if (opened.error) {
    throw opened.error;
  }
  if (opened.status !== 0) {
    throw new Error(opened.stderr || `Could not open ${appPath}.`);
  }

  spawnSync("osascript", [
    "-e",
    `tell application id "${bundleIdentifier}" to activate`
  ], { encoding: "utf8" });

  return appPath;
}

export function packageRoot() {
  return path.resolve(__dirname, "../..");
}

function envAppPath() {
  return process.env.API_MAN_APP_PATH ? path.resolve(process.env.API_MAN_APP_PATH) : null;
}

function installedAppPath() {
  return path.join(defaultInstallDir(), appName);
}

function defaultInstallDir() {
  if (process.env.API_MAN_APP_INSTALL_DIR) {
    return path.resolve(process.env.API_MAN_APP_INSTALL_DIR);
  }
  return path.join(os.homedir(), "Applications");
}

function appExists(appPath) {
  if (!appPath) {
    return false;
  }

  return fs.existsSync(path.join(appPath, "Contents/MacOS/ApiMan"));
}

function stopNativeAppAt(appPath) {
  const executablePath = path.join(appPath, "Contents/MacOS/ApiMan");
  spawnSync("pkill", ["-f", executablePath], { encoding: "utf8" });
}

function prepareNativeAppSource({ quiet }) {
  const artifact = path.join(packageRoot(), "dist/ApiMan.app.zip");
  if (process.env.API_MAN_FORCE_SOURCE_BUILD !== "1" && fs.existsSync(artifact)) {
    return extractPackagedApp(artifact);
  }

  return buildNativeApp({ quiet });
}

function extractPackagedApp(artifactPath) {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "apiman-native-app."));
  const extracted = spawnSync("ditto", ["-x", "-k", artifactPath, tempDir], {
    encoding: "utf8"
  });

  if (extracted.error) {
    fs.rmSync(tempDir, { recursive: true, force: true });
    throw extracted.error;
  }
  if (extracted.status !== 0) {
    fs.rmSync(tempDir, { recursive: true, force: true });
    throw new Error(extracted.stderr || "Could not extract packaged ApiMan.app.");
  }

  const appPath = path.join(tempDir, appName);
  if (!appExists(appPath)) {
    fs.rmSync(tempDir, { recursive: true, force: true });
    throw new Error("Packaged native app archive did not contain ApiMan.app.");
  }

  return {
    appPath,
    source: "bundled-artifact",
    cleanup: () => fs.rmSync(tempDir, { recursive: true, force: true })
  };
}

function buildNativeApp({ quiet }) {
  const buildScript = path.join(packageRoot(), "scripts/build-macos-app.sh");
  if (!fs.existsSync(buildScript)) {
    throw new Error("Packaged native app build script is missing.");
  }

  const build = spawnSync(buildScript, {
    cwd: packageRoot(),
    encoding: "utf8",
    stdio: quiet ? ["ignore", "pipe", "pipe"] : "inherit"
  });

  if (build.error) {
    throw build.error;
  }
  if (build.status !== 0) {
    const detail = [build.stderr, build.stdout].filter(Boolean).join("\n").trim();
    throw new Error(detail || "Native app build failed.");
  }

  const appPath = quiet
    ? build.stdout.trim().split(/\r?\n/).filter(Boolean).pop()
    : path.join(packageRoot(), "macos/ApiMan/.build/ApiMan.app");

  if (!appPath || !appExists(appPath)) {
    throw new Error("Native app build did not produce ApiMan.app.");
  }

  return {
    appPath,
    source: "source-build"
  };
}

function manifestPath() {
  return path.join(defaultSupportDir(), "npm-native-app.json");
}

function readInstallManifest() {
  try {
    return JSON.parse(fs.readFileSync(manifestPath(), "utf8"));
  } catch {
    return null;
  }
}

function writeInstallManifest(appPath, nativeAppSource) {
  const manifest = {
    manifestVersion: 1,
    packageName: "api-man",
    packageVersion: readPackageVersion(),
    nativeAppVersion: readAppBundleVersion(appPath),
    nativeAppSource,
    schemaVersion: CURRENT_SCHEMA_VERSION,
    installedBy: "npm",
    appPath,
    packageRoot: packageRoot(),
    installedAt: new Date().toISOString()
  };
  const filePath = manifestPath();
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, `${JSON.stringify(manifest, null, 2)}\n`);
}

function readPackageVersion() {
  const pkgPath = path.join(packageRoot(), "package.json");
  try {
    return JSON.parse(fs.readFileSync(pkgPath, "utf8")).version ?? "0.0.0";
  } catch {
    return "0.0.0";
  }
}

function readAppBundleVersion(appPath) {
  const infoPlistPath = path.join(appPath, "Contents/Info.plist");
  try {
    const source = fs.readFileSync(infoPlistPath, "utf8");
    return plistStringValue(source, "CFBundleShortVersionString") ?? "0.0.0";
  } catch {
    return null;
  }
}

function plistStringValue(source, key) {
  const escapedKey = key.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = source.match(new RegExp(`<key>\\s*${escapedKey}\\s*</key>\\s*<string>([^<]*)</string>`));
  return match?.[1] ?? null;
}

function defaultSupportDir() {
  if (process.env.API_MAN_SUPPORT_DIR) {
    return path.resolve(process.env.API_MAN_SUPPORT_DIR);
  }

  return path.join(os.homedir(), "Library/Application Support/ApiMan");
}
