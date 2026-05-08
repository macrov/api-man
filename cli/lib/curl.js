const SUPPORTED_METHODS = new Set(["GET", "POST", "PUT", "PATCH", "DELETE"]);

export function parseCurlCommand(command) {
  const tokens = tokenizeShell(command);
  const warnings = [];
  let cursor = 0;

  while (cursor < tokens.length && isEnvAssignment(tokens[cursor])) {
    cursor += 1;
  }
  if (tokens[cursor] === "curl") {
    cursor += 1;
  }

  let method;
  let url;
  let user;
  let useGetQuery = false;
  const headers = {};
  const dataSegments = [];

  for (let index = cursor; index < tokens.length; index += 1) {
    const token = tokens[index];

    if (token === "--") {
      continue;
    }

    if (token === "-X" || token === "--request") {
      method = nextValue(tokens, ++index, token);
      continue;
    }
    if (token.startsWith("-X") && token.length > 2) {
      method = token.slice(2);
      continue;
    }
    if (token.startsWith("--request=")) {
      method = token.slice("--request=".length);
      continue;
    }

    if (token === "-H" || token === "--header") {
      parseHeader(nextValue(tokens, ++index, token), headers, warnings);
      continue;
    }
    if (token.startsWith("-H") && token.length > 2) {
      parseHeader(token.slice(2), headers, warnings);
      continue;
    }
    if (token.startsWith("--header=")) {
      parseHeader(token.slice("--header=".length), headers, warnings);
      continue;
    }

    if (isDataFlag(token)) {
      dataSegments.push(nextValue(tokens, ++index, token));
      continue;
    }
    if (token.startsWith("--data=")) {
      dataSegments.push(token.slice("--data=".length));
      continue;
    }
    if (token.startsWith("--data-raw=")) {
      dataSegments.push(token.slice("--data-raw=".length));
      continue;
    }
    if (token.startsWith("--data-binary=")) {
      dataSegments.push(token.slice("--data-binary=".length));
      continue;
    }
    if (token.startsWith("-d") && token.length > 2) {
      dataSegments.push(token.slice(2));
      continue;
    }

    if (token === "--url") {
      url = nextValue(tokens, ++index, token);
      continue;
    }
    if (token.startsWith("--url=")) {
      url = token.slice("--url=".length);
      continue;
    }

    if (token === "-u" || token === "--user") {
      user = nextValue(tokens, ++index, token);
      continue;
    }
    if (token.startsWith("-u") && token.length > 2) {
      user = token.slice(2);
      continue;
    }
    if (token.startsWith("--user=")) {
      user = token.slice("--user=".length);
      continue;
    }

    if (token === "-b" || token === "--cookie") {
      headers.cookie = nextValue(tokens, ++index, token);
      continue;
    }
    if (token.startsWith("--cookie=")) {
      headers.cookie = token.slice("--cookie=".length);
      continue;
    }

    if (token === "-G" || token === "--get") {
      useGetQuery = true;
      continue;
    }

    if (token === "-F" || token === "--form" || token.startsWith("--form=")) {
      warnings.push("multipart/form-data import is not supported yet; imported body may need manual edits.");
      if (token === "-F" || token === "--form") {
        index += 1;
      }
      continue;
    }

    if (isIgnoredFlag(token)) {
      continue;
    }

    if (optionConsumesValue(token)) {
      index += 1;
      warnings.push(`Ignored curl option ${token}.`);
      continue;
    }

    if (token.startsWith("-")) {
      warnings.push(`Ignored curl option ${token}.`);
      continue;
    }

    url ??= token;
  }

  if (!url) {
    throw new Error("Could not find a URL in the curl command.");
  }

  let bodyTemplate = "";
  if (dataSegments.length > 0) {
    if (useGetQuery) {
      url = appendQuery(url, dataSegments.join("&"));
    } else {
      bodyTemplate = dataSegments.join("&");
      method ??= "POST";
    }
  }

  method = String(method ?? "GET").toUpperCase();
  if (!SUPPORTED_METHODS.has(method)) {
    throw new Error(`Unsupported HTTP method: ${method}.`);
  }

  const extraction = extractURLVariables(url, warnings);
  const auth = extractAuth(headers, user, warnings);
  const bodyMode = inferBodyMode(bodyTemplate, headers);

  return {
    method,
    url,
    urlTemplate: extraction.urlTemplate,
    variables: extraction.variables,
    variableSources: extraction.variableSources,
    auth,
    headers,
    bodyMode,
    bodyTemplate,
    warnings
  };
}

