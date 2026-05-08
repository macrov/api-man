import Foundation

enum RequestRunState: Equatable {
    case idle
    case sending(ResolvedHTTPRequest)
    case succeeded(RequestRunResult)
    case history(RequestHistoryEntry)
    case failed(String)
}

struct RequestRunResult: Equatable {
    let plan: ResolvedHTTPRequest
    let statusCode: Int
    let durationMilliseconds: Int
    let responseHeaders: [String: String]
    let responseBody: String
    let responseSizeBytes: Int
}

@MainActor
final class RequestRunner: ObservableObject {
    @Published private(set) var state: RequestRunState = .idle

    func reset() {
        state = .idle
    }

    func showHistory(_ entry: RequestHistoryEntry) {
        state = .history(entry)
    }

    func send(request: APIRequest, requestCase: RequestCase, environment: APIEnvironment) async -> RequestHistoryDraft? {
        var currentPlan: ResolvedHTTPRequest?
        var startDate: Date?
        let historyCaseID = requestCase.id.hasPrefix("draft_") ? nil : requestCase.id

        do {
            let plan = try RequestResolver.resolve(
                request: request,
                requestCase: requestCase,
                environment: environment
            )
            currentPlan = plan

            state = .sending(plan)
            let start = Date()
            startDate = start
            let (data, response) = try await URLSession.shared.data(for: plan.urlRequest)
            let duration = Int(Date().timeIntervalSince(start) * 1000)
            let httpResponse = response as? HTTPURLResponse
            let body = displayBody(from: data)
            let headers = responseHeaders(from: httpResponse)
            let result = RequestRunResult(
                plan: plan,
                statusCode: httpResponse?.statusCode ?? 0,
                durationMilliseconds: duration,
                responseHeaders: headers,
                responseBody: body,
                responseSizeBytes: data.count
            )

            state = .succeeded(result)
            return RequestHistoryDraft(
                requestID: request.id,
                caseID: historyCaseID,
                environmentID: environment.id,
                method: request.method,
                url: plan.displayURL,
                caseAlias: requestCase.alias,
                caseName: requestCase.name,
                caseDescription: requestCase.description,
                caseVariables: requestCase.variables,
                caseHeaderOverrides: requestCase.headerOverrides,
                caseExpectedNotes: "",
                caseSafetyOverride: nil,
                requestHeaders: plan.displayHeaders,
                requestBody: plan.displayBody ?? "",
                statusCode: result.statusCode,
                durationMilliseconds: result.durationMilliseconds,
                responseHeaders: headers,
                responseBody: body,
                responseBodyPreview: historyPreview(from: body),
                responseSizeBytes: data.count,
                errorMessage: nil
            )
        } catch {
            let message = error.localizedDescription
            state = .failed(message)

            guard let currentPlan else {
                return nil
            }

            return RequestHistoryDraft(
                requestID: request.id,
                caseID: historyCaseID,
                environmentID: environment.id,
                method: request.method,
                url: currentPlan.displayURL,
                caseAlias: requestCase.alias,
                caseName: requestCase.name,
                caseDescription: requestCase.description,
                caseVariables: requestCase.variables,
                caseHeaderOverrides: requestCase.headerOverrides,
                caseExpectedNotes: "",
                caseSafetyOverride: nil,
                requestHeaders: currentPlan.displayHeaders,
                requestBody: currentPlan.displayBody ?? "",
                statusCode: nil,
                durationMilliseconds: startDate.map { Int(Date().timeIntervalSince($0) * 1000) },
                responseHeaders: [:],
                responseBody: "",
                responseBodyPreview: "",
                responseSizeBytes: nil,
                errorMessage: message
            )
        }
    }

    private func responseHeaders(from response: HTTPURLResponse?) -> [String: String] {
        guard let response else {
            return [:]
        }

        return response.allHeaderFields.reduce(into: [:]) { result, entry in
            result[String(describing: entry.key)] = String(describing: entry.value)
        }
    }

    private func displayBody(from data: Data) -> String {
        let displayData = data.count > 512 * 1024 ? data.prefix(512 * 1024) : data[...]

        if let jsonObject = try? JSONSerialization.jsonObject(with: Data(displayData)),
           let prettyData = try? JSONSerialization.data(
            withJSONObject: jsonObject,
            options: [.prettyPrinted, .sortedKeys]
           ) {
            return String(decoding: prettyData, as: UTF8.self)
        }

        if data.isEmpty {
            return ""
        }

        var body = String(decoding: displayData, as: UTF8.self)
        if data.count > displayData.count {
            body += "\n\n[Response truncated at 512 KB]"
        }
        return body
    }

    private func historyPreview(from body: String) -> String {
        let maxLength = 8_000
        if body.count <= maxLength {
            return body
        }

        return String(body.prefix(maxLength)) + "\n\n[History preview truncated]"
    }
}
