#!/usr/bin/env node
const fs = require("node:fs");
const path = require("node:path");

const rootDir = path.resolve(__dirname, "..");
const shellViewPath = path.join(rootDir, "macos/ApiMan/Sources/ApiManApp/Views/ShellView.swift");
const source = fs.readFileSync(shellViewPath, "utf8");

const colors = {};
for (const match of source.matchAll(/static let (\w+) = Color\(red: ([0-9]+) \/ 255, green: ([0-9]+) \/ 255, blue: ([0-9]+) \/ 255\)/g)) {
  colors[match[1]] = [Number(match[2]), Number(match[3]), Number(match[4])];
}
if (/static let card = Color\.white/.test(source)) {
  colors.card = [255, 255, 255];
}

function channel(value) {
  const normalized = value / 255;
  return normalized <= 0.03928
    ? normalized / 12.92
    : Math.pow((normalized + 0.055) / 1.055, 2.4);
}

function luminance(rgb) {
  return 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2]);
}

function contrast(foreground, background) {
  const a = luminance(foreground);
  const b = luminance(background);
  const light = Math.max(a, b);
  const dark = Math.min(a, b);
  return (light + 0.05) / (dark + 0.05);
}

function check(name, foregroundName, backgroundName, minimum) {
  const foreground = colors[foregroundName];
  const background = colors[backgroundName];
  if (!foreground || !background) {
    throw new Error(`Missing color token for ${name}: ${foregroundName}/${backgroundName}`);
  }

  const ratio = contrast(foreground, background);
  if (ratio < minimum) {
    throw new Error(`${name} contrast is ${ratio.toFixed(2)}; expected >= ${minimum}.`);
  }
}

check("Editable field text on card", "ink", "card", 7);
check("Read-only field text", "ink2", "readOnlyField", 7);
check("Read-only field labels/placeholders", "ink3", "readOnlyField", 4.5);
check("Table labels on panel", "ink3", "panel", 4.5);
check("Subtle labels on card", "ink4", "card", 3);
check("Accent actions on accent background", "accent", "accentBg", 3);

const keyValueTableSection = source.slice(
  source.indexOf("private struct EditableKeyValueTable"),
  source.indexOf("private struct CaseDetailView")
);
if (keyValueTableSection.includes(".opacity(isDisabled")) {
  throw new Error("EditableKeyValueTable must not lower contrast with whole-view disabled opacity.");
}
if (!keyValueTableSection.includes("readOnlyField")) {
  throw new Error("EditableKeyValueTable should use the readOnlyField token for locked state.");
}
if (!keyValueTableSection.includes(".foregroundStyle(APMDesign.ink)")) {
  throw new Error("EditableKeyValueRowView should set editable TextField foreground explicitly.");
}

console.log("UI contrast checks passed.");
