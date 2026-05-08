import Foundation

@main
struct HistoryStoreCheck {
    static func main() throws {
        let databasePath = CommandLine.arguments[1]
        let store = SQLiteWorkspaceStore(database: try SQLiteDatabase(path: databasePath))
        let workspace = try store.loadWorkspace()

        guard let request = workspace.allRequests.first(where: { $0.name == "Get demo user" }),
              let requestCase = request.cases.first else {
            fatalError("Expected Get demo user request and case to exist.")
        }

        let firstID = try store.recordHistory(historyDraft(
            request: request,
            requestCase: requestCase,
            statusCode: 209,
            responseBody: "{\n  \"historyCheck\": 1\n}"
        ))
        let secondID = try store.recordHistory(historyDraft(
            request: request,
            requestCase: requestCase,
            statusCode: 210,
            responseBody: "{\n  \"historyCheck\": 2\n}"
        ))

        var history = try store.loadHistory(requestID: request.id, caseID: nil, limit: 20)
        guard history.contains(where: { $0.id == firstID }),
              history.contains(where: { $0.id == secondID }) else {
            fatalError("Recorded history entries did not load.")
        }

        guard let second = history.first(where: { $0.id == secondID }),
              second.responseBody.contains("\"historyCheck\": 2"),
              second.responseHeaders["content-type"] == "application/json",
              second.requestHeaders["accept"] == "application/json",
              second.requestBody.contains("\"case\": \"\(requestCase.name)\"") else {
            fatalError("History details should preserve request and response body/headers.")
        }

        try store.deleteHistory(id: firstID)
        history = try store.loadHistory(requestID: request.id, caseID: nil, limit: 20)
        guard !history.contains(where: { $0.id == firstID }),
              history.contains(where: { $0.id == secondID }) else {
            fatalError("Deleting one history entry should not delete others.")
        }

        try store.clearHistory(requestID: request.id, caseID: nil)
        history = try store.loadHistory(requestID: request.id, caseID: nil, limit: 20)
        guard history.isEmpty else {
            fatalError("Clearing request history should remove all visible entries for that request.")
        }

        print("History store check passed.")
    }

    private static func historyDraft(
        request: APIRequest,
        requestCase: RequestCase,
        statusCode: Int,
        responseBody: String
    ) -> RequestHistoryDraft {
        RequestHistoryDraft(
            requestID: request.id,
            caseID: requestCase.id,
            environmentID: "env_test",
            method: request.method,
            url: "https://example.test/history-check",
            caseAlias: requestCase.alias,
            caseName: requestCase.name,
            caseDescription: requestCase.description,
            caseVariables: requestCase.variables,
            caseHeaderOverrides: requestCase.headerOverrides,
            caseExpectedNotes: "",
            caseSafetyOverride: nil,
            requestHeaders: ["accept": "application/json"],
            requestBody: "{\n  \"case\": \"\(requestCase.name)\"\n}",
            statusCode: statusCode,
            durationMilliseconds: 12,
            responseHeaders: ["content-type": "application/json"],
            responseBody: responseBody,
            responseBodyPreview: responseBody,
            responseSizeBytes: responseBody.utf8.count,
            errorMessage: nil
        )
    }
}
