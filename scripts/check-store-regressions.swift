import Foundation

@main
struct StoreRegressionCheck {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            fputs("usage: check-store-regressions.swift <database-path>\n", stderr)
            exit(2)
        }

        let databasePath = CommandLine.arguments[1]
        setenv("API_MAN_DB_PATH", databasePath, 1)
        let store = try SQLiteWorkspaceStore.live()
        let workspace = try store.loadWorkspace()

        guard let echoRequest = workspace.allRequests.first(where: { $0.id == "req_echo_get" }) else {
            throw CheckError("Missing req_echo_get.")
        }

        let firstCase = RequestCaseDraft(
            alias: "imported",
            name: "Imported duplicate one",
            description: "Regression case one.",
            variables: ["caseName": "one"],
            headerOverrides: [:],
            bodyModeOverride: nil,
            bodyOverride: "",
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: false
        )
        let secondCase = RequestCaseDraft(
            alias: "imported",
            name: "Imported duplicate two",
            description: "Regression case two.",
            variables: ["caseName": "two"],
            headerOverrides: [:],
            bodyModeOverride: nil,
            bodyOverride: "",
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: false
        )

        let firstID = try store.createCase(firstCase, requestID: echoRequest.id)
        let secondID = try store.createCase(secondCase, requestID: echoRequest.id)
        try expect(firstID != secondID, "createCase should return different IDs.")

        let reloaded = try store.loadWorkspace()
        guard let updatedRequest = reloaded.allRequests.first(where: { $0.id == echoRequest.id }) else {
            throw CheckError("Missing updated request.")
        }

        let importedAliases = updatedRequest.cases
            .filter { $0.name.hasPrefix("Imported duplicate") }
            .map(\.alias)
            .sorted()
        try expect(importedAliases == ["imported", "imported-2"], "Duplicate case aliases should be normalized and made unique, got \(importedAliases).")

        guard let demoCollection = reloaded.collections.first(where: { $0.id == "col_user" }) else {
            throw CheckError("Missing Demo API collection.")
        }
        let parentFolderID = try store.createFolder(collectionID: demoCollection.id, parentFolderID: nil, name: "Regression Parent")
        let childFolderID = try store.createFolder(collectionID: demoCollection.id, parentFolderID: parentFolderID, name: "Regression Child")

        let requestDraft = RequestDraft(
            collectionID: demoCollection.id,
            folderID: childFolderID,
            alias: "regression.nested.request",
            name: "Regression nested request",
            description: "Created by store regression test.",
            method: .get,
            urlTemplate: "{{host}}/regression/:id",
            auth: .none,
            headers: ["accept": "application/json"],
            bodyMode: .none,
            bodyTemplate: "",
            tags: [],
            safetyLevel: .safeRead,
            aiSummary: "Store regression nested request.",
            initialCase: RequestCaseDraft(
                alias: "draft",
                name: "Draft",
                description: "Nested case.",
                variables: ["id": "1"],
                headerOverrides: [:],
                bodyModeOverride: nil,
                bodyOverride: "",
                expectedNotes: "",
                safetyOverride: nil,
                isFavorite: false,
                isLocked: false
            )
        )
        let nestedRequestID = try store.createRequest(requestDraft)
        let nestedWorkspace = try store.loadWorkspace()
        guard let nestedRequest = nestedWorkspace.allRequests.first(where: { $0.id == nestedRequestID }) else {
            throw CheckError("Nested request was not persisted.")
        }
        try expect(nestedRequest.folderID == childFolderID, "Nested request should keep its child folder ID.")

        try store.deleteFolder(id: parentFolderID)
        let afterDelete = try store.loadWorkspace()
        guard let hoistedRequest = afterDelete.allRequests.first(where: { $0.id == nestedRequestID }) else {
            throw CheckError("Deleting a folder should not delete contained requests.")
        }
        try expect(hoistedRequest.folderID == nil, "Deleting a folder should move contained requests to the collection root.")

        try expectFutureSchemaIsRejected(databasePath: databasePath + ".future")

        print("Store regression checks passed.")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw CheckError(message)
        }
    }

    private static func expectFutureSchemaIsRejected(databasePath: String) throws {
        try? FileManager.default.removeItem(atPath: databasePath)
        let database = try SQLiteDatabase(path: databasePath)
        try database.execute("""
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        INSERT OR REPLACE INTO app_settings (key, value, updated_at)
        VALUES ('schema_version', '999', datetime('now'));
        """)

        let store = SQLiteWorkspaceStore(database: database)
        do {
            try store.migrate()
        } catch WorkspaceStoreError.unsupportedSchemaVersion(let current, let supported) {
            try expect(current == 999, "Future schema check should report schema 999, got \(current).")
            try expect(supported == SQLiteWorkspaceStore.currentSchemaVersion, "Future schema check should report the current supported version.")
            return
        }

        throw CheckError("Future APIMan schema versions should be rejected by the native store.")
    }
}

struct CheckError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
