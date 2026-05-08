#!/usr/bin/env node

const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const shellViewPath = path.join(rootDir, "macos/ApiMan/Sources/ApiManApp/Views/ShellView.swift");
const source = fs.readFileSync(shellViewPath, "utf8");

function fail(message) {
  console.error(message);
  process.exit(1);
}

function expectIncludes(section, needle, message) {
  if (!section.includes(needle)) {
    fail(message);
  }
}

function sectionBetween(start, end) {
  const startIndex = source.indexOf(start);
  if (startIndex === -1) {
    fail(`Missing section start: ${start}`);
  }
  const endIndex = source.indexOf(end, startIndex + start.length);
  if (endIndex === -1) {
    fail(`Missing section end: ${end}`);
  }
  return source.slice(startIndex, endIndex);
}

const requestDetail = sectionBetween(
  "private struct RequestDetailView: View",
  "private struct RequestEditorTabs: View"
);
const shellView = sectionBetween(
  "struct ShellView: View",
  "private struct VerticalResizeHandle: View"
);

expectIncludes(
  shellView,
  "if isCaseDirty",
  "Selection changes should continue to check dirty cases before leaving."
);
expectIncludes(
  shellView,
  "isShowingUnsavedCaseAlert = true",
  "Dirty case selection changes should continue to show the save/discard/save-as-new alert."
);
expectIncludes(
  shellView,
  "Button(\"Save as New\")",
  "Dirty case switch alert should keep the Save as New option."
);

expectIncludes(
  requestDetail,
  "saveRequestEdits: (HTTPMethod, String, [String: String], RequestBodyMode, String, RequestAuth) -> String?",
  "Request editor should save URL/method, headers, body, and auth through one atomic save contract."
);
expectIncludes(
  requestDetail,
  ".disabled(!canSend || isSending || hasUnsavedRequestChanges)",
  "Send must be disabled while request edits are dirty so it cannot run stale saved values."
);
expectIncludes(
  requestDetail,
  "saveAllRequestEditsFromEditor()",
  "Request editor should centralize save handling for all request edit panels."
);
expectIncludes(
  requestDetail,
  "parsedHeaders = try KeyValueParser.parse(requestHeadersDraft)",
  "Atomic request save should validate header edits before persisting."
);
expectIncludes(
  requestDetail,
  "Button(\"Save Request\", action: saveAllRequestEditsFromEditor)",
  "Request dirty bar should expose a single Save Request action."
);

const caseDetail = sectionBetween(
  "private struct CaseDetailView: View",
  "private struct ResponsePaneView: View"
);

if (caseDetail.includes(".opacity(editorOpacity)") || caseDetail.includes("private var editorOpacity")) {
  fail("Locked case controls should not rely on whole-control opacity because it hurts contrast.");
}
expectIncludes(
  caseDetail,
  "if lockedForEditing",
  "Case detail should render locked fields in a read-only branch."
);
expectIncludes(
  caseDetail,
  "Label(draft.isLocked ? \"Unlock\" : \"Lock\"",
  "Case lock button should describe the action, not duplicate the state badge."
);
expectIncludes(
  caseDetail,
  "disabled(!canSubmit)",
  "Dirty case save actions should stay guarded by case validation."
);

console.log("Editor experience rules passed.");
