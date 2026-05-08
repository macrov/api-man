import Foundation
import Network

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@main
struct NativeRequestRunnerCheck {
    static func main() async throws {
        let server = OneShotHTTPServer(
            body: #"{"ok":true,"source":"runner"}"#,
            headers: [
                "content-type": "application/json",
                "x-runner": "ok"
            ]
        )
        try server.start()

        let request = APIRequest(
            id: "req_runner_check",
            alias: "runner.check",
            name: "Runner check",
            description: "Runner regression request.",
            method: .get,
            urlTemplate: "{{localHost}}/users/:userId?verbose=:verbose",
            auth: RequestAuth(type: .bearer, bearerToken: "{{token}}"),
            headers: [
                "accept": "application/json",
                "x-case": "{{caseName}}"
            ],
            tags: [],
            safetyLevel: .safeRead,
            aiSummary: "Runner regression.",
            cases: []
        )
        let requestCase = RequestCase(
            id: "case_runner_check",
            alias: "runner",
            name: "Runner case",
            description: "Runner case description.",
            variables: [
                "userId": "42",
                "verbose": "true",
                "caseName": "native"
            ],
            headerOverrides: [:],
            expectedNotes: "",
            safetyOverride: nil,
            isDefault: true,
            isFavorite: false,
            isLocked: false
        )
        let environment = APIEnvironment(
            id: "env_runner",
            slug: "runner",
            name: "Runner",
            safetyZone: "test",
            variables: [
                "localHost": "http://127.0.0.1:\(server.port)",
                "token": "runner-token"
            ],
            isDefault: true
        )

        let plan = try RequestResolver.resolve(
            request: request,
            requestCase: requestCase,
            environment: environment
        )
        try expect(plan.displayURL == "http://127.0.0.1:\(server.port)/users/42?verbose=true", "Resolver should merge environment and case variables into URL.")
        try expect(plan.displayHeaders["Authorization"] == "[REDACTED]", "Resolver should redact Authorization in display headers.")
        try expect(plan.urlRequest.value(forHTTPHeaderField: "Authorization") == "Bearer runner-token", "Runner should keep executable Authorization header.")
        try expect(plan.urlRequest.value(forHTTPHeaderField: "x-case") == "native", "Resolver should template request headers.")

        let runner = await MainActor.run { RequestRunner() }
        let history = await runner.send(request: request, requestCase: requestCase, environment: environment)

        guard let history else {
            throw CheckError("Runner did not return history draft.")
        }
        try expect(history.statusCode == 200, "Runner should record 200 status.")
        let contentType = history.responseHeaders.first { $0.key.lowercased() == "content-type" }?.value
        try expect(contentType == "application/json", "Runner should preserve response headers.")
        try expect(history.responseBody.contains(#""ok" : true"#), "Runner should pretty-print JSON response body.")
        try expect(history.responseBodyPreview == history.responseBody, "Small response preview should equal full body.")
        try expect(history.caseVariables["userId"] == "42", "Runner history should preserve case variables.")
        try expect(history.requestHeaders["Authorization"] == "[REDACTED]", "Runner history should preserve redacted request headers.")
        try expect(history.requestHeaders["x-case"] == "native", "Runner history should preserve templated request headers.")
        try expect(history.requestBody.isEmpty, "GET runner history should record an empty request body.")
        try expect(history.errorMessage == nil, "Runner should not record error on successful response.")

        let state = await MainActor.run { runner.state }
        guard case .succeeded(let result) = state else {
            throw CheckError("Runner state should be succeeded.")
        }
        try expect(result.statusCode == 200, "Succeeded state should carry status code.")
        try expect(result.responseSizeBytes > 0, "Succeeded state should carry response size.")

        print("Native request runner checks passed.")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw CheckError(message)
        }
    }
}

final class OneShotHTTPServer {
    private let body: String
    private let headers: [String: String]
    private let queue = DispatchQueue(label: "dev.apiman.runner-check.server")
    private var listener: NWListener?
    private let ready = DispatchSemaphore(value: 0)
    private var capturedPort: UInt16 = 0

    var port: UInt16 {
        capturedPort
    }

    init(body: String, headers: [String: String]) {
        self.body = body
        self.headers = headers
    }

    func start() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else {
                return
            }
            if case .ready = state, let port = listener.port?.rawValue {
                self.capturedPort = port
                self.ready.signal()
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)

        if ready.wait(timeout: .now() + 3) == .timedOut {
            throw CheckError("Local test server did not start.")
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] _, _, _, _ in
            guard let self else {
                return
            }
            let response = self.responseData()
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
                self.listener?.cancel()
            })
        }
    }

    private func responseData() -> Data {
        let bodyData = Data(body.utf8)
        var lines = [
            "HTTP/1.1 200 OK",
            "content-length: \(bodyData.count)",
            "connection: close"
        ]
        for header in headers.sorted(by: { $0.key < $1.key }) {
            lines.append("\(header.key): \(header.value)")
        }
        lines.append("")
        lines.append(body)
        return Data(lines.joined(separator: "\r\n").utf8)
    }
}

struct CheckError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