export function draftFromCurl(command, options = {}) {
  const parsed = parseCurlCommand(command);
  const alias = options.alias ?? suggestedAlias(parsed);
  const name = options.name ?? suggestedName(parsed);
  const caseName = options.caseName ?? suggestedCaseName(parsed);

  return {
    draft: {
      collectionID: options.collectionId ?? options.collectionID ?? null,
      alias,
      name,
      description: "Imported from cURL.",
      method: parsed.method,
      urlTemplate: parsed.urlTemplate,
      auth: parsed.auth,
      headers: parsed.headers,
      bodyMode: parsed.bodyMode,
      bodyTemplate: parsed.bodyTemplate,
      tags: ["imported", "curl"],
      safetyLevel: "safe-read",
      aiSummary: `Imported cURL request for ${parsed.method} ${parsed.url}.`,
      initialCase: {
        alias: "imported",
        name: caseName,
        description: "Initial case imported from cURL.",
        variables: parsed.variables,
        headerOverrides: {},
        bodyModeOverride: null,
        bodyOverride: "",
        expectedNotes: "",
        safetyOverride: null,
        isFavorite: false,
        isLocked: false
      }
    },
    parsed
  };
}

export function buildCurlCommand({ method, url, headers = {}, body }) {
  const parts = ["curl"];
  const normalizedMethod = String(method ?? "GET").toUpperCase();
  if (normalizedMethod !== "GET") {
    parts.push("-X", shellQuote(normalizedMethod));
  }
  parts.push(shellQuote(url));

  for (const [key, value] of Object.entries(headers).sort(([left], [right]) => left.localeCompare(right))) {
    parts.push("-H", shellQuote(`${key}: ${value}`));
  }

  if (body !== undefined && String(body).trim()) {
    parts.push("--data-raw", shellQuote(String(body)));
  }

  return parts.join(" ");
}

export function shellQuote(value) {
  return `'${String(value).replaceAll("'", "'\\''")}'`;
}

function tokenizeShell(input) {
  const tokens = [];
  let current = "";
  let quote = null;
  let escaped = false;

  for (let index = 0; index < input.length; index += 1) {
    const char = input[index];

    if (escaped) {
      if (char !== "\n") {
        current += char;
      }
      escaped = false;
      continue;
    }

    if (quote !== "'") {
      if (char === "\\") {
        escaped = true;
        continue;
      }
    }

    if (quote) {
      if (char === quote) {
        quote = null;
      } else {
        current += char;
      }
      continue;
    }

    if (char === "'" || char === "\"") {
      quote = char;
      continue;
    }

    if (/\s/.test(char)) {
      if (current.length > 0) {
        tokens.push(current);
        current = "";
      }
      continue;
    }

    current += char;
  }

  if (escaped) {
    current += "\\";
  }
  if (quote) {
    throw new Error("Unterminated quote in curl command.");
  }
  if (current.length > 0) {
    tokens.push(current);
  }

  return tokens;
}

function nextValue(tokens, index, option) {
  const value = tokens[index];
  if (value === undefined) {
    throw new Error(`Missing value for ${option}.`);
  }
  return value;
}

function isDataFlag(token) {
  return token === "-d"
    || token === "--data"
    || token === "--data-raw"
    || token === "--data-binary"
    || token === "--data-ascii"
    || token === "--data-urlencode";
}

function parseHeader(value, headers, warnings) {
  const separator = value.indexOf(":");
  if (separator === -1) {
    warnings.push(`Ignored malformed header: ${value}`);
    return;
  }

  const key = value.slice(0, separator).trim();
  const headerValue = value.slice(separator + 1).trim();
  if (!key) {
    warnings.push(`Ignored malformed header: ${value}`);
    return;
  }

  headers[key] = headerValue;
}

