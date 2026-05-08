import { spawnSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export const CURRENT_SCHEMA_VERSION = 1;

export function loadWorkspace() {
  if (process.env.API_MAN_USE_FIXTURE === "1") {
    return loadFixtureWorkspace();
  }

  try {
    const sqlite = new SQLiteWorkspaceStore(defaultDatabasePath());
    sqlite.ensureReady();
    return sqlite.loadWorkspace();
  } catch (error) {
    if (error?.code === "APIMAN_SCHEMA_UNSUPPORTED") {
      throw error;
    }

    if (process.env.API_MAN_STRICT_STORAGE === "1") {
      throw error;
    }

    return loadFixtureWorkspace();
  }
}

export function storageStatus({ initialize = false } = {}) {
  const databasePath = defaultDatabasePath();
  const fixtureMode = process.env.API_MAN_USE_FIXTURE === "1";
  const base = {
    databasePath,
    fixtureMode,
    currentSchemaVersion: CURRENT_SCHEMA_VERSION
  };

  if (fixtureMode) {
    return {
      ...base,
      exists: false,
      schemaVersion: null,
      compatible: true
    };
  }

  if (!initialize && !fs.existsSync(databasePath)) {
    return {
      ...base,
      exists: false,
      schemaVersion: null,
      compatible: true
    };
  }

  const sqlite = new SQLiteWorkspaceStore(databasePath);
  if (initialize) {
    sqlite.ensureReady();
  } else {
    sqlite.ensureSQLiteAvailable();
  }

  const schemaVersion = sqlite.readSchemaVersion();
  return {
    ...base,
    exists: fs.existsSync(databasePath),
    schemaVersion,
    compatible: schemaVersion <= CURRENT_SCHEMA_VERSION
  };
}

export function loadHistory({ requestID, caseID = null, limit = 5 }) {
  if (process.env.API_MAN_USE_FIXTURE === "1") {
    return [];
  }

  const sqlite = new SQLiteWorkspaceStore(defaultDatabasePath());
  sqlite.ensureReady();
  return sqlite.loadHistory({ requestID, caseID, limit });
}

export function recordHistory(draft) {
  if (process.env.API_MAN_USE_FIXTURE === "1") {
    return null;
  }

  const sqlite = new SQLiteWorkspaceStore(defaultDatabasePath());
  sqlite.ensureReady();
  return sqlite.recordHistory(draft);
}

export function createRequest(draft) {
  if (process.env.API_MAN_USE_FIXTURE === "1") {
    throw new Error("Cannot create requests while API_MAN_USE_FIXTURE=1.");
  }

  const sqlite = new SQLiteWorkspaceStore(defaultDatabasePath());
  sqlite.ensureReady();
  return sqlite.createRequest(draft);
}

export function createCase(draft, requestID) {
  if (process.env.API_MAN_USE_FIXTURE === "1") {
    throw new Error("Cannot create cases while API_MAN_USE_FIXTURE=1.");
  }

  const sqlite = new SQLiteWorkspaceStore(defaultDatabasePath());
  sqlite.ensureReady();
  return sqlite.createCase(draft, requestID);
}

export function defaultDatabasePath() {
  if (process.env.API_MAN_DB_PATH) {
    return path.resolve(process.env.API_MAN_DB_PATH);
  }

  return path.join(defaultSupportDir(), "apiman.sqlite");
}

function defaultSupportDir() {
  if (process.env.API_MAN_SUPPORT_DIR) {
    return path.resolve(process.env.API_MAN_SUPPORT_DIR);
  }

  return path.join(os.homedir(), "Library/Application Support/ApiMan");
}

export function fixturePath() {
  const candidatePaths = [
    path.resolve(__dirname, "../../fixtures/workspace.example.json"),
    path.resolve(__dirname, "../fixtures/workspace.example.json")
  ];

  const found = candidatePaths.find((candidate) => fs.existsSync(candidate));
  if (!found) {
    throw new Error("Could not find workspace fixture.");
  }

  return found;
}

function loadFixtureWorkspace() {
  return JSON.parse(fs.readFileSync(fixturePath(), "utf8"));
}

class SQLiteWorkspaceStore {
  constructor(databasePath) {
    this.databasePath = databasePath;
    this.sqlite3 = process.env.API_MAN_SQLITE3 ?? "sqlite3";
  }

  ensureReady() {
    this.ensureSQLiteAvailable();
    fs.mkdirSync(path.dirname(this.databasePath), { recursive: true });
    this.ensureAppSettings();
    this.ensureSchemaCompatible();
    this.exec(migrationSQL);
    this.ensureColumn("request_cases", "is_locked", "INTEGER NOT NULL DEFAULT 0");
    this.ensureColumn("requests", "auth_json", "TEXT NOT NULL DEFAULT '{\"type\":\"none\"}'");
    this.ensureColumn("requests", "folder_id", "TEXT");
    this.ensureColumn("requests", "body_mode", "TEXT NOT NULL DEFAULT 'none'");
    this.ensureColumn("requests", "body_template", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("request_cases", "body_mode_override", "TEXT");
    this.ensureColumn("request_cases", "body_override", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("request_history", "case_alias", "TEXT");
    this.ensureColumn("request_history", "case_name", "TEXT");
    this.ensureColumn("request_history", "case_description", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("request_history", "case_variables_json", "TEXT NOT NULL DEFAULT '{}'");
    this.ensureColumn("request_history", "case_header_overrides_json", "TEXT NOT NULL DEFAULT '{}'");
    this.ensureColumn("request_history", "case_expected_notes", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("request_history", "case_safety_override", "TEXT");
    this.ensureColumn("request_history", "request_headers_json", "TEXT NOT NULL DEFAULT '{}'");
    this.ensureColumn("request_history", "request_body_text", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("request_history", "response_headers_json", "TEXT NOT NULL DEFAULT '{}'");
    this.ensureColumn("request_history", "response_body_text", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("environments", "is_default", "INTEGER NOT NULL DEFAULT 0");
    this.ensureDefaultEnvironment();

    const [{ count } = { count: 0 }] = this.query("SELECT COUNT(*) AS count FROM workspaces;");
    if (Number(count) === 0) {
      this.seed(loadFixtureWorkspace());
      this.ensureDefaultEnvironment();
    }
    this.exec(seedDemoMigrationSQL);
    this.writeAppSetting("schema_version", String(CURRENT_SCHEMA_VERSION));
    this.writeAppSetting("schema_owner", "api-man");
  }

  loadWorkspace() {
    const workspace = this.query(`
      SELECT id, name
      FROM workspaces
      ORDER BY created_at
      LIMIT 1;
    `)[0];

    if (!workspace) {
      throw new Error("Workspace is missing.");
    }

    return {
      workspace: {
        id: workspace.id,
        name: workspace.name
      },
      collections: this.loadCollections(workspace.id),
      environments: this.loadEnvironments(workspace.id)
    };
  }

  loadCollections(workspaceId) {
    const collections = this.query(`
      SELECT id, name, description
      FROM collections
      WHERE workspace_id = ${sqlString(workspaceId)}
      ORDER BY sort_order, name;
    `);

    return collections.map((collection) => ({
      id: collection.id,
      name: collection.name,
      description: collection.description,
      folders: this.loadFolders(collection.id),
      requests: this.loadRequests(collection.id, null)
    }));
  }

  loadFolders(collectionId, parentFolderId = null) {
    const parentFilter = parentFolderId === null
      ? "parent_folder_id IS NULL"
      : `parent_folder_id = ${sqlString(parentFolderId)}`;
    const folders = this.query(`
      SELECT id, name, description
      FROM folders
      WHERE collection_id = ${sqlString(collectionId)}
        AND ${parentFilter}
      ORDER BY sort_order, name;
    `);

    return folders.map((folder) => ({
      id: folder.id,
      name: folder.name,
      description: folder.description,
      folders: this.loadFolders(collectionId, folder.id),
      requests: this.loadRequests(collectionId, folder.id)
    }));
  }

  loadRequests(collectionId, folderId = null) {
    const folderFilter = folderId === null
      ? "folder_id IS NULL"
      : `folder_id = ${sqlString(folderId)}`;
    const requests = this.query(`
      SELECT id, folder_id, alias, name, description, method, url_template, auth_json,
             headers_json, body_mode, body_template, tags_json, safety_level, ai_summary
      FROM requests
      WHERE collection_id = ${sqlString(collectionId)}
        AND ${folderFilter}
      ORDER BY sort_order, name;
    `);

    return requests.map((request) => ({
      id: request.id,
      folderId: request.folder_id ?? null,
      alias: request.alias,
      name: request.name,
      description: request.description,
      method: request.method,
      urlTemplate: request.url_template,
      auth: parseJSONColumn(request.auth_json, { type: "none" }),
      headers: parseJSONColumn(request.headers_json, {}),
      bodyMode: request.body_mode ?? "none",
      bodyTemplate: request.body_template ?? "",
      tags: parseJSONColumn(request.tags_json, []),
      safetyLevel: request.safety_level,
      aiSummary: request.ai_summary,
      cases: this.loadCases(request.id)
    }));
  }

  loadCases(requestId) {
    const cases = this.query(`
      SELECT id, alias, name, description, variables_json, header_overrides_json,
             body_mode_override, body_override, expected_notes, safety_override,
             is_default, is_favorite, is_locked
      FROM request_cases
      WHERE request_id = ${sqlString(requestId)}
      ORDER BY sort_order, name;
    `);

    return cases.map((requestCase) => ({
      id: requestCase.id,
      alias: requestCase.alias,
      name: requestCase.name,
      description: requestCase.description,
      variables: parseJSONColumn(requestCase.variables_json, {}),
      headerOverrides: parseJSONColumn(requestCase.header_overrides_json, {}),
      bodyModeOverride: requestCase.body_mode_override ?? null,
      bodyOverride: requestCase.body_override ?? "",
      expectedNotes: requestCase.expected_notes,
      safetyOverride: requestCase.safety_override ?? null,
      isDefault: Number(requestCase.is_default) === 1,
      isFavorite: Number(requestCase.is_favorite) === 1,
      isLocked: Number(requestCase.is_locked) === 1
    }));
  }

  loadEnvironments(workspaceId) {
    const environments = this.query(`
      SELECT id, slug, name, safety_zone, variables_json, is_default
      FROM environments
      WHERE workspace_id = ${sqlString(workspaceId)}
      ORDER BY sort_order, name;
    `);

    return environments.map((environment) => ({
      ...environmentSecretVariables(parseJSONColumn(environment.variables_json, {})),
      id: environment.id,
      slug: environment.slug,
      name: environment.name,
      safetyZone: environment.safety_zone,
      isDefault: Number(environment.is_default) === 1
    }));
  }

  loadHistory({ requestID, caseID = null, limit = 5 }) {
    const boundedLimit = Math.min(Math.max(Number(limit) || 5, 1), 50);
    const caseFilter = caseID ? `AND case_id = ${sqlString(caseID)}` : "";
    const rows = this.query(`
      SELECT id, request_id, case_id, environment_id, method, url, status_code,
             duration_ms, request_headers_json, request_body_text,
             response_headers_json, response_body_text,
             response_body_preview, response_size_bytes,
             error_message, created_at, case_alias, case_name, case_description,
             case_variables_json, case_header_overrides_json,
             case_expected_notes, case_safety_override
      FROM request_history
      WHERE request_id = ${sqlString(requestID)}
      ${caseFilter}
      ORDER BY created_at DESC
      LIMIT ${boundedLimit};
    `);

    return rows.map((entry) => ({
      id: entry.id,
      requestID: entry.request_id,
      caseID: entry.case_id ?? null,
      environmentID: entry.environment_id ?? null,
      method: entry.method,
      url: entry.url,
      caseAlias: entry.case_alias ?? null,
      caseName: entry.case_name ?? null,
      caseDescription: entry.case_description ?? "",
      caseVariables: parseJSONColumn(entry.case_variables_json, {}),
      caseHeaderOverrides: parseJSONColumn(entry.case_header_overrides_json, {}),
      caseExpectedNotes: entry.case_expected_notes ?? "",
      caseSafetyOverride: entry.case_safety_override ?? null,
      requestHeaders: parseJSONColumn(entry.request_headers_json, {}),
      requestBody: entry.request_body_text ?? "",
      statusCode: entry.status_code === null || entry.status_code === undefined ? null : Number(entry.status_code),
      durationMs: entry.duration_ms === null || entry.duration_ms === undefined ? null : Number(entry.duration_ms),
      responseHeaders: parseJSONColumn(entry.response_headers_json, {}),
      responseBody: entry.response_body_text || entry.response_body_preview || "",
      responseBodyPreview: entry.response_body_preview ?? "",
      responseSizeBytes: entry.response_size_bytes === null || entry.response_size_bytes === undefined ? null : Number(entry.response_size_bytes),
      errorMessage: entry.error_message ?? null,
      createdAt: entry.created_at
    }));
  }

  recordHistory(draft) {
    const historyID = `hist_${crypto.randomUUID().toLowerCase()}`;
    const now = new Date().toISOString();
    this.exec(`
      INSERT INTO request_history (
        id, request_id, case_id, environment_id, method, url, status_code,
        duration_ms, request_headers_json, request_body_text,
        response_headers_json, response_body_text, response_body_preview,
        response_size_bytes, error_message, redaction_report_json, created_at,
        case_alias, case_name, case_description, case_variables_json,
        case_header_overrides_json, case_expected_notes, case_safety_override
      )
      VALUES (
        ${sqlString(historyID)},
        ${sqlString(draft.requestID)},
        ${sqlNullableString(draft.caseID)},
        ${sqlNullableString(draft.environmentID)},
        ${sqlString(draft.method)},
        ${sqlString(draft.url)},
        ${sqlNullableNumber(draft.statusCode)},
        ${sqlNullableNumber(draft.durationMs)},
        ${sqlJSON(redactHeaders(draft.requestHeaders ?? {}))},
        ${sqlString(redactSensitiveText(draft.requestBody ?? ""))},
        ${sqlJSON(draft.responseHeaders ?? {})},
        ${sqlString(draft.responseBody ?? draft.responseBodyPreview ?? "")},
        ${sqlString(draft.responseBodyPreview ?? "")},
        ${sqlNullableNumber(draft.responseSizeBytes)},
        ${sqlNullableString(draft.errorMessage)},
        ${sqlJSON({ patternsApplied: 0 })},
        ${sqlString(now)},
        ${sqlNullableString(draft.caseAlias)},
        ${sqlNullableString(draft.caseName)},
        ${sqlString(draft.caseDescription ?? "")},
        ${sqlJSON(draft.caseVariables ?? {})},
        ${sqlJSON(draft.caseHeaderOverrides ?? {})},
        ${sqlString(draft.caseExpectedNotes ?? "")},
        ${sqlNullableString(draft.caseSafetyOverride)}
      );
    `);
    return historyID;
  }

  createRequest(draft) {
    const collectionID = draft.collectionID ?? draft.collectionId ?? this.defaultCollectionID();
    const collection = this.query(`
      SELECT id
      FROM collections
      WHERE id = ${sqlString(collectionID)}
      LIMIT 1;
    `)[0];
    if (!collection) {
      throw new Error(`Collection not found: ${collectionID}`);
    }

    const now = new Date().toISOString();
    const requestID = `req_${crypto.randomUUID().toLowerCase()}`;
    const caseID = `case_${crypto.randomUUID().toLowerCase()}`;
    const alias = this.uniqueRequestAlias(draft.alias ?? "curl.imported");
    const sortOrder = this.nextSortOrder("requests", "collection_id", collectionID);
    const requestCase = draft.initialCase ?? {};

    this.exec(`
      BEGIN IMMEDIATE TRANSACTION;

      INSERT INTO requests (
        id, collection_id, alias, name, description, method, url_template,
        auth_json, headers_json, body_mode, body_template,
        tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
      )
      VALUES (
        ${sqlString(requestID)},
        ${sqlString(collectionID)},
        ${sqlString(alias)},
        ${sqlString(draft.name ?? alias)},
        ${sqlString(draft.description ?? "")},
        ${sqlString(draft.method ?? "GET")},
        ${sqlString(draft.urlTemplate ?? "")},
        ${sqlJSON(draft.auth ?? { type: "none" })},
        ${sqlJSON(draft.headers ?? {})},
        ${sqlString(draft.bodyMode ?? "none")},
        ${sqlString(draft.bodyTemplate ?? "")},
        ${sqlJSON(draft.tags ?? [])},
        ${sqlString(draft.safetyLevel ?? "internal-debug")},
        ${sqlString(draft.aiSummary ?? "")},
        ${sortOrder},
        ${sqlString(now)},
        ${sqlString(now)}
      );

      INSERT INTO request_cases (
        id, request_id, alias, name, description, variables_json,
        header_overrides_json, body_mode_override, body_override,
        expected_notes, safety_override,
        is_default, is_favorite, is_locked, sort_order, created_at, updated_at
      )
      VALUES (
        ${sqlString(caseID)},
        ${sqlString(requestID)},
        ${sqlString(requestCase.alias ?? "draft")},
        ${sqlString(requestCase.name ?? "Draft")},
        ${sqlString(requestCase.description ?? "")},
        ${sqlJSON(requestCase.variables ?? {})},
        ${sqlJSON(requestCase.headerOverrides ?? {})},
        ${sqlNullableString(requestCase.bodyModeOverride ?? null)},
        ${sqlString(requestCase.bodyOverride ?? "")},
        ${sqlString(requestCase.expectedNotes ?? "")},
        ${sqlNullableString(requestCase.safetyOverride ?? null)},
        1,
        ${requestCase.isFavorite ? 1 : 0},
        ${requestCase.isLocked ? 1 : 0},
        0,
        ${sqlString(now)},
        ${sqlString(now)}
      );

      COMMIT;
    `);

    return {
      requestID,
      requestId: requestID,
      caseID,
      caseId: caseID,
      collectionID,
      collectionId: collectionID,
      alias
    };
  }

  createCase(draft, requestID) {
    const request = this.query(`
      SELECT id
      FROM requests
      WHERE id = ${sqlString(requestID)}
      LIMIT 1;
    `)[0];
    if (!request) {
      throw new Error(`Request not found: ${requestID}`);
    }

    const now = new Date().toISOString();
    const caseID = `case_${crypto.randomUUID().toLowerCase()}`;
    const alias = this.uniqueCaseAlias(requestID, draft.alias ?? "imported");
    const sortOrder = this.nextSortOrder("request_cases", "request_id", requestID);

    this.exec(`
      INSERT INTO request_cases (
        id, request_id, alias, name, description, variables_json,
        header_overrides_json, body_mode_override, body_override,
        expected_notes, safety_override,
        is_default, is_favorite, is_locked, sort_order, created_at, updated_at
      )
      VALUES (
        ${sqlString(caseID)},
        ${sqlString(requestID)},
        ${sqlString(alias)},
        ${sqlString(draft.name ?? "Imported")},
        ${sqlString(draft.description ?? "")},
        ${sqlJSON(draft.variables ?? {})},
        ${sqlJSON(draft.headerOverrides ?? {})},
        ${sqlNullableString(draft.bodyModeOverride ?? null)},
        ${sqlString(draft.bodyOverride ?? "")},
        ${sqlString(draft.expectedNotes ?? "")},
        ${sqlNullableString(draft.safetyOverride ?? null)},
        0,
        ${draft.isFavorite ? 1 : 0},
        ${draft.isLocked ? 1 : 0},
        ${sortOrder},
        ${sqlString(now)},
        ${sqlString(now)}
      );
    `);

    return {
      caseID,
      caseId: caseID,
      requestID,
      requestId: requestID
    };
  }

  defaultCollectionID() {
    const row = this.query(`
      SELECT id
      FROM collections
      ORDER BY sort_order, name
      LIMIT 1;
    `)[0];
    if (!row) {
      throw new Error("No collection exists.");
    }
    return row.id;
  }

  uniqueRequestAlias(baseAlias) {
    const normalized = String(baseAlias)
      .trim()
      .replace(/[^A-Za-z0-9_.-]+/g, ".")
      .replace(/[.]{2,}/g, ".")
      .replace(/^[.-]+|[.-]+$/g, "") || "curl.imported";

    let candidate = normalized;
    let suffix = 2;
    while (this.query(`
      SELECT id
      FROM requests
      WHERE alias = ${sqlString(candidate)}
      LIMIT 1;
    `)[0]) {
      candidate = `${normalized}-${suffix}`;
      suffix += 1;
    }

    return candidate;
  }

  uniqueCaseAlias(requestID, baseAlias) {
    const normalized = String(baseAlias)
      .trim()
      .replace(/[^A-Za-z0-9_.-]+/g, ".")
      .replace(/[.]{2,}/g, ".")
      .replace(/^[.-]+|[.-]+$/g, "") || "imported";

    let candidate = normalized;
    let suffix = 2;
    while (this.query(`
      SELECT id
      FROM request_cases
      WHERE request_id = ${sqlString(requestID)}
        AND alias = ${sqlString(candidate)}
      LIMIT 1;
    `)[0]) {
      candidate = `${normalized}-${suffix}`;
      suffix += 1;
    }

    return candidate;
  }

  nextSortOrder(table, parentColumn, parentID) {
    const row = this.query(`
      SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
      FROM ${table}
      WHERE ${parentColumn} = ${sqlString(parentID)};
    `)[0];
    return Number(row?.next_sort_order ?? 0);
  }

  seed(data) {
    const now = new Date().toISOString();
    const statements = [];
    const appendRequests = (requests = [], collectionId, folderId = null) => {
      requests.forEach((request, requestIndex) => {
        const requestAlias = request.alias ?? internalSlug(request.name ?? request.id, "request");
        statements.push(`
          INSERT INTO requests (
            id, collection_id, folder_id, alias, name, description, method, url_template,
            auth_json, headers_json, body_mode, body_template,
            tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
          )
          VALUES (
            ${sqlString(request.id)},
            ${sqlString(collectionId)},
            ${sqlNullableString(folderId)},
            ${sqlString(requestAlias)},
            ${sqlString(request.name)},
            ${sqlString(request.description ?? "")},
            ${sqlString(request.method)},
            ${sqlString(request.urlTemplate)},
            ${sqlJSON(request.auth ?? { type: "none" })},
            ${sqlJSON(request.headers ?? {})},
            ${sqlString(request.bodyMode ?? "none")},
            ${sqlString(request.bodyTemplate ?? "")},
            ${sqlJSON(request.tags ?? [])},
            ${sqlString(request.safetyLevel ?? "internal-debug")},
            ${sqlString(request.aiSummary ?? "")},
            ${requestIndex},
            ${sqlString(now)},
            ${sqlString(now)}
          );
        `);

        (request.cases ?? []).forEach((requestCase, caseIndex) => {
          const caseAlias = requestCase.alias ?? internalSlug(requestCase.name ?? requestCase.id, "case");
          statements.push(`
            INSERT INTO request_cases (
              id, request_id, alias, name, description, variables_json,
              header_overrides_json, body_mode_override, body_override,
              expected_notes, safety_override,
              is_default, is_favorite, is_locked, sort_order, created_at, updated_at
            )
            VALUES (
              ${sqlString(requestCase.id)},
              ${sqlString(request.id)},
              ${sqlString(caseAlias)},
              ${sqlString(requestCase.name)},
              ${sqlString(requestCase.description ?? "")},
              ${sqlJSON(requestCase.variables ?? {})},
              ${sqlJSON(requestCase.headerOverrides ?? {})},
              ${sqlNullableString(requestCase.bodyModeOverride ?? null)},
              ${sqlString(requestCase.bodyOverride ?? "")},
              ${sqlString(requestCase.expectedNotes ?? "")},
              ${requestCase.safetyOverride ? sqlString(requestCase.safetyOverride) : "NULL"},
              ${requestCase.isDefault ? 1 : 0},
              ${requestCase.isFavorite ? 1 : 0},
              ${requestCase.isLocked ? 1 : 0},
              ${caseIndex},
              ${sqlString(now)},
              ${sqlString(now)}
            );
          `);
        });
      });
    };
    const appendFolders = (folders = [], collectionId, parentFolderId = null) => {
      folders.forEach((folder, folderIndex) => {
        statements.push(`
          INSERT INTO folders (
            id, collection_id, parent_folder_id, name, description,
            sort_order, created_at, updated_at
          )
          VALUES (
            ${sqlString(folder.id)},
            ${sqlString(collectionId)},
            ${sqlNullableString(parentFolderId)},
            ${sqlString(folder.name)},
            ${sqlString(folder.description ?? "")},
            ${folderIndex},
            ${sqlString(now)},
            ${sqlString(now)}
          );
        `);

        appendRequests(folder.requests ?? [], collectionId, folder.id);
        appendFolders(folder.folders ?? [], collectionId, folder.id);
      });
    };

    statements.push(`
      INSERT INTO workspaces (id, name, created_at, updated_at)
      VALUES (
        ${sqlString(data.workspace.id)},
        ${sqlString(data.workspace.name)},
        ${sqlString(now)},
        ${sqlString(now)}
      );
    `);

    data.collections.forEach((collection, collectionIndex) => {
      statements.push(`
        INSERT INTO collections (
          id, workspace_id, name, description, sort_order, created_at, updated_at
        )
        VALUES (
          ${sqlString(collection.id)},
          ${sqlString(data.workspace.id)},
          ${sqlString(collection.name)},
          ${sqlString(collection.description ?? "")},
          ${collectionIndex},
          ${sqlString(now)},
          ${sqlString(now)}
        );
      `);

      appendRequests(collection.requests ?? [], collection.id, null);
      appendFolders(collection.folders ?? [], collection.id, null);
    });

    data.environments.forEach((environment, environmentIndex) => {
      statements.push(`
        INSERT INTO environments (
          id, workspace_id, slug, name, safety_zone, variables_json, is_default,
          sort_order, created_at, updated_at
        )
        VALUES (
          ${sqlString(environment.id)},
          ${sqlString(data.workspace.id)},
          ${sqlString(environment.slug)},
          ${sqlString(environment.name)},
          ${sqlString(environment.safetyZone ?? "non-prod")},
          ${sqlJSON(environment.variables ?? {})},
          ${environment.isDefault ? 1 : 0},
          ${environmentIndex},
          ${sqlString(now)},
          ${sqlString(now)}
        );
      `);
    });

    this.exec(`BEGIN IMMEDIATE TRANSACTION;\n${statements.join("\n")}\nCOMMIT;`);
  }

  ensureSQLiteAvailable() {
    const result = spawnSync(this.sqlite3, ["--version"], { encoding: "utf8" });
    if (result.error) {
      throw result.error;
    }
    if (result.status !== 0) {
      throw new Error(result.stderr || "sqlite3 is unavailable.");
    }
  }

  exec(sql) {
    const result = spawnSync(this.sqlite3, [this.databasePath], {
      input: sql,
      encoding: "utf8",
      maxBuffer: 10 * 1024 * 1024
    });

    if (result.error) {
      throw result.error;
    }
    if (result.status !== 0) {
      throw new Error(result.stderr || "sqlite3 execution failed.");
    }
  }

  query(sql) {
    const result = spawnSync(this.sqlite3, ["-json", this.databasePath, sql], {
      encoding: "utf8",
      maxBuffer: 10 * 1024 * 1024
    });

    if (result.error) {
      throw result.error;
    }
    if (result.status !== 0) {
      throw new Error(result.stderr || "sqlite3 query failed.");
    }

    const output = result.stdout.trim();
    if (!output) {
      return [];
    }

    return JSON.parse(output);
  }

  ensureColumn(table, column, definition) {
    const columns = this.query(`PRAGMA table_info(${table});`);
    if (!columns.some((item) => item.name === column)) {
      this.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition};`);
    }
  }

  ensureAppSettings() {
    this.exec(appSettingsSQL);
  }

  readSchemaVersion() {
    if (!fs.existsSync(this.databasePath)) {
      return 0;
    }

    this.ensureAppSettings();
    const rows = this.query("SELECT value FROM app_settings WHERE key = 'schema_version' LIMIT 1;");
    const rawValue = rows[0]?.value ?? "0";
    const version = Number(rawValue);
    if (!Number.isInteger(version) || version < 0) {
      throw new Error(`Invalid APIMan schema_version: ${rawValue}`);
    }
    return version;
  }

  ensureSchemaCompatible() {
    const schemaVersion = this.readSchemaVersion();
    if (schemaVersion > CURRENT_SCHEMA_VERSION) {
      throw new SchemaCompatibilityError(schemaVersion, CURRENT_SCHEMA_VERSION);
    }
  }

  writeAppSetting(key, value) {
    this.exec(`
      INSERT OR REPLACE INTO app_settings (key, value, updated_at)
      VALUES (${sqlString(key)}, ${sqlString(value)}, datetime('now'));
    `);
  }

  ensureDefaultEnvironment() {
    const rows = this.query(`
      SELECT workspace_id
      FROM environments
      GROUP BY workspace_id
      HAVING SUM(CASE WHEN is_default = 1 THEN 1 ELSE 0 END) = 0;
    `);

    for (const row of rows) {
      this.exec(`
        UPDATE environments
        SET is_default = 1,
            updated_at = datetime('now')
        WHERE id = (
          SELECT id
          FROM environments
          WHERE workspace_id = ${sqlString(row.workspace_id)}
          ORDER BY sort_order, name
          LIMIT 1
        );
      `);
    }
  }
}

class SchemaCompatibilityError extends Error {
  constructor(schemaVersion, supportedSchemaVersion) {
    super(
      `This APIMan database uses schema ${schemaVersion}, but this CLI supports schema ${supportedSchemaVersion}. ` +
      "Upgrade api-man before opening this workspace."
    );
    this.name = "SchemaCompatibilityError";
    this.code = "APIMAN_SCHEMA_UNSUPPORTED";
    this.schemaVersion = schemaVersion;
    this.supportedSchemaVersion = supportedSchemaVersion;
  }
}

function parseJSONColumn(value, fallback) {
  if (typeof value !== "string" || value.length === 0) {
    return fallback;
  }

  return JSON.parse(value);
}

function environmentSecretVariables(rawVariables) {
  const variables = {};
  const secretVariableKeys = [];

  for (const [key, value] of Object.entries(rawVariables)) {
    if (isKeychainReference(value)) {
      secretVariableKeys.push(key);
      variables[key] = readKeychainReference(value) ?? "";
    } else {
      variables[key] = value;
    }
  }

  return { variables, secretVariableKeys };
}

const keychainReferencePrefix = "keychain://dev.apiman.ApiMan/env/";
const keychainService = "dev.apiman.ApiMan.environment";

function isKeychainReference(value) {
  return typeof value === "string" && value.startsWith(keychainReferencePrefix);
}

function readKeychainReference(reference) {
  if (process.platform !== "darwin") {
    return null;
  }

  const account = keychainAccount(reference);
  if (!account) {
    return null;
  }

  const result = spawnSync("security", [
    "find-generic-password",
    "-s",
    keychainService,
    "-a",
    account,
    "-w"
  ], {
    encoding: "utf8",
    maxBuffer: 1024 * 1024
  });

  if (result.status !== 0) {
    return null;
  }

  return result.stdout.replace(/\n$/, "");
}

function keychainAccount(reference) {
  const encoded = reference.slice(keychainReferencePrefix.length);
  const base64 = encoded.replaceAll("-", "+").replaceAll("_", "/");
  const padded = base64.padEnd(base64.length + ((4 - base64.length % 4) % 4), "=");

  try {
    return Buffer.from(padded, "base64").toString("utf8");
  } catch {
    return null;
  }
}

function sqlJSON(value) {
  return sqlString(JSON.stringify(value));
}

function redactHeaders(headers) {
  const redacted = {};
  for (const [key, value] of Object.entries(headers)) {
    redacted[key] = isSensitiveHeaderName(key) ? "[REDACTED]" : value;
  }
  return redacted;
}

function redactSensitiveText(value) {
  return String(value ?? "")
    .replace(/("?)(token|secret|password|passwd|api_key|apikey|session|credential)\1\s*[:=]\s*("[^"]+"|[^\s,}]+)/gi, "$1$2$1: [REDACTED]")
    .replace(/(authorization\s*[:=]\s*)(bearer\s+)?[^\s,}]+/gi, "$1[REDACTED]");
}

function isSensitiveHeaderName(key) {
  const normalized = key.toLowerCase();
  return normalized === "authorization"
    || normalized === "cookie"
    || normalized === "set-cookie"
    || /(^|[-_])(token|secret|password|passwd|api[-_]?key|apikey|session)([-_]|$)/i.test(normalized);
}

const appSettingsSQL = `
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
`;

function sqlString(value) {
  return `'${String(value).replaceAll("'", "''")}'`;
}

function internalSlug(value, fallback) {
  const slug = String(value ?? "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
  return slug || fallback;
}

function sqlNullableString(value) {
  return value === null || value === undefined ? "NULL" : sqlString(value);
}

function sqlNullableNumber(value) {
  return value === null || value === undefined ? "NULL" : Number(value);
}

const migrationSQL = `
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS workspaces (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS collections (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS folders (
  id TEXT PRIMARY KEY,
  collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
  parent_folder_id TEXT REFERENCES folders(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS requests (
  id TEXT PRIMARY KEY,
  collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
  folder_id TEXT REFERENCES folders(id) ON DELETE SET NULL,
  alias TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  method TEXT NOT NULL,
  url_template TEXT NOT NULL,
  auth_json TEXT NOT NULL DEFAULT '{"type":"none"}',
  headers_json TEXT NOT NULL DEFAULT '{}',
  body_mode TEXT NOT NULL DEFAULT 'none',
  body_template TEXT NOT NULL DEFAULT '',
  tags_json TEXT NOT NULL DEFAULT '[]',
  safety_level TEXT NOT NULL DEFAULT 'internal-debug',
  ai_summary TEXT NOT NULL DEFAULT '',
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS request_cases (
  id TEXT PRIMARY KEY,
  request_id TEXT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  alias TEXT NOT NULL,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  variables_json TEXT NOT NULL DEFAULT '{}',
  header_overrides_json TEXT NOT NULL DEFAULT '{}',
  body_mode_override TEXT,
  body_override TEXT NOT NULL DEFAULT '',
  expected_notes TEXT NOT NULL DEFAULT '',
  safety_override TEXT,
  is_default INTEGER NOT NULL DEFAULT 0,
  is_favorite INTEGER NOT NULL DEFAULT 0,
  is_locked INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(request_id, alias)
);

CREATE TABLE IF NOT EXISTS environments (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL REFERENCES workspaces(id) ON DELETE CASCADE,
  slug TEXT NOT NULL,
  name TEXT NOT NULL,
  safety_zone TEXT NOT NULL DEFAULT 'non-prod',
  variables_json TEXT NOT NULL DEFAULT '{}',
  is_default INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(workspace_id, slug)
);

CREATE TABLE IF NOT EXISTS request_history (
  id TEXT PRIMARY KEY,
  request_id TEXT NOT NULL REFERENCES requests(id) ON DELETE CASCADE,
  case_id TEXT REFERENCES request_cases(id) ON DELETE SET NULL,
  environment_id TEXT REFERENCES environments(id) ON DELETE SET NULL,
  method TEXT NOT NULL,
  url TEXT NOT NULL,
  status_code INTEGER,
  duration_ms INTEGER,
  response_headers_json TEXT NOT NULL DEFAULT '{}',
  request_headers_json TEXT NOT NULL DEFAULT '{}',
  request_body_text TEXT NOT NULL DEFAULT '',
  response_body_text TEXT NOT NULL DEFAULT '',
  response_body_preview TEXT NOT NULL DEFAULT '',
  response_size_bytes INTEGER,
  error_message TEXT,
  redaction_report_json TEXT NOT NULL DEFAULT '{}',
  created_at TEXT NOT NULL,
  case_alias TEXT,
  case_name TEXT,
  case_description TEXT NOT NULL DEFAULT '',
  case_variables_json TEXT NOT NULL DEFAULT '{}',
  case_header_overrides_json TEXT NOT NULL DEFAULT '{}',
  case_expected_notes TEXT NOT NULL DEFAULT '',
  case_safety_override TEXT
);

CREATE INDEX IF NOT EXISTS idx_collections_workspace_id ON collections(workspace_id);
CREATE INDEX IF NOT EXISTS idx_folders_collection_id ON folders(collection_id);
CREATE INDEX IF NOT EXISTS idx_folders_parent_folder_id ON folders(parent_folder_id);
CREATE INDEX IF NOT EXISTS idx_requests_collection_id ON requests(collection_id);
CREATE INDEX IF NOT EXISTS idx_requests_folder_id ON requests(folder_id);
CREATE INDEX IF NOT EXISTS idx_request_cases_request_id ON request_cases(request_id);
CREATE INDEX IF NOT EXISTS idx_environments_workspace_id ON environments(workspace_id);
CREATE INDEX IF NOT EXISTS idx_history_request_case_created_at
  ON request_history(request_id, case_id, created_at DESC);
`;

const seedDemoMigrationSQL = `
BEGIN IMMEDIATE TRANSACTION;

UPDATE collections
SET name = 'Demo API',
    description = 'Runnable public demo requests backed by JSONPlaceholder.',
    updated_at = datetime('now')
WHERE id = 'col_user';

INSERT INTO folders (
  id, collection_id, parent_folder_id, name, description, sort_order, created_at, updated_at
)
SELECT 'folder_user', 'col_user', NULL, 'User', '', 0, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_user')
  AND NOT EXISTS (SELECT 1 FROM folders WHERE id = 'folder_user');

INSERT INTO folders (
  id, collection_id, parent_folder_id, name, description, sort_order, created_at, updated_at
)
SELECT 'folder_post', 'col_user', NULL, 'Post', '', 1, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_user')
  AND NOT EXISTS (SELECT 1 FROM folders WHERE id = 'folder_post');

UPDATE requests
SET alias = 'demo.getUser',
    folder_id = 'folder_user',
    name = 'Get demo user',
    description = 'Fetch a public JSONPlaceholder user by ID.',
    method = 'GET',
    url_template = '{{host}}/users/:userId',
    headers_json = '{"accept":"application/json"}',
    tags_json = '["demo","user"]',
    safety_level = 'safe-read',
    ai_summary = 'Runnable demo request for inspecting a public user JSON payload.',
    updated_at = datetime('now')
WHERE id = 'req_user_profile';

UPDATE requests
SET alias = 'demo.getPost',
    folder_id = 'folder_post',
    name = 'Get demo post',
    description = 'Fetch a public JSONPlaceholder post by ID.',
    method = 'GET',
    url_template = '{{host}}/posts/:postId',
    headers_json = '{"accept":"application/json"}',
    tags_json = '["demo","post"]',
    safety_level = 'safe-read',
    ai_summary = 'Runnable demo request for inspecting a public post JSON payload.',
    updated_at = datetime('now')
WHERE id = 'req_user_freeze';

UPDATE request_cases
SET alias = 'leanne',
    name = 'Leanne Graham',
    description = 'Fetch JSONPlaceholder user 1.',
    variables_json = '{"userId":"1"}',
    header_overrides_json = '{}',
    expected_notes = '',
    safety_override = NULL,
    is_default = 1,
    is_favorite = 0,
    is_locked = 1,
    updated_at = datetime('now')
WHERE id = 'case_user_normal';

UPDATE request_cases
SET alias = 'clementine',
    name = 'Clementine Bauch',
    description = 'Fetch JSONPlaceholder user 3.',
    variables_json = '{"userId":"3"}',
    header_overrides_json = '{}',
    expected_notes = '',
    safety_override = NULL,
    is_default = 0,
    is_favorite = 0,
    is_locked = 1,
    updated_at = datetime('now')
WHERE id = 'case_user_frozen';

UPDATE request_cases
SET alias = 'first',
    name = 'First post',
    description = 'Fetch JSONPlaceholder post 1.',
    variables_json = '{"postId":"1"}',
    header_overrides_json = '{}',
    expected_notes = '',
    safety_override = NULL,
    is_default = 1,
    is_favorite = 0,
    is_locked = 1,
    updated_at = datetime('now')
WHERE id = 'case_freeze_test_user';

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT
  'case_post_second',
  'req_user_freeze',
  'second',
  'Second post',
  'Fetch JSONPlaceholder post 2.',
  '{"postId":"2"}',
  '{}',
  '',
  NULL,
  0,
  0,
  1,
  1,
  datetime('now'),
  datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_user_freeze')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_post_second');

INSERT INTO collections (
  id, workspace_id, name, description, sort_order, created_at, updated_at
)
SELECT
  'col_http_echo',
  'ws_local',
  'HTTP Echo',
  'Public httpbin.org requests for testing params, bodies, headers, and auth.',
  1,
  datetime('now'),
  datetime('now')
WHERE NOT EXISTS (SELECT 1 FROM collections WHERE id = 'col_http_echo');

INSERT INTO folders (
  id, collection_id, parent_folder_id, name, description, sort_order, created_at, updated_at
)
SELECT 'folder_http_echo', 'col_http_echo', NULL, 'Echo', '', 0, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_http_echo')
  AND NOT EXISTS (SELECT 1 FROM folders WHERE id = 'folder_http_echo');

INSERT INTO requests (
  id, collection_id, folder_id, alias, name, description, method, url_template,
  auth_json, headers_json, body_mode, body_template,
  tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
)
SELECT 'req_echo_get', 'col_http_echo', 'folder_http_echo', 'echo.get', 'Echo query',
  'Send a GET request to httpbin and inspect echoed query values.',
  'GET', '{{echoHost}}/get?source=apiman&case=:caseName',
  '{"type":"none"}', '{"accept":"application/json"}', 'none', '',
  '["demo","echo","params"]', 'safe-read',
  'Runnable public httpbin GET demo. Useful for checking case variables and echoed request metadata.',
  0, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_http_echo')
  AND NOT EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_get');

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, body_mode_override, body_override,
  expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT 'case_echo_get_quick', 'req_echo_get', 'quick', 'Quick echo',
  'Echo a quick query case.', '{"caseName":"quick"}', '{}', NULL, '',
  '', NULL, 1, 0, 1, 0,
  datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_get')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_echo_get_quick');

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, body_mode_override, body_override,
  expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT 'case_echo_get_audit', 'req_echo_get', 'audit', 'Audit echo',
  'Echo a second query case for quick switching.', '{"caseName":"audit"}',
  '{"x-demo-case":"audit"}', NULL, '',
  '', NULL, 0, 0, 1, 1,
  datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_get')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_echo_get_audit');

INSERT INTO requests (
  id, collection_id, folder_id, alias, name, description, method, url_template,
  auth_json, headers_json, body_mode, body_template,
  tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
)
SELECT 'req_echo_json', 'col_http_echo', 'folder_http_echo', 'echo.postJson', 'Echo JSON body',
  'POST JSON to httpbin and inspect the echoed payload.',
  'POST', '{{echoHost}}/anything/orders',
  '{"type":"none"}', '{"accept":"application/json"}', 'json',
  '{"orderId":"{{orderId}}","amount":{{amount}},"currency":"{{currency}}","note":"{{note}}"}',
  '["demo","echo","body"]', 'safe-read',
  'Runnable public httpbin POST demo for inspecting echoed JSON bodies.',
  1, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_http_echo')
  AND NOT EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_json');

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, body_mode_override, body_override,
  expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT 'case_echo_json_small', 'req_echo_json', 'small-order', 'Small order',
  'Echo a small order JSON payload.',
  '{"orderId":"A-1001","amount":"42","currency":"USD","note":"case-small"}',
  '{}', NULL, '', '',
  NULL, 1, 0, 1, 0, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_json')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_echo_json_small');

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, body_mode_override, body_override,
  expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT 'case_echo_json_refund', 'req_echo_json', 'refund-order', 'Refund order',
  'Echo an alternate order JSON payload.',
  '{"orderId":"R-2002","amount":"-15","currency":"USD","note":"case-refund"}',
  '{"x-demo-case":"refund"}', NULL, '',
  '',
  NULL, 0, 0, 1, 1, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_json')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_echo_json_refund');

INSERT INTO requests (
  id, collection_id, folder_id, alias, name, description, method, url_template,
  auth_json, headers_json, body_mode, body_template,
  tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
)
SELECT 'req_echo_bearer', 'col_http_echo', 'folder_http_echo', 'echo.bearerAuth', 'Echo bearer auth',
  'Call httpbin bearer auth with a demo token.',
  'GET', '{{echoHost}}/bearer',
  '{"type":"bearer","bearerToken":"{{demoToken}}"}',
  '{"accept":"application/json"}', 'none', '',
  '["demo","echo","auth"]', 'safe-read',
  'Runnable public httpbin bearer-auth demo. Shows auth handling while redacting tokens from AI-visible output.',
  2, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM collections WHERE id = 'col_http_echo')
  AND NOT EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_bearer');

INSERT INTO request_cases (
  id, request_id, alias, name, description, variables_json,
  header_overrides_json, body_mode_override, body_override,
  expected_notes, safety_override,
  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
)
SELECT 'case_echo_bearer_demo', 'req_echo_bearer', 'demo-token', 'Demo token',
  'Use the demoToken environment variable as a Bearer token.',
  '{}', '{}', NULL, '', '',
  NULL, 1, 0, 1, 0, datetime('now'), datetime('now')
WHERE EXISTS (SELECT 1 FROM requests WHERE id = 'req_echo_bearer')
  AND NOT EXISTS (SELECT 1 FROM request_cases WHERE id = 'case_echo_bearer_demo');

UPDATE requests
SET folder_id = 'folder_http_echo',
    updated_at = datetime('now')
WHERE id IN ('req_echo_get', 'req_echo_json', 'req_echo_bearer')
  AND EXISTS (SELECT 1 FROM folders WHERE id = 'folder_http_echo');

COMMIT;
`;
