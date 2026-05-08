import Foundation

struct CurlImportResult: Hashable {
    var method: HTTPMethod
    var url: String
    var urlTemplate: String
    var variables: [String: String]
    var variableSources: [CurlImportVariableSource]
    var auth: RequestAuth
    var headers: [String: String]
    var bodyMode: RequestBodyMode
    var bodyTemplate: String
    var warnings: [String]
}

struct CurlImportVariableSource: Hashable, Identifiable {
    var id: String { "\(source):\(key)" }
    var key: String
    var value: String
    var source: String
    var queryKey: String?
}

enum CurlImportParser {
    static func parse(_ command: String) throws -> CurlImportResult {
        let tokens = try tokenize(command)
        var index = 0
        var method: HTTPMethod?
        var url: String?
        var user: String?
        var useGetQuery = false
        var headers: [String: String] = [:]
        var dataSegments: [String] = []
        var warnings: [String] = []

        while index < tokens.count && isEnvironmentAssignment(tokens[index]) {
            index += 1
        }
        if index < tokens.count && tokens[index] == "curl" {
            index += 1
        }

        while index < tokens.count {
            let token = tokens[index]

            switch token {
            case "--":
                index += 1
            case "-X", "--request":
                index += 1
                method = try parseMethod(nextValue(tokens, index: index, option: token))
                index += 1
            case "-H", "--header":
                index += 1
                parseHeader(try nextValue(tokens, index: index, option: token), headers: &headers, warnings: &warnings)
                index += 1
            case "-d", "--data", "--data-raw", "--data-binary", "--data-ascii", "--data-urlencode":
                index += 1
                dataSegments.append(try nextValue(tokens, index: index, option: token))
                index += 1
            case "--url":
                index += 1
                url = try nextValue(tokens, index: index, option: token)
                index += 1
            case "-u", "--user":
                index += 1
                user = try nextValue(tokens, index: index, option: token)
                index += 1
            case "-b", "--cookie":
                index += 1
                headers["cookie"] = try nextValue(tokens, index: index, option: token)
                index += 1
            case "-G", "--get":
                useGetQuery = true
                index += 1
            case "-F", "--form":
                index += 2
                warnings.append("multipart/form-data import is not supported yet.")
            default:
                if let rawMethod = inlineOptionValue(token, names: ["--request"]) {
                    method = try parseMethod(rawMethod)
                    index += 1
                } else if let rawHeader = inlineOptionValue(token, names: ["--header"]) {
                    parseHeader(rawHeader, headers: &headers, warnings: &warnings)
                    index += 1
                } else if let rawURL = inlineOptionValue(token, names: ["--url"]) {
                    url = rawURL
                    index += 1
                } else if let rawUser = inlineOptionValue(token, names: ["--user"]) {
                    user = rawUser
                    index += 1
                } else if let rawCookie = inlineOptionValue(token, names: ["--cookie"]) {
                    headers["cookie"] = rawCookie
                    index += 1
                } else if let rawData = inlineOptionValue(token, names: ["--data", "--data-raw", "--data-binary"]) {
                    dataSegments.append(rawData)
                    index += 1
                } else if token.hasPrefix("-X"), token.count > 2 {
                    method = try parseMethod(String(token.dropFirst(2)))
                    index += 1
                } else if token.hasPrefix("-H"), token.count > 2 {
                    parseHeader(String(token.dropFirst(2)), headers: &headers, warnings: &warnings)
                    index += 1
                } else if token.hasPrefix("-d"), token.count > 2 {
                    dataSegments.append(String(token.dropFirst(2)))
                    index += 1
                } else if token.hasPrefix("-u"), token.count > 2 {
                    user = String(token.dropFirst(2))
                    index += 1
                } else if token.hasPrefix("--form=") {
                    warnings.append("multipart/form-data import is not supported yet.")
                    index += 1
                } else if ignoredFlag(token) {
                    index += 1
                } else if optionConsumesValue(token) {
                    warnings.append("Ignored curl option \(token).")
                    index += 2
                } else if token.hasPrefix("-") {
                    warnings.append("Ignored curl option \(token).")
                    index += 1
                } else {
                    url = url ?? token
                    index += 1
                }
            }
        }

        guard var resolvedURL = url, !resolvedURL.trimmed.isEmpty else {
            throw CurlImportError.missingURL
        }

        var bodyTemplate = ""
        if !dataSegments.isEmpty {
            if useGetQuery {
                resolvedURL = appendQuery(dataSegments.joined(separator: "&"), to: resolvedURL)
            } else {
                bodyTemplate = dataSegments.joined(separator: "&")
                method = method ?? .post
            }
        }

        let extraction = extractURLVariables(resolvedURL, warnings: &warnings)
        let auth = extractAuth(user: user, headers: &headers, warnings: &warnings)
        let bodyMode = inferBodyMode(bodyTemplate, headers: headers)

        return CurlImportResult(
            method: method ?? .get,
            url: resolvedURL,
            urlTemplate: extraction.urlTemplate,
            variables: extraction.variables,
            variableSources: extraction.variableSources,
            auth: auth,
            headers: headers,
            bodyMode: bodyMode,
            bodyTemplate: bodyTemplate,
            warnings: warnings
        )
    }

