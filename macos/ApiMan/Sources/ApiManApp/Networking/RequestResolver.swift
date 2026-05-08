import Foundation

enum RequestResolutionError: Error, LocalizedError {
    case invalidURL(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        }
    }
}

struct ResolvedHTTPRequest: Equatable {
    let urlRequest: URLRequest
    let displayURL: String
    let displayHeaders: [String: String]
    let displayBody: String?
}

enum RequestResolver {
    static func resolve(
        request: APIRequest,
        requestCase: RequestCase,
        environment: APIEnvironment
    ) throws -> ResolvedHTTPRequest {
        let variables = environment.variables.merging(requestCase.variables) { _, caseValue in
            caseValue
        }

        let resolvedURLString = resolveTemplate(request.urlTemplate, variables: variables, encodePathValues: true)
        guard let url = URL(string: resolvedURLString) else {
            throw RequestResolutionError.invalidURL(resolvedURLString)
        }

        var resolvedHeaders = request.headers
            .merging(requestCase.headerOverrides) { _, caseValue in caseValue }
            .mapValues { resolveTemplate($0, variables: variables, encodePathValues: false) }
        applyAuth(request.auth, to: &resolvedHeaders, variables: variables)

        var urlRequest = URLRequest(url: url, timeoutInterval: 30)
        urlRequest.httpMethod = request.method.rawValue

        let effectiveBodyMode = requestCase.bodyModeOverride ?? request.bodyMode
        let rawBody = requestCase.bodyOverride.trimmed.isEmpty ? request.bodyTemplate : requestCase.bodyOverride
        let resolvedBody = resolveBody(rawBody, mode: effectiveBodyMode, headers: &resolvedHeaders, variables: variables)

        for (key, value) in resolvedHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        urlRequest.httpBody = resolvedBody.data

        return ResolvedHTTPRequest(
            urlRequest: urlRequest,
            displayURL: resolvedURLString,
            displayHeaders: redactHeaders(resolvedHeaders),
            displayBody: resolvedBody.display
        )
    }

    private static func applyAuth(
        _ auth: RequestAuth,
        to headers: inout [String: String],
        variables: [String: String]
    ) {
        switch auth.type {
        case .none:
            return
        case .bearer:
            let token = resolveTemplate(auth.bearerToken, variables: variables, encodePathValues: false)
            if !token.trimmed.isEmpty {
                headers["Authorization"] = "Bearer \(token)"
            }
        case .basic:
            let username = resolveTemplate(auth.username, variables: variables, encodePathValues: false)
            let password = resolveTemplate(auth.password, variables: variables, encodePathValues: false)
            let raw = "\(username):\(password)"
            if let encoded = raw.data(using: .utf8)?.base64EncodedString(), !raw.trimmed.isEmpty {
                headers["Authorization"] = "Basic \(encoded)"
            }
        case .apiKeyHeader:
            let name = resolveTemplate(auth.apiKeyHeader, variables: variables, encodePathValues: false)
            let value = resolveTemplate(auth.apiKeyValue, variables: variables, encodePathValues: false)
            if !name.trimmed.isEmpty {
                headers[name] = value
            }
        }
    }

    private static func resolveBody(
        _ template: String,
        mode: RequestBodyMode,
        headers: inout [String: String],
        variables: [String: String]
    ) -> (data: Data?, display: String?) {
        guard mode != .none else {
            return (nil, nil)
        }

        let body = resolveTemplate(template, variables: variables, encodePathValues: false)
        guard !body.trimmed.isEmpty else {
            return (nil, nil)
        }

        switch mode {
        case .none:
            return (nil, nil)
        case .json:
            ensureContentType("application/json", headers: &headers)
        case .text:
            ensureContentType("text/plain; charset=utf-8", headers: &headers)
        case .formURLEncoded:
            ensureContentType("application/x-www-form-urlencoded", headers: &headers)
        }

        return (body.data(using: .utf8), body)
    }

    private static func ensureContentType(_ value: String, headers: inout [String: String]) {
        let hasContentType = headers.keys.contains { $0.lowercased() == "content-type" }
        if !hasContentType {
            headers["content-type"] = value
        }
    }

    private static func resolveTemplate(
        _ template: String,
        variables: [String: String],
        encodePathValues: Bool
    ) -> String {
        var resolved = template

        for (key, value) in variables {
            resolved = resolved.replacingOccurrences(of: "{{\(key)}}", with: value)
            resolved = resolved.replacingOccurrences(
                of: ":\(key)",
                with: encodePathValues ? urlPathEncode(value) : value
            )
        }

        return resolved
    }

    private static func urlPathEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private static func redactHeaders(_ headers: [String: String]) -> [String: String] {
        headers.mapValues { value in value }.reduce(into: [:]) { result, entry in
            if isSensitiveHeaderName(entry.key) {
                result[entry.key] = "[REDACTED]"
            } else {
                result[entry.key] = entry.value
            }
        }
    }

    private static func isSensitiveHeaderName(_ key: String) -> Bool {
        let normalized = key.lowercased()
        if normalized == "authorization" || normalized == "cookie" || normalized == "set-cookie" {
            return true
        }

        return normalized.range(
            of: #"(^|[-_])(token|secret|password|passwd|api[-_]?key|apikey|session)([-_]|$)"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }
}
