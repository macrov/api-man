#!/usr/bin/env node

import { installNativeApp } from "../cli/lib/native-app.js";

if (process.env.API_MAN_SKIP_NATIVE_INSTALL === "1") {
  console.log("APIMan native app install skipped because API_MAN_SKIP_NATIVE_INSTALL=1.");
  process.exit(0);
}

try {
  if (process.platform !== "darwin") {
    console.log("APIMan native app install skipped: macOS is required.");
    process.exit(0);
  }

  const appPath = installNativeApp({ force: true, quiet: true });
  console.log(`APIMan native app installed: ${appPath}`);
} catch (error) {
  const message = error instanceof Error ? error.message : String(error);
  console.warn(`APIMan native app install warning: ${message}`);
  console.warn("The CLI is installed. Run `api-man update` after installing Xcode Command Line Tools to retry.");

  if (process.env.API_MAN_REQUIRE_NATIVE_INSTALL === "1") {
    process.exit(1);
  }
}
