import {
  loadWorkspace,
  loadHistory,
  recordHistory
} from "./workspace-store.js";

let workspaceCache;

export function resetWorkspaceCache() {
  workspaceCache = undefined;
}

export function getWorkspace() {
  workspaceCache ??= loadWorkspace();
  return workspaceCache;
}

function findEnvironment(workspace, environmentRef) {
  if (!environmentRef) {
    return workspace.environments.find((env) => env.isDefault) ?? workspace.environments[0];
  }

  return workspace.environments.find((env) =>
    env.slug === environmentRef || env.id === environmentRef || env.name === environmentRef
  );
}

export function listRequests({ collectionId } = {}) {
  return flattenRequests(getWorkspace())
    .filter(({ collection }) => !collectionId || collection.id === collectionId)
    .map(({ collection, folderPath, collectionPath, request }) => ({
      requestId: request.id,
      requestName: request.name,
      description: request.description,
      method: request.method,
      collectionId: collection.id,
      collectionName: collection.name,
      folderPath,
      collectionPath,
      urlTemplate: request.urlTemplate,
      auth: authSummary(request.auth),
      body: {
        mode: request.bodyMode ?? "none"
      },
      aiNotes: request.aiSummary,
      caseCount: request.cases.length,
      cases: request.cases.map((requestCase) => caseListItem(requestCase))
    }));
}

export function searchRequests({ query, limit = 10 } = {}) {
  const normalizedQuery = String(query ?? "").trim().toLowerCase();
  if (!normalizedQuery) {
    throw new UserFacingError("INVALID_ARGUMENT", "Missing search query.");
  }

  return flattenRequests(getWorkspace())
    .map(({ collection, folderPath, collectionPath, request }) => {
      const fields = searchableFields(request, collectionPath, folderPath);
      const matchedFields = [...new Set(fields
        .filter((field) => field.value.toLowerCase().includes(normalizedQuery))
        .map((field) => field.name))];
      const score = matchedFields.length === 0 ? 0 : Math.min(1, matchedFields.length / 3);

      return {
        request,
        collection,
        folderPath,
        collectionPath,
        matchedFields,
        score
      };
    })
    .filter((match) => match.score > 0)
    .sort((left, right) => right.score - left.score || left.request.name.localeCompare(right.request.name))
    .slice(0, Number(limit) || 10)
    .map(({ collection, folderPath, collectionPath, request, matchedFields, score }) => ({
      requestId: request.id,
      requestName: request.name,
      description: request.description,
      method: request.method,
      collectionId: collection.id,
      collectionName: collection.name,
      folderPath,
      collectionPath,
      urlTemplate: request.urlTemplate,
      aiNotes: request.aiSummary,
      cases: request.cases.map((requestCase) => caseListItem(requestCase)),
      matchedFields,
      score
    }));
}

export function getRequestDetail(input = {}) {
  const requestRef = requestLookup(input);
  const found = findRequest(requestRef);
  if (!found) {
    throw new UserFacingError("REQUEST_NOT_FOUND", `Request not found: ${requestRef}`);
  }

  return toAIRequestCard(found);
}

export function listCases(input = {}) {
  const requestRef = requestLookup(input);
  const found = findRequest(requestRef);
  if (!found) {
    throw new UserFacingError("REQUEST_NOT_FOUND", `Request not found: ${requestRef}`);
  }

  return {
    request: requestReference(found),
    cases: found.request.cases.map((requestCase) => caseCard(requestCase))
  };
}