function extractAuth(headers, user, warnings) {
  if (user) {
    const separator = user.indexOf(":");
    return {
      type: "basic",
      username: separator === -1 ? user : user.slice(0, separator),
      password: separator === -1 ? "" : user.slice(separator + 1)
    };
  }

  const authEntry = Object.entries(headers).find(([key]) => key.toLowerCase() === "authorization");
  if (!authEntry) {
    return { type: "none" };
  }

  const [headerName, value] = authEntry;
  const bearerMatch = value.match(/^Bearer\s+(.+)$/i);
  if (bearerMatch) {
    delete headers[headerName];
    return {
      type: "bearer",
      bearerToken: bearerMatch[1]
    };
  }

  const basicMatch = value.match(/^Basic\s+(.+)$/i);
  if (basicMatch) {
    try {
      const decoded = Buffer.from(basicMatch[1], "base64").toString("utf8");
      const separator = decoded.indexOf(":");
      delete headers[headerName];
      return {
        type: "basic",
        username: separator === -1 ? decoded : decoded.slice(0, separator),
        password: separator === -1 ? "" : decoded.slice(separator + 1)
      };
    } catch {
      warnings.push("Could not decode Basic authorization header.");
    }
  }

  return { type: "none" };
}

function inferBodyMode(body, headers) {
  if (!body.trim()) {
    return "none";
  }

  const contentType = Object.entries(headers)
    .find(([key]) => key.toLowerCase() === "content-type")?.[1]
    ?.toLowerCase() ?? "";

  if (contentType.includes("json") || /^[\s\n\r]*[\[{]/.test(body)) {
    return "json";
  }
  if (contentType.includes("x-www-form-urlencoded")) {
    return "form-url-encoded";
  }

  return "text";
}

function extractURLVariables(rawURL, warnings) {
  let url;
  try {
    url = new URL(rawURL);
  } catch {
    warnings.push("Could not inspect URL structure for automatic variable extraction.");
    return {
      urlTemplate: rawURL,
      variables: {},
      variableSources: []
    };
  }

  const variables = {};
  const variableSources = [];
  const pathSegments = url.pathname.split("/");
  const templatedSegments = pathSegments.map((segment, index) => {
    if (!segment) {
      return segment;
    }

    const decoded = safeDecode(segment);
    const previous = previousPathName(pathSegments, index);
    if (!shouldExtractPathSegment(decoded, previous)) {
      return segment;
    }

    const key = uniqueVariableName(pathVariableName(previous), variables);
    variables[key] = decoded;
    variableSources.push({ key, value: decoded, source: "path" });
    return `:${key}`;
  });

  const query = buildTemplatedQuery(url.search, variables, variableSources);
  return {
    urlTemplate: `${url.protocol}//${url.host}${templatedSegments.join("/")}${query}${url.hash}`,
    variables,
    variableSources
  };
}

function previousPathName(pathSegments, index) {
  for (let cursor = index - 1; cursor >= 0; cursor -= 1) {
    const candidate = safeDecode(pathSegments[cursor] ?? "");
    if (candidate && !shouldSkipPathContext(candidate)) {
      return candidate;
    }
  }
  return "";
}

function shouldExtractPathSegment(segment, previous) {
  if (!segment || segment.startsWith(":") || segment.includes("{{") || segment.includes("}}")) {
    return false;
  }
  if (shouldSkipPathContext(segment)) {
    return false;
  }

  return /^\d+$/.test(segment)
    || /^[0-9a-f]{24}$/i.test(segment)
    || /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(segment)
    || (previous && /id$/i.test(previous) && /^[A-Za-z0-9_-]{4,}$/.test(segment));
}

function shouldSkipPathContext(segment) {
  return /^v\d+$/i.test(segment)
    || /^(api|rest|graphql|rpc)$/i.test(segment);
}

function pathVariableName(previous) {
  let base = String(previous || "id")
    .replace(/[^A-Za-z0-9]+/g, " ")
    .trim()
    .split(/\s+/)
    .map((part, index) => index === 0 ? part.toLowerCase() : capitalize(part))
    .join("");

  if (!base) {
    base = "id";
  }
  if (base.endsWith("ies") && base.length > 3) {
    base = `${base.slice(0, -3)}y`;
  } else if (base.endsWith("s") && base.length > 3) {
    base = base.slice(0, -1);
  }

  if (/id$/i.test(base)) {
    return lowerFirst(base);
  }
  return `${lowerFirst(base)}Id`;
}

function buildTemplatedQuery(search, variables, variableSources) {
  if (!search || search === "?") {
    return "";
  }

  const pairs = search.slice(1).split("&").filter((part) => part.length > 0);
  if (pairs.length === 0) {
    return "";
  }

  const templatedPairs = pairs.map((pair) => {
    const separator = pair.indexOf("=");
    const rawKey = separator === -1 ? pair : pair.slice(0, separator);
    const rawValue = separator === -1 ? "" : pair.slice(separator + 1);
    const key = safeDecode(rawKey);
    const value = safeDecode(rawValue.replace(/\+/g, " "));

    if (!key || !value || value.startsWith(":") || value.includes("{{") || value.includes("}}")) {
      return pair;
    }

    const variableName = uniqueVariableName(queryVariableName(key), variables);
    variables[variableName] = value;
    variableSources.push({ key: variableName, value, source: "query", queryKey: key });
    return `${rawKey}=:${variableName}`;
  });

  return `?${templatedPairs.join("&")}`;
}

function queryVariableName(key) {
  const parts = String(key)
    .replace(/\[\]$/g, "")
    .split(/[^A-Za-z0-9]+/)
    .filter(Boolean);
  if (parts.length === 0) {
    return "value";
  }
  return parts
    .map((part, index) => index === 0 ? part.toLowerCase() : capitalize(part))
    .join("");
}

function uniqueVariableName(base, variables) {
  const normalized = lowerFirst(String(base || "value").replace(/^[^A-Za-z_]+/, "")) || "value";
  let candidate = normalized;
  let suffix = 2;
  while (Object.prototype.hasOwnProperty.call(variables, candidate)) {
    candidate = `${normalized}${suffix}`;
    suffix += 1;
  }
  return candidate;
}

function safeDecode(value) {
  try {
    return decodeURIComponent(String(value));
  } catch {
    return String(value);
  }
}

function appendQuery(url, query) {
  if (!query) {
    return url;
  }
  return `${url}${url.includes("?") ? "&" : "?"}${query}`;
}

function suggestedAlias(parsed) {
  const url = safeURL(parsed.urlTemplate ?? parsed.url);
  const pathParts = url.pathname.split("/").filter(Boolean);
  const tail = pathParts.length > 0
    ? pathParts.map((part) => part.replace(/^:/, "")).join(".")
    : url.hostname.replace(/^www\./, "");
  return sanitizeAlias(`curl.${parsed.method.toLowerCase()}.${tail}`);
}

function suggestedName(parsed) {
  const url = safeURL(parsed.urlTemplate ?? parsed.url);
  return `${parsed.method} ${url.pathname || "/"}`;
}

function suggestedCaseName(parsed) {
  const entries = Object.entries(parsed.variables ?? {});
  if (entries.length === 0) {
    return "Imported";
  }

  const [key, value] = entries[0];
  return `${caseNameLabel(key)} ${value}`.trim();
}

function caseNameLabel(key) {
  let label = String(key).replace(/Id$/i, "");
  label = label.replace(/([a-z0-9])([A-Z])/g, "$1 $2").trim();
  if (!label) {
    label = key;
  }
  return label
    .split(/\s+/)
    .map(capitalize)
    .join(" ");
}

function capitalize(value) {
  const text = String(value);
  return text ? `${text[0].toUpperCase()}${text.slice(1)}` : text;
}

function lowerFirst(value) {
  const text = String(value);
  return text ? `${text[0].toLowerCase()}${text.slice(1)}` : text;
}

function sanitizeAlias(value) {
  const sanitized = value
    .replace(/[^A-Za-z0-9_.-]+/g, ".")
    .replace(/[.]{2,}/g, ".")
    .replace(/^[.-]+|[.-]+$/g, "");
  return sanitized || "curl.imported";
}

function safeURL(value) {
  try {
    return new URL(value);
  } catch {
    return new URL("https://example.invalid/");
  }
}

function isEnvAssignment(token) {
  return /^[A-Za-z_][A-Za-z0-9_]*=/.test(token);
}

function isIgnoredFlag(token) {
  return token === "-L"
    || token === "--location"
    || token === "-s"
    || token === "-S"
    || token === "--silent"
    || token === "--show-error"
    || token === "--compressed"
    || token === "-k"
    || token === "--insecure"
    || token === "-i"
    || token === "--include"
    || token === "--http1.1"
    || token === "--http2";
}

function optionConsumesValue(token) {
  return token === "-A"
    || token === "--user-agent"
    || token === "--connect-timeout"
    || token === "--max-time"
    || token === "--proxy"
    || token === "--cacert"
    || token === "--cert"
    || token === "--key";
}
