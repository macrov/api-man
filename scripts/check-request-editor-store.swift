import Foundation

@main
struct RequestEditorStoreCheck {
    static func main() throws {
        let databasePath = CommandLine.arguments[1]
        let store = SQLiteWorkspaceStore(database: try SQLiteDatabase(path: databasePath))
        let workspace = try store.loadWorkspace()

        guard let request = workspace.allRequests.first(where: { $0.id == "req_echo_json" }) else {
            fatalError("Expected req_echo_json to exist.")
        }
        guard let requestCase = request.cases.first(where: { $0.id == "case_echo_json_small" }) else {
            fatalError("Expected case_echo_json_small to exist.")
        }

        let originalRequest = RequestUpdateDraft(
            alias: request.alias,
            name: request.name,
            description: request.description,
            method: request.method,
            urlTemplate: request.urlTemplate,
            auth: request.auth,
            headers: request.headers,
            bodyMode: request.bodyMode,
            bodyTemplate: request.bodyTemplate,
            tags: request.tags,
            safetyLevel: request.safetyLevel,
            aiSummary: request.aiSummary
        )
        let originalCase = RequestCaseDraft(
            alias: requestCase.alias,
            name: requestCase.name,
            description: requestCase.description,
            variables: requestCase.variables,
            headerOverrides: requestCase.headerOverrides,
            bodyModeOverride: requestCase.bodyModeOverride,
            bodyOverride: requestCase.bodyOverride,
            expectedNotes: requestCase.expectedNotes,
            safetyOverride: requestCase.safetyOverride,
            isFavorite: requestCase.isFavorite,
            isLocked: requestCase.isLocked
        )

        defer {
            try? store.updateRequest(id: request.id, draft: originalRequest)
            try? store.updateCase(id: requestCase.id, draft: originalCase)
        }

        let editedRequest = RequestUpdateDraft(
            alias: request.alias,
            name: request.name,
            description: request.description,
            method: .put,
            urlTemplate: "{{echoHost}}/anything/orders/:orderId?source=editor",
            auth: RequestAuth(type: .apiKeyHeader, apiKeyHeader: "x-editor-token", apiKeyValue: "{{demoToken}}"),
            headers: [
                "accept": "application/json",
                "x-editor": "request"
            ],
            bodyMode: .json,
            bodyTemplate: "{\n  \"orderId\": \"{{orderId}}\",\n  \"editor\": true\n}",
            tags: request.tags,
            safetyLevel: request.safetyLevel,
            aiSummary: request.aiSummary
        )
        try store.updateRequest(id: request.id, draft: editedRequest)

        let editedCase = RequestCaseDraft(
            alias: requestCase.alias,
            name: requestCase.name,
            description: "Editor QA case description.",
            variables: [
                "orderId": "QA-1"
            ],
            headerOverrides: [
                "x-case": "editor"
            ],
            bodyModeOverride: .json,
            bodyOverride: "{\n  \"caseOverride\": true\n}",
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: false
        )
        try store.updateCase(id: requestCase.id, draft: editedCase)

        let updatedWorkspace = try store.loadWorkspace()
        guard let updatedRequest = updatedWorkspace.allRequests.first(where: { $0.id == request.id }) else {
            fatalError("Edited request did not reload.")
        }
        guard let updatedCase = updatedRequest.cases.first(where: { $0.id == requestCase.id }) else {
            fatalError("Edited case did not reload.")
        }

        guard updatedRequest.method == .put,
              updatedRequest.urlTemplate.contains(":orderId"),
              updatedRequest.headers["x-editor"] == "request",
              updatedRequest.bodyMode == .json,
              updatedRequest.bodyTemplate.contains("\"editor\": true"),
              updatedRequest.auth.type == .apiKeyHeader,
              updatedRequest.auth.apiKeyHeader == "x-editor-token" else {
            fatalError("Request edit fields did not persist atomically.")
        }

        guard updatedCase.description == "Editor QA case description.",
              updatedCase.variables["orderId"] == "QA-1",
              updatedCase.headerOverrides["x-case"] == "editor",
              updatedCase.bodyModeOverride == .json,
              updatedCase.bodyOverride.contains("caseOverride"),
              updatedCase.isLocked == false else {
            fatalError("Case edit fields and unlock state did not persist.")
        }

        print("Request editor store check passed.")
    }
}