export async function runRequestCase(input = {}) {
  const requestRef = requestLookup(input);
  const caseRef = caseLookup(input);
  const environment = input.environment;
  const record = input.record ?? true;
  const found = findRequest(requestRef);
  if (!found) {
    throw new UserFacingError("REQUEST_NOT_FOUND", `Request not found: ${requestRef}`);
  }

  const workspace = getWorkspace();
  const selectedEnvironment = findEnvironment(workspace, environment);
  if (!selectedEnvironment) {
    throw new UserFacingError("ENVIRONMENT_NOT_FOUND", `Environment not found: ${environment ?? "default"}`);
  }

  const { request } = found;
  const requestCase = findCase(request, caseRef);
  if (!requestCase) {
    throw new UserFacingError("CASE_NOT_FOUND", `Case not found: ${caseRef}`);
  }

  const resolved = resolveRequest(request, requestCase, selectedEnvironment);
  const plan = {
    request: {
      requestId: request.id,
      requestName: request.name,
      description: request.description,
      collectionPath: found.collectionPath,
      folderPath: found.folderPath,
      method: request.method,
      urlTemplate: request.urlTemplate,
      resolvedUrl: resolved.url,
      headers: resolved.displayHeaders,
      body: {
        mode: resolved.bodyMode,
        preview: resolved.displayBody
      },
      aiNotes: request.aiSummary
    },
    case: {
      caseId: requestCase.id,
      caseName: requestCase.name,
      description: requestCase.description,
      variables: requestCase.variables ?? {},
      headerOverrides: redactHeaders(requestCase.headerOverrides ?? {}),
      body: {
        modeOverride: requestCase.bodyModeOverride ?? null,
        overridePreview: previewBodyTemplate(requestCase.bodyOverride ?? "")
      },
      isLocked: requestCase.isLocked
    },
    environment: {
      environmentId: selectedEnvironment.id,
      environmentKey: selectedEnvironment.slug,
      environmentName: selectedEnvironment.name
    }
  };

  const startedAt = Date.now();

  try {
    const response = await fetch(resolved.url, {
      method: request.method,
      headers: resolved.headers,
      ...(resolved.body === undefined ? {} : { body: resolved.body })
    });
    const responseText = await response.text();
    const durationMs = Date.now() - startedAt;
    const bodyPreview = previewBody(responseText);
    const responseBody = historyBody(responseText);
    const responseHeaders = redactHeaders(Object.fromEntries(response.headers.entries()));
    const historyDraft = {
      requestID: request.id,
      caseID: requestCase.id,
      environmentID: selectedEnvironment.id,
      method: request.method,
      url: resolved.url,
      caseAlias: requestCase.alias,
      caseName: requestCase.name,
      caseDescription: requestCase.description,
      caseVariables: requestCase.variables ?? {},
      caseHeaderOverrides: requestCase.headerOverrides ?? {},
      caseExpectedNotes: "",
      caseSafetyOverride: null,
      requestHeaders: resolved.displayHeaders,
      requestBody: resolved.displayBody ?? "",
      statusCode: response.status,
      durationMs,
      responseHeaders,
      responseBody,
      responseBodyPreview: bodyPreview,
      responseSizeBytes: Buffer.byteLength(responseText),
      errorMessage: null
    };
    const historyId = record ? tryRecordHistory(historyDraft) : null;

    return {
      status: "executed",
      historyId,
      ...plan,
      response: {
        statusCode: response.status,
        statusText: response.statusText,
        durationMs,
        headers: responseHeaders,
        bodyPreview
      },
      redactionReport: {
        secretsRedacted: countRedactions(responseHeaders, bodyPreview)
      }
    };
  } catch (error) {
    const durationMs = Date.now() - startedAt;
    const errorMessage = error instanceof Error ? error.message : String(error);
    const historyDraft = {
      requestID: request.id,
      caseID: requestCase.id,
      environmentID: selectedEnvironment.id,
      method: request.method,
      url: resolved.url,
      caseAlias: requestCase.alias,
      caseName: requestCase.name,
      caseDescription: requestCase.description,
      caseVariables: requestCase.variables ?? {},
      caseHeaderOverrides: requestCase.headerOverrides ?? {},
      caseExpectedNotes: "",
      caseSafetyOverride: null,
      requestHeaders: resolved.displayHeaders,
      requestBody: resolved.displayBody ?? "",
      statusCode: null,
      durationMs,
      responseHeaders: {},
      responseBody: "",
      responseBodyPreview: "",
      responseSizeBytes: null,
      errorMessage
    };
    const historyId = record ? tryRecordHistory(historyDraft) : null;

    return {
      status: "failed",
      historyId,
      ...plan,
      response: {
        durationMs,
        errorMessage
      }
    };
  }
}