    static func requestDraft(
        from command: String,
        collectionID: APICollection.ID,
        folderID: RequestFolder.ID? = nil,
        alias aliasOverride: String? = nil,
        name nameOverride: String? = nil,
        suggestedTags: [String] = []
    ) throws -> RequestDraft {
        let parsed = try parse(command)
        let alias = aliasOverride?.trimmed.isEmpty == false
            ? aliasOverride!.trimmed
            : suggestedAlias(for: parsed)
        let name = nameOverride?.trimmed.isEmpty == false
            ? nameOverride!.trimmed
            : suggestedName(for: parsed)
        let caseName = suggestedCaseName(for: parsed)
        let tags = Array(Set(suggestedTags + ["imported", "curl"])).sorted()

        return RequestDraft(
            collectionID: collectionID,
            folderID: folderID,
            alias: alias,
            name: name,
            description: "Imported from cURL.",
            method: parsed.method,
            urlTemplate: parsed.urlTemplate,
            auth: parsed.auth,
            headers: parsed.headers,
            bodyMode: parsed.bodyMode,
            bodyTemplate: parsed.bodyTemplate,
            tags: tags,
            safetyLevel: .safeRead,
            aiSummary: "Imported cURL request for \(parsed.method.rawValue) \(parsed.url).",
            initialCase: RequestCaseDraft(
                alias: "imported",
                name: caseName,
                description: "Initial case imported from cURL.",
                variables: parsed.variables,
                headerOverrides: [:],
                bodyModeOverride: nil,
                bodyOverride: "",
                expectedNotes: "",
                safetyOverride: nil,
                isFavorite: false,
                isLocked: false
            )
        )
    }

    static func suggestedAlias(for result: CurlImportResult) -> String {
        guard let components = URLComponents(string: result.urlTemplate) else {
            return "curl.imported"
        }

        let path = components.path
            .split(separator: "/")
            .map { String($0).replacingOccurrences(of: ":", with: "") }
            .joined(separator: ".")
        let host = components.host?.replacingOccurrences(of: "www.", with: "") ?? "request"
        let tail = path.isEmpty ? host : path
        return sanitizeAlias("curl.\(result.method.rawValue.lowercased()).\(tail)")
    }

    static func suggestedName(for result: CurlImportResult) -> String {
        let path = URLComponents(string: result.urlTemplate)?.path
        return "\(result.method.rawValue) \(path?.isEmpty == false ? path! : "/")"
    }

    static func suggestedCaseName(for result: CurlImportResult) -> String {
        guard let entry = result.variables.sorted(by: { $0.key < $1.key }).first else {
            return "Imported"
        }
        return "\(caseNameLabel(entry.key)) \(entry.value)".trimmed
    }

