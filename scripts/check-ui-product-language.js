#!/usr/bin/env node

const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const viewsDir = path.join(rootDir, "macos/ApiMan/Sources/ApiManApp/Views");
const files = fs.readdirSync(viewsDir)
  .filter((file) => file.endsWith(".swift"))
  .map((file) => path.join(viewsDir, file));

const visibleStrings = [];
for (const file of files) {
  const source = fs.readFileSync(file, "utf8");
  for (const match of source.matchAll(/"([^"\\]*(?:\\.[^"\\]*)*)"/g)) {
    visibleStrings.push({
      file,
      text: match[1],
      index: match.index
    });
  }
}

const bannedVisibleText = [
  /\bAlias\b/,
  /\bSafety\b/,
  /\bSafe read\b/,
  /\bExpected\b/,
  /\bFavorite\b/
];

for (const entry of visibleStrings) {
  if (entry.text.startsWith("system") || entry.text.startsWith("AX")) {
    continue;
  }
  if (bannedVisibleText.some((pattern) => pattern.test(entry.text))) {
    throw new Error(`Legacy visible UI text "${entry.text}" found in ${path.relative(rootDir, entry.file)}.`);
  }
}

const shellPath = path.join(viewsDir, "ShellView.swift");
const shell = fs.readFileSync(shellPath, "utf8");
const editorSheetsPath = path.join(viewsDir, "EditorSheets.swift");
const editorSheets = fs.readFileSync(editorSheetsPath, "utf8");

expect(
  countOccurrences(shell, "Toggle history sidebar") === 1,
  "History sidebar should have exactly one visible toggle in the header."
);

expect(
  !shell.includes("Image(systemName: \"sidebar"),
  "The header should not reintroduce a generic sidebar toggle button."
);

const caseDetail = sectionBetween(shell, "private struct CaseDetailView: View", "private struct ResponsePaneView: View");
expect(
  !caseDetail.includes("LockBadge()"),
  "Case header should not duplicate lock state with a separate Locked badge."
);
expect(
  caseDetail.includes("Label(draft.isLocked ? \"Unlock\" : \"Lock\""),
  "Case lock control should show the action label."
);
expect(
  !caseDetail.includes("expectedNotes") && !caseDetail.includes("isFavorite") && !caseDetail.includes("safetyOverride"),
  "Case editor UI should not surface legacy expected/favorite/safety concepts."
);

const paramsTab = sectionBetween(shell, "private struct CaseParamsTabView: View", "private struct HeadersTabView: View");
expect(
  !paramsTab.includes("draft.name"),
  "Params tab header should not repeat the case name."
);

const requestDetail = sectionBetween(shell, "private struct RequestDetailView: View", "private struct RequestEditorTabs: View");
expect(
  !requestDetail.includes("ForEach(request.tags") && !requestDetail.includes("request.tags.map"),
  "Request detail should not reintroduce tag chips beside the URL/send area."
);

const responsePane = sectionBetween(shell, "private struct ResponsePaneView: View", "private enum ResponseDetailTab");
expect(
  responsePane.includes("requestSnapshotView")
    && responsePane.includes("Request Headers")
    && responsePane.includes("No request headers.")
    && responsePane.includes("Request Body"),
  "History detail should expose the redacted request snapshot alongside response data."
);

const environmentListRow = sectionBetween(editorSheets, "private struct EnvironmentListRow: View", "private struct EnvironmentVariableRowView: View");
expect(
  environmentListRow.includes(".frame(width: 4)") && environmentListRow.includes(".fill(isSelected ? APMDesign.accent : Color.clear)"),
  "Environment selection should keep a strong left accent indicator."
);
expect(
  environmentListRow.includes("checkmark.circle.fill"),
  "Environment selection should keep a visible checkmark indicator."
);
expect(
  environmentListRow.includes(".stroke(isSelected ? APMDesign.accent : Color.clear"),
  "Environment selection should keep an accent border."
);

const environmentSheet = sectionBetween(editorSheets, "struct EnvironmentVariablesSheet: View", "struct NameEditSheet: View");
expect(
  environmentSheet.includes("Unsaved Environment Changes") && environmentSheet.includes("Unsaved environment changes"),
  "Environment editor should warn about unsaved changes before switching, creating, or closing."
);
expect(
  environmentSheet.includes("pendingEnvironmentAction") && environmentSheet.includes("EnvironmentEditorSnapshot"),
  "Environment editor should compare a saved snapshot before destructive navigation."
);

const environmentVariableRow = sectionBetween(editorSheets, "private struct EnvironmentVariableRowView: View", "private enum EnvironmentVariableError");
expect(
  environmentVariableRow.includes("Secret unchanged") && environmentVariableRow.includes("Replace"),
  "Existing secret values should render as unchanged until the user explicitly replaces them."
);
expect(
  environmentVariableRow.includes("EnvironmentSecretStore.placeholder") && environmentVariableRow.includes("secretBinding"),
  "Secret toggling should avoid saving the Keychain placeholder as plaintext."
);

console.log("UI product language checks passed.");

function sectionBetween(source, start, end) {
  const startIndex = source.indexOf(start);
  if (startIndex === -1) {
    throw new Error(`Missing section start: ${start}`);
  }
  const endIndex = source.indexOf(end, startIndex + start.length);
  if (endIndex === -1) {
    throw new Error(`Missing section end: ${end}`);
  }
  return source.slice(startIndex, endIndex);
}

function countOccurrences(source, needle) {
  let count = 0;
  let index = 0;
  while ((index = source.indexOf(needle, index)) !== -1) {
    count += 1;
    index += needle.length;
  }
  return count;
}

function expect(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}