export function getResponseHistory(input = {}) {
  const requestRef = requestLookup(input);
  const caseRef = caseLookup(input);
  const limit = input.limit ?? 5;
  const found = findRequest(requestRef);
  if (!found) {
    throw new UserFacingError("REQUEST_NOT_FOUND", `Request not found: ${requestRef}`);
  }

  const requestCase = caseRef ? findCase(found.request, caseRef) : null;
  if (caseRef && !requestCase) {
    throw new UserFacingError("CASE_NOT_FOUND", `Case not found: ${caseRef}`);
  }

  return loadHistory({
    requestID: found.request.id,
    caseID: requestCase?.id ?? null,
    limit: Number(limit) || 5
  }).map((entry) => ({
    id: entry.id,
    requestId: entry.requestID,
    requestName: found.request.name,
    collectionPath: found.collectionPath,
    caseId: entry.caseID,
    caseName: entry.caseName,
    environmentId: entry.environmentID,
    method: entry.method,
    url: entry.url,
    statusCode: entry.statusCode,
    durationMs: entry.durationMs,
    createdAt: entry.createdAt,
    responseHeaders: entry.responseHeaders,
    responseBody: entry.responseBody,
    responsePreview: entry.responseBodyPreview,
    request: {
      headers: entry.requestHeaders ?? {},
      body: {
        preview: previewBodyTemplate(entry.requestBody ?? "")
      }
    },
    errorMessage: entry.errorMessage
  }));
}

export function flattenRequests(data) {
  return data.collections.flatMap((collection) => {
    const rows = [];
    const appendRequests = (requests = [], folderNames = []) => {
      for (const request of requests) {
        rows.push({
          collection,
          folderPath: folderNames.join(" / "),
          collectionPath: [collection.name, ...folderNames].join(" / "),
          request
        });
      }
    };
    const walkFolders = (folders = [], parentNames = []) => {
      for (const folder of folders) {
        const names = [...parentNames, folder.name];
        appendRequests(folder.requests ?? [], names);
        walkFolders(folder.folders ?? [], names);
      }
    };

    appendRequests(collection.requests ?? [], []);
    walkFolders(collection.folders ?? [], []);
    return rows;
  });
}

export function findRequest(requestIdOrAlias) {
  if (!requestIdOrAlias) {
    return undefined;
  }

  const normalized = String(requestIdOrAlias).toLowerCase();
  return flattenRequests(getWorkspace()).find(({ request }) =>
    request.id === requestIdOrAlias
      || request.alias === requestIdOrAlias
      || request.name.toLowerCase() === normalized
  );
}

export function toAIRequestCard(found) {
  const { collection, collectionPath, folderPath, request } = found;
  return {
    requestId: request.id,
    requestName: request.name,
    description: request.description,
    collectionId: collection.id,
    collectionName: collection.name,
    folderPath,
    collectionPath,
    method: request.method,
    urlTemplate: request.urlTemplate,
    auth: authSummary(request.auth),
    headers: redactHeaders(request.headers ?? {}),
    body: {
      mode: request.bodyMode ?? "none",
      templatePreview: previewBodyTemplate(request.bodyTemplate ?? "")
    },
    aiNotes: request.aiSummary,
    cases: request.cases.map((requestCase) => caseCard(requestCase))
  };
}