    private static func tokenize(_ input: String) throws -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false

        for character in input {
            if escaped {
                if character != "\n" {
                    current.append(character)
                }
                escaped = false
                continue
            }

            if quote != "'" && character == "\\" {
                escaped = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                continue
            }

            if character == "'" || character == "\"" {
                quote = character
                continue
            }

            if character.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                continue
            }

            current.append(character)
        }

        if escaped {
            current.append("\\")
        }
        if quote != nil {
            throw CurlImportError.unterminatedQuote
        }
        if !current.isEmpty {
            tokens.append(current)
        }

        return tokens
    }

    private static func parseMethod(_ value: String) throws -> HTTPMethod {
        guard let method = HTTPMethod(rawValue: value.uppercased()) else {
            throw CurlImportError.unsupportedMethod(value)
        }
        return method
    }

    private static func nextValue(_ tokens: [String], index: Int, option: String) throws -> String {
        guard index < tokens.count else {
            throw CurlImportError.missingOptionValue(option)
        }
        return tokens[index]
    }

    private static func parseHeader(
        _ value: String,
        headers: inout [String: String],
        warnings: inout [String]
    ) {
        guard let separator = value.firstIndex(of: ":") else {
            warnings.append("Ignored malformed header: \(value)")
            return
        }

        let key = String(value[..<separator]).trimmed
        let headerValue = String(value[value.index(after: separator)...]).trimmed
        guard !key.isEmpty else {
            warnings.append("Ignored malformed header: \(value)")
            return
        }

        headers[key] = headerValue
    }

    private static func extractAuth(
        user: String?,
        headers: inout [String: String],
        warnings: inout [String]
    ) -> RequestAuth {
        if let user {
            let parts = user.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            return RequestAuth(
                type: .basic,
                username: parts.first.map(String.init) ?? "",
                password: parts.count > 1 ? String(parts[1]) : ""
            )
        }

        guard let authKey = headers.keys.first(where: { $0.lowercased() == "authorization" }),
              let authValue = headers[authKey] else {
            return .none
        }

        if authValue.lowercased().hasPrefix("bearer ") {
            headers.removeValue(forKey: authKey)
            return RequestAuth(
                type: .bearer,
                bearerToken: String(authValue.dropFirst(7)).trimmed
            )
        }

        if authValue.lowercased().hasPrefix("basic ") {
            let encoded = String(authValue.dropFirst(6)).trimmed
            if let data = Data(base64Encoded: encoded),
               let decoded = String(data: data, encoding: .utf8) {
                let parts = decoded.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                headers.removeValue(forKey: authKey)
                return RequestAuth(
                    type: .basic,
                    username: parts.first.map(String.init) ?? "",
                    password: parts.count > 1 ? String(parts[1]) : ""
                )
            }
            warnings.append("Could not decode Basic authorization header.")
        }

        return .none
    }

    private static func inferBodyMode(_ body: String, headers: [String: String]) -> RequestBodyMode {
        guard !body.trimmed.isEmpty else {
            return .none
        }

        let contentType = headers.first { $0.key.lowercased() == "content-type" }?.value.lowercased() ?? ""
        if contentType.contains("json") || body.trimmed.hasPrefix("{") || body.trimmed.hasPrefix("[") {
            return .json
        }
        if contentType.contains("x-www-form-urlencoded") {
            return .formURLEncoded
        }
        return .text
    }

    private static func appendQuery(_ query: String, to url: String) -> String {
        guard !query.isEmpty else {
            return url
        }
        return "\(url)\(url.contains("?") ? "&" : "?")\(query)"
    }

    private static func extractURLVariables(
        _ rawURL: String,
        warnings: inout [String]
    ) -> (urlTemplate: String, variables: [String: String], variableSources: [CurlImportVariableSource]) {
        guard let components = URLComponents(string: rawURL),
              let scheme = components.scheme,
              let host = components.host else {
            warnings.append("Could not inspect URL structure for automatic variable extraction.")
            return (rawURL, [:], [])
        }

        var variables: [String: String] = [:]
        var variableSources: [CurlImportVariableSource] = []
        let pathSegments = components.path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let templatedSegments = pathSegments.enumerated().map { index, segment -> String in
            guard !segment.isEmpty else {
                return segment
            }

            let decoded = safeDecode(segment)
            let previous = previousPathName(pathSegments: pathSegments, index: index)
            guard shouldExtractPathSegment(decoded, previous: previous) else {
                return segment
            }

            let key = uniqueVariableName(pathVariableName(previous), existing: variables)
            variables[key] = decoded
            variableSources.append(CurlImportVariableSource(key: key, value: decoded, source: "path", queryKey: nil))
            return ":\(key)"
        }

        let query = buildTemplatedQuery(
            components.percentEncodedQuery,
            variables: &variables,
            variableSources: &variableSources
        )
        let port = components.port.map { ":\($0)" } ?? ""
        let urlTemplate = "\(scheme)://\(host)\(port)\(templatedSegments.joined(separator: "/"))\(query)\(components.percentEncodedFragment.map { "#\($0)" } ?? "")"
        return (urlTemplate, variables, variableSources)
    }

    private static func previousPathName(pathSegments: [String], index: Int) -> String {
        guard index > 0 else {
            return ""
        }

        for cursor in stride(from: index - 1, through: 0, by: -1) {
            let candidate = safeDecode(pathSegments[cursor])
            if !candidate.isEmpty && !shouldSkipPathContext(candidate) {
                return candidate
            }
        }

        return ""
    }

    private static func shouldExtractPathSegment(_ segment: String, previous: String) -> Bool {
        guard !segment.isEmpty,
              !segment.hasPrefix(":"),
              !segment.contains("{{"),
              !segment.contains("}}"),
              !shouldSkipPathContext(segment) else {
            return false
        }

        return matches(segment, #"^\d+$"#)
            || matches(segment, #"(?i)^[0-9a-f]{24}$"#)
            || matches(segment, #"(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"#)
            || (!previous.isEmpty && previous.lowercased().hasSuffix("id") && matches(segment, #"^[A-Za-z0-9_-]{4,}$"#))
    }

    private static func shouldSkipPathContext(_ segment: String) -> Bool {
        matches(segment, #"(?i)^v\d+$"#) || matches(segment, #"(?i)^(api|rest|graphql|rpc)$"#)
    }

    private static func pathVariableName(_ previous: String) -> String {
        var base = camelCase(previous.isEmpty ? "id" : previous)
        if base.hasSuffix("ies"), base.count > 3 {
            base = String(base.dropLast(3)) + "y"
        } else if base.hasSuffix("s"), base.count > 3 {
            base = String(base.dropLast())
        }

        if base.lowercased().hasSuffix("id") {
            return lowerFirst(base)
        }
        return "\(lowerFirst(base))Id"
    }

    private static func buildTemplatedQuery(
        _ percentEncodedQuery: String?,
        variables: inout [String: String],
        variableSources: inout [CurlImportVariableSource]
    ) -> String {
        guard let percentEncodedQuery, !percentEncodedQuery.isEmpty else {
            return ""
        }

        let pairs = percentEncodedQuery.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
        let templatedPairs = pairs.map { pair -> String in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let rawKey = parts.first ?? ""
            let rawValue = parts.count > 1 ? parts[1] : ""
            let key = safeDecode(rawKey)
            let value = safeDecode(rawValue.replacingOccurrences(of: "+", with: " "))

            guard !key.isEmpty,
                  !value.isEmpty,
                  !value.hasPrefix(":"),
                  !value.contains("{{"),
                  !value.contains("}}") else {
                return pair
            }

            let variableName = uniqueVariableName(queryVariableName(key), existing: variables)
            variables[variableName] = value
            variableSources.append(CurlImportVariableSource(key: variableName, value: value, source: "query", queryKey: key))
            return "\(rawKey)=:\(variableName)"
        }

        return "?\(templatedPairs.joined(separator: "&"))"
    }

    private static func queryVariableName(_ key: String) -> String {
        let cleaned = key.replacingOccurrences(of: #"\[\]$"#, with: "", options: .regularExpression)
        let result = camelCase(cleaned)
        return result.isEmpty ? "value" : result
    }

    private static func uniqueVariableName(_ base: String, existing: [String: String]) -> String {
        let normalized = lowerFirst(base.replacingOccurrences(of: #"^[^A-Za-z_]+"#, with: "", options: .regularExpression))
        let root = normalized.isEmpty ? "value" : normalized
        var candidate = root
        var suffix = 2
        while existing.keys.contains(candidate) {
            candidate = "\(root)\(suffix)"
            suffix += 1
        }
        return candidate
    }

    private static func safeDecode(_ value: String) -> String {
        value.removingPercentEncoding ?? value
    }

    private static func inlineOptionValue(_ token: String, names: [String]) -> String? {
        for name in names {
            let prefix = "\(name)="
            if token.hasPrefix(prefix) {
                return String(token.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private static func sanitizeAlias(_ value: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
        var output = ""
        var previousWasDot = false

        for character in value {
            if allowed.contains(character) {
                output.append(character)
                previousWasDot = false
            } else if !previousWasDot {
                output.append(".")
                previousWasDot = true
            }
        }

        let trimmed = output.trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        return trimmed.isEmpty ? "curl.imported" : trimmed
    }

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }

    private static func camelCase(_ value: String) -> String {
        let parts = value
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        guard let first = parts.first else {
            return ""
        }

        return lowerFirst(first) + parts.dropFirst().map(capitalize).joined()
    }

    private static func caseNameLabel(_ key: String) -> String {
        let stripped = key.replacingOccurrences(of: #"(?i)id$"#, with: "", options: .regularExpression)
        let spaced = stripped.replacingOccurrences(
            of: #"([a-z0-9])([A-Z])"#,
            with: "$1 $2",
            options: .regularExpression
        )
        let source = spaced.trimmed.isEmpty ? key : spaced
        return source
            .split(separator: " ")
            .map { capitalize(String($0)) }
            .joined(separator: " ")
    }

    private static func capitalize(_ value: String) -> String {
        guard let first = value.first else {
            return value
        }
        return String(first).uppercased() + String(value.dropFirst())
    }

    private static func lowerFirst(_ value: String) -> String {
        guard let first = value.first else {
            return value
        }
        return String(first).lowercased() + String(value.dropFirst())
    }

    private static func isEnvironmentAssignment(_ token: String) -> Bool {
        guard let first = token.first, first.isLetter || first == "_" else {
            return false
        }
        return token.contains("=") && !token.hasPrefix("http")
    }

    private static func ignoredFlag(_ token: String) -> Bool {
        [
            "-L", "--location", "-s", "-S", "--silent", "--show-error",
            "--compressed", "-k", "--insecure", "-i", "--include",
            "--http1.1", "--http2"
        ].contains(token)
    }

    private static func optionConsumesValue(_ token: String) -> Bool {
        [
            "-A", "--user-agent", "--connect-timeout", "--max-time",
            "--proxy", "--cacert", "--cert", "--key"
        ].contains(token)
    }
}

enum CurlImportError: LocalizedError {
    case missingURL
    case unterminatedQuote
    case unsupportedMethod(String)
    case missingOptionValue(String)

    var errorDescription: String? {
        switch self {
        case .missingURL:
            return "Could not find a URL in the cURL command."
        case .unterminatedQuote:
            return "Unterminated quote in cURL command."
        case .unsupportedMethod(let method):
            return "Unsupported HTTP method: \(method)."
        case .missingOptionValue(let option):
            return "Missing value for \(option)."
        }
    }
}