function caseCard(requestCase) {
  return {
    caseId: requestCase.id,
    caseName: requestCase.name,
    description: requestCase.description,
    variables: requestCase.variables ?? {},
    headerOverrides: redactHeaders(requestCase.headerOverrides ?? {}),
    body: {
      modeOverride: requestCase.bodyModeOverride ?? null,
      overridePreview: previewBodyTemplate(requestCase.bodyOverride ?? ""),
      hasOverride: Boolean((requestCase.bodyOverride ?? "").trim())
    },
    isDefault: requestCase.isDefault,
    isLocked: requestCase.isLocked
  };
}

function caseListItem(requestCase) {
  return {
    caseId: requestCase.id,
    caseName: requestCase.name,
    description: requestCase.description,
    variables: requestCase.variables ?? {},
    isDefault: requestCase.isDefault,
    isLocked: requestCase.isLocked
  };
}

function requestReference(found) {
  return {
    requestId: found.request.id,
    requestName: found.request.name,
    description: found.request.description,
    method: found.request.method,
    urlTemplate: found.request.urlTemplate,
    collectionPath: found.collectionPath,
    folderPath: found.folderPath,
    aiNotes: found.request.aiSummary
  };
}

export function resolveRequest(request, requestCase, environment) {
  const variables = {
    ...(environment.variables ?? {}),
    ...(requestCase.variables ?? {})
  };

  let url = request.urlTemplate;
  for (const [key, value] of Object.entries(variables)) {
    url = url.replaceAll(`{{${key}}}`, value);
    url = url.replaceAll(`:${key}`, encodeURIComponent(value));
  }

  const headers = {
    ...(request.headers ?? {}),
    ...(requestCase.headerOverrides ?? {})
  };

  for (const [key, value] of Object.entries(headers)) {
    headers[key] = String(value).replace(/\{\{([^}]+)\}\}/g, (_, name) => variables[name] ?? `{{${name}}}`);
  }
  applyAuth(request.auth ?? { type: "none" }, headers, variables);

  const bodyMode = requestCase.bodyModeOverride ?? request.bodyMode ?? "none";
  const bodyTemplate = String(requestCase.bodyOverride ?? "").trim()
    ? requestCase.bodyOverride
    : request.bodyTemplate ?? "";
  const body = resolveBody(bodyTemplate, bodyMode, headers, variables);

  return {
    url,
    headers,
    displayHeaders: redactHeaders(headers),
    body,
    bodyMode,
    displayBody: body === undefined ? null : previewBodyTemplate(body)
  };
}

function applyAuth(auth, headers, variables) {
  switch (auth?.type ?? "none") {
    case "none":
      return;
    case "bearer": {
      const token = resolveInlineTemplate(auth.bearerToken ?? "", variables).trim();
      if (token) {
        headers.Authorization = `Bearer ${token}`;
      }
      return;
    }
    case "basic": {
      const username = resolveInlineTemplate(auth.username ?? "", variables);
      const password = resolveInlineTemplate(auth.password ?? "", variables);
      const raw = `${username}:${password}`;
      if (raw.trim()) {
        headers.Authorization = `Basic ${Buffer.from(raw, "utf8").toString("base64")}`;
      }
      return;
    }
    case "api-key-header": {
      const name = resolveInlineTemplate(auth.apiKeyHeader ?? "", variables).trim();
      const value = resolveInlineTemplate(auth.apiKeyValue ?? "", variables);
      if (name) {
        headers[name] = value;
      }
      return;
    }
    default:
      return;
  }
}

function resolveBody(template, mode, headers, variables) {
  if (!mode || mode === "none") {
    return undefined;
  }

  const body = resolveInlineTemplate(template, variables);
  if (!body.trim()) {
    return undefined;
  }

  switch (mode) {
    case "json":
      ensureHeader(headers, "content-type", "application/json");
      break;
    case "text":
      ensureHeader(headers, "content-type", "text/plain; charset=utf-8");
      break;
    case "form-url-encoded":
      ensureHeader(headers, "content-type", "application/x-www-form-urlencoded");
      break;
    default:
      break;
  }

  return body;
}

function ensureHeader(headers, key, value) {
  const exists = Object.keys(headers).some((item) => item.toLowerCase() === key.toLowerCase());
  if (!exists) {
    headers[key] = value;
  }
}

function resolveInlineTemplate(template, variables) {
  return String(template ?? "").replace(/\{\{([^}]+)\}\}/g, (_, name) => variables[name] ?? `{{${name}}}`);
}

function authSummary(auth) {
  const type = auth?.type ?? "none";
  switch (type) {
    case "api-key-header":
      return {
        type,
        header: auth?.apiKeyHeader ?? ""
      };
    case "bearer":
    case "basic":
      return {
        type,
        configured: [
          auth?.bearerToken,
          auth?.username,
          auth?.password
        ].some((value) => String(value ?? "").trim().length > 0)
      };
    default:
      return { type: "none" };
  }
}

function previewBodyTemplate(value) {
  const redacted = redactSensitiveText(String(value ?? ""));
  return redacted.length > 1600 ? `${redacted.slice(0, 1600)}\n\n[preview truncated]` : redacted;
}

export function redactHeaders(headers) {
  const redacted = {};
  for (const [key, value] of Object.entries(headers)) {
    redacted[key] = isSensitiveHeaderName(key) ? "[REDACTED]" : value;
  }
  return redacted;
}

export function previewBody(body) {
  const redacted = redactSensitiveText(formatMaybeJSON(body));
  const maxLength = 8000;

  if (redacted.length <= maxLength) {
    return redacted;
  }

  return `${redacted.slice(0, maxLength)}\n\n[CLI preview truncated]`;
}

function historyBody(body) {
  const redacted = redactSensitiveText(formatMaybeJSON(body));
  const maxLength = 512 * 1024;

  if (redacted.length <= maxLength) {
    return redacted;
  }

  return `${redacted.slice(0, maxLength)}\n\n[History body truncated]`;
}

export class UserFacingError extends Error {
  constructor(code, message) {
    super(message);
    this.name = "UserFacingError";
    this.code = code;
  }
}

function findCase(request, caseIdOrAlias) {
  if (!caseIdOrAlias) {
    return request.cases.find((item) => item.isDefault) ?? request.cases[0];
  }

  const normalized = String(caseIdOrAlias).toLowerCase();
  return request.cases.find((item) =>
    item.id === caseIdOrAlias || item.alias === caseIdOrAlias || item.name.toLowerCase() === normalized
  );
}

function searchableFields(request, collectionPath, folderPath) {
  return [
    { name: "collectionPath", value: collectionPath },
    { name: "folderPath", value: folderPath },
    { name: "requestName", value: request.name },
    { name: "request.description", value: request.description },
    { name: "aiNotes", value: request.aiSummary },
    ...request.cases.flatMap((requestCase) => [
      { name: "caseName", value: requestCase.name },
      { name: "case.description", value: requestCase.description }
    ])
  ];
}

function requestLookup(input = {}) {
  return input.request ?? input.requestId ?? input.requestName ?? input.requestIdOrAlias;
}

function caseLookup(input = {}) {
  return input.case ?? input.caseId ?? input.caseName ?? input.caseIdOrAlias;
}

function formatMaybeJSON(body) {
  try {
    return JSON.stringify(JSON.parse(body), null, 2);
  } catch {
    return body;
  }
}

function redactSensitiveText(value) {
  return value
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

function countRedactions(headers, bodyPreview) {
  const headerCount = Object.values(headers).filter((value) => value === "[REDACTED]").length;
  const bodyCount = (bodyPreview.match(/\[REDACTED]/g) ?? []).length;
  return headerCount + bodyCount;
}

function tryRecordHistory(historyDraft) {
  try {
    return recordHistory(historyDraft);
  } catch (error) {
    if (process.env.API_MAN_STRICT_STORAGE === "1") {
      throw error;
    }
    return null;
  }
}
