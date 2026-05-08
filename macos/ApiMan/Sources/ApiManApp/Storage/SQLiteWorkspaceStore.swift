import Foundation
import Security

enum WorkspaceStoreError: Error, CustomStringConvertible {
    case workspaceMissing
    case collectionMissing
    case folderMissing
    case requestMissing
    case caseMissing
    case environmentMissing
    case lastEnvironmentCannotBeDeleted
    case lastCollectionCannotBeDeleted
    case lastCaseCannotBeDeleted
    case keychain(String)
    case missingColumn(String)
    case invalidMethod(String)
    case invalidSafetyLevel(String)
    case invalidBodyMode(String)
    case invalidJSON(String)
    case unsupportedSchemaVersion(current: Int, supported: Int)

    var description: String {
        switch self {
        case .workspaceMissing:
            return "Workspace is missing."
        case .collectionMissing:
            return "Collection is missing."
        case .folderMissing:
            return "Folder is missing."
        case .requestMissing:
            return "Request is missing."
        case .caseMissing:
            return "Case is missing."
        case .environmentMissing:
            return "Environment is missing."
        case .lastEnvironmentCannotBeDeleted:
            return "A workspace must keep at least one environment."
        case .lastCollectionCannotBeDeleted:
            return "A workspace must keep at least one collection."
        case .lastCaseCannotBeDeleted:
            return "A request must keep at least one case."
        case .keychain(let message):
            return "Keychain error: \(message)"
        case .missingColumn(let column):
            return "Missing SQLite column: \(column)"
        case .invalidMethod(let method):
            return "Invalid HTTP method: \(method)"
        case .invalidSafetyLevel(let level):
            return "Invalid safety level: \(level)"
        case .invalidBodyMode(let mode):
            return "Invalid body mode: \(mode)"
        case .invalidJSON(let column):
            return "Invalid JSON in column: \(column)"
        case .unsupportedSchemaVersion(let current, let supported):
            return "This APIMan database uses schema \(current), but this app supports schema \(supported). Upgrade APIMan before opening this workspace."
        }
    }
}

final class SQLiteWorkspaceStore {
    static let currentSchemaVersion = 1

    private let database: SQLiteDatabase
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(database: SQLiteDatabase) {
        self.database = database
    }

    static func live() throws -> SQLiteWorkspaceStore {
        let fileManager = FileManager.default
        let databasePath: String

        if let overridePath = ProcessInfo.processInfo.environment["API_MAN_DB_PATH"], !overridePath.isEmpty {
            databasePath = (overridePath as NSString).expandingTildeInPath
            try fileManager.createDirectory(
                at: URL(fileURLWithPath: databasePath).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } else {
            let supportURL = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let appURL = supportURL.appending(path: "ApiMan", directoryHint: .isDirectory)
            try fileManager.createDirectory(at: appURL, withIntermediateDirectories: true)
            databasePath = appURL.appending(path: "apiman.sqlite").path
        }

        let database = try SQLiteDatabase(path: databasePath)
        let store = SQLiteWorkspaceStore(database: database)
        try store.migrate()
        try store.seedIfNeeded()
        try store.updateSeededDemoExamplesIfNeeded()
        return store
    }

    func migrate() throws {
        try ensureAppSettingsTable()
        try ensureSchemaCompatible()

        try database.execute("""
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

        CREATE TABLE IF NOT EXISTS request_folders (
          id TEXT PRIMARY KEY,
          collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
          parent_folder_id TEXT REFERENCES request_folders(id) ON DELETE CASCADE,
          name TEXT NOT NULL,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS requests (
          id TEXT PRIMARY KEY,
          collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
          folder_id TEXT REFERENCES request_folders(id) ON DELETE SET NULL,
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
          case_alias TEXT,
          case_name TEXT,
          case_description TEXT NOT NULL DEFAULT '',
          case_variables_json TEXT NOT NULL DEFAULT '{}',
          case_header_overrides_json TEXT NOT NULL DEFAULT '{}',
          case_expected_notes TEXT NOT NULL DEFAULT '',
          case_safety_override TEXT,
          request_headers_json TEXT NOT NULL DEFAULT '{}',
          request_body_text TEXT NOT NULL DEFAULT '',
          status_code INTEGER,
          duration_ms INTEGER,
          response_headers_json TEXT NOT NULL DEFAULT '{}',
          response_body_text TEXT NOT NULL DEFAULT '',
          response_body_preview TEXT NOT NULL DEFAULT '',
          response_size_bytes INTEGER,
          error_message TEXT,
          redaction_report_json TEXT NOT NULL DEFAULT '{}',
          created_at TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_collections_workspace_id ON collections(workspace_id);
        CREATE INDEX IF NOT EXISTS idx_request_folders_collection_id ON request_folders(collection_id);
        CREATE INDEX IF NOT EXISTS idx_request_folders_parent_id ON request_folders(parent_folder_id);
        CREATE INDEX IF NOT EXISTS idx_requests_collection_id ON requests(collection_id);
        CREATE INDEX IF NOT EXISTS idx_request_cases_request_id ON request_cases(request_id);
        CREATE INDEX IF NOT EXISTS idx_environments_workspace_id ON environments(workspace_id);
        CREATE INDEX IF NOT EXISTS idx_history_request_case_created_at
          ON request_history(request_id, case_id, created_at DESC);
        """)

        try addColumnIfMissing(
            table: "request_cases",
            column: "is_locked",
            definition: "INTEGER NOT NULL DEFAULT 0"
        )
        try addColumnIfMissing(table: "requests", column: "folder_id", definition: "TEXT REFERENCES request_folders(id) ON DELETE SET NULL")
        try database.execute("CREATE INDEX IF NOT EXISTS idx_requests_folder_id ON requests(folder_id);")
        try addColumnIfMissing(table: "requests", column: "auth_json", definition: "TEXT NOT NULL DEFAULT '{\"type\":\"none\"}'")
        try addColumnIfMissing(table: "requests", column: "body_mode", definition: "TEXT NOT NULL DEFAULT 'none'")
        try addColumnIfMissing(table: "requests", column: "body_template", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "request_cases", column: "body_mode_override", definition: "TEXT")
        try addColumnIfMissing(table: "request_cases", column: "body_override", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "request_history", column: "case_alias", definition: "TEXT")
        try addColumnIfMissing(table: "request_history", column: "case_name", definition: "TEXT")
        try addColumnIfMissing(table: "request_history", column: "case_description", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "request_history", column: "case_variables_json", definition: "TEXT NOT NULL DEFAULT '{}'")
        try addColumnIfMissing(table: "request_history", column: "case_header_overrides_json", definition: "TEXT NOT NULL DEFAULT '{}'")
        try addColumnIfMissing(table: "request_history", column: "case_expected_notes", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "request_history", column: "case_safety_override", definition: "TEXT")
        try addColumnIfMissing(table: "request_history", column: "request_headers_json", definition: "TEXT NOT NULL DEFAULT '{}'")
        try addColumnIfMissing(table: "request_history", column: "request_body_text", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "request_history", column: "response_headers_json", definition: "TEXT NOT NULL DEFAULT '{}'")
        try addColumnIfMissing(table: "request_history", column: "response_body_text", definition: "TEXT NOT NULL DEFAULT ''")
        try addColumnIfMissing(table: "environments", column: "is_default", definition: "INTEGER NOT NULL DEFAULT 0")
        try ensureDefaultEnvironmentExists()
        try writeAppSetting(key: "schema_version", value: "\(Self.currentSchemaVersion)")
        try writeAppSetting(key: "schema_owner", value: "api-man")
    }

    func seedIfNeeded() throws {
        let count = try database.query("SELECT COUNT(*) AS count FROM workspaces;")
            .first?["count"]?.integerValue ?? 0

        guard count == 0 else {
            return
        }

        try database.transaction {
            try insert(workspace: SampleWorkspace.local)
        }
    }

    func updateSeededDemoExamplesIfNeeded() throws {
        let now = ISO8601DateFormatter().string(from: Date())

        try database.transaction {
            try database.run("""
            UPDATE collections
            SET description = ?, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("Runnable public demo requests backed by JSONPlaceholder."),
                .text(now),
                .text("col_user")
            ])

            try database.run("""
            UPDATE requests
            SET alias = ?, name = ?, description = ?, method = ?, url_template = ?,
                headers_json = ?, tags_json = ?, safety_level = ?, ai_summary = ?, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("demo.getUser"),
                .text("Get demo user"),
                .text("Fetch a public JSONPlaceholder user by ID."),
                .text(HTTPMethod.get.rawValue),
                .text("{{host}}/users/:userId"),
                .text(try jsonString(["accept": "application/json"])),
                .text(try jsonString(["demo", "user"])),
                .text(SafetyLevel.safeRead.rawValue),
                .text("Runnable demo request for inspecting a public user JSON payload."),
                .text(now),
                .text("req_user_profile")
            ])

            try database.run("""
            UPDATE requests
            SET alias = ?, name = ?, description = ?, method = ?, url_template = ?,
                headers_json = ?, tags_json = ?, safety_level = ?, ai_summary = ?, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("demo.getPost"),
                .text("Get demo post"),
                .text("Fetch a public JSONPlaceholder post by ID."),
                .text(HTTPMethod.get.rawValue),
                .text("{{host}}/posts/:postId"),
                .text(try jsonString(["accept": "application/json"])),
                .text(try jsonString(["demo", "post"])),
                .text(SafetyLevel.safeRead.rawValue),
                .text("Runnable demo request for inspecting a public post JSON payload."),
                .text(now),
                .text("req_user_freeze")
            ])

            try database.run("""
            UPDATE request_cases
            SET alias = ?, name = ?, description = ?, variables_json = ?,
                header_overrides_json = ?, expected_notes = ?, safety_override = NULL,
                is_default = 1, is_favorite = 0, is_locked = 1, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("leanne"),
                .text("Leanne Graham"),
                .text("Fetch JSONPlaceholder user 1."),
                .text(try jsonString(["userId": "1"])),
                .text(try jsonString([String: String]())),
                .text(""),
                .text(now),
                .text("case_user_normal")
            ])

            try database.run("""
            UPDATE request_cases
            SET alias = ?, name = ?, description = ?, variables_json = ?,
                header_overrides_json = ?, expected_notes = ?, safety_override = NULL,
                is_default = 0, is_favorite = 0, is_locked = 1, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("clementine"),
                .text("Clementine Bauch"),
                .text("Fetch JSONPlaceholder user 3."),
                .text(try jsonString(["userId": "3"])),
                .text(try jsonString([String: String]())),
                .text(""),
                .text(now),
                .text("case_user_frozen")
            ])

            try database.run("""
            UPDATE request_cases
            SET alias = ?, name = ?, description = ?, variables_json = ?,
                header_overrides_json = ?, expected_notes = ?, safety_override = NULL,
                is_default = 1, is_favorite = 0, is_locked = 1, updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text("first"),
                .text("First post"),
                .text("Fetch JSONPlaceholder post 1."),
                .text(try jsonString(["postId": "1"])),
                .text(try jsonString([String: String]())),
                .text(""),
                .text(now),
                .text("case_freeze_test_user")
            ])

            let secondPostExists = try database.query("""
            SELECT id
            FROM request_cases
            WHERE id = ?
            LIMIT 1;
            """, bindings: [.text("case_post_second")]).first != nil

            if !secondPostExists {
                try database.run("""
                INSERT INTO request_cases (
                  id, request_id, alias, name, description, variables_json,
                  header_overrides_json, expected_notes, safety_override,
                  is_default, is_favorite, is_locked, sort_order, created_at, updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, 0, 0, 1, 1, ?, ?);
                """, bindings: [
                    .text("case_post_second"),
                    .text("req_user_freeze"),
                    .text("second"),
                    .text("Second post"),
                    .text("Fetch JSONPlaceholder post 2."),
                    .text(try jsonString(["postId": "2"])),
                    .text(try jsonString([String: String]())),
                    .text(""),
                    .text(now),
                    .text(now)
                ])
            }

            try seedEchoDemoExamplesIfNeeded(now: now)
            try seedDefaultFoldersIfNeeded(now: now)

            try ensureDefaultEnvironmentExists()
        }
    }

    private func seedEchoDemoExamplesIfNeeded(now: String) throws {
        guard let echoCollection = SampleWorkspace.local.collections.first(where: { $0.id == "col_http_echo" }) else {
            return
        }

        let collectionExists = try database.query("""
        SELECT id
        FROM collections
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(echoCollection.id)]).first != nil

        if !collectionExists {
            try database.run("""
            INSERT INTO collections (
              id, workspace_id, name, description, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, 1, ?, ?);
            """, bindings: [
                .text(echoCollection.id),
                .text(SampleWorkspace.local.id),
                .text(echoCollection.name),
                .text(echoCollection.description),
                .text(now),
                .text(now)
            ])
        }

        for (requestIndex, request) in echoCollection.requests.enumerated() {
            let requestExists = try database.query("""
            SELECT id
            FROM requests
            WHERE id = ?
            LIMIT 1;
            """, bindings: [.text(request.id)]).first != nil

            if requestExists {
                try database.run("""
                UPDATE requests
                SET name = ?, description = ?, method = ?, url_template = ?,
                    auth_json = ?, headers_json = ?, body_mode = ?, body_template = ?,
                    tags_json = ?, safety_level = ?, ai_summary = ?, sort_order = ?, updated_at = ?
                WHERE id = ?;
                """, bindings: [
                    .text(request.name),
                    .text(request.description),
                    .text(request.method.rawValue),
                    .text(request.urlTemplate),
                    .text(try jsonString(request.auth)),
                    .text(try jsonString(request.headers)),
                    .text(request.bodyMode.rawValue),
                    .text(request.bodyTemplate),
                    .text(try jsonString(request.tags)),
                    .text(request.safetyLevel.rawValue),
                    .text(request.aiSummary),
                    .integer(Int64(requestIndex)),
                    .text(now),
                    .text(request.id)
                ])
            } else {
                try insert(
                    request: request,
                    collectionID: echoCollection.id,
                    folderID: nil,
                    sortOrder: requestIndex,
                    now: now
                )
            }
        }
    }

    private func seedDefaultFoldersIfNeeded(now: String) throws {
        try upsertFolder(id: "folder_user", collectionID: "col_user", parentFolderID: nil, name: "User", sortOrder: 0, now: now)
        try upsertFolder(id: "folder_post", collectionID: "col_user", parentFolderID: nil, name: "Post", sortOrder: 1, now: now)
        try upsertFolder(id: "folder_http_echo", collectionID: "col_http_echo", parentFolderID: nil, name: "Echo", sortOrder: 0, now: now)

        try assignRequest("req_user_profile", toFolder: "folder_user", now: now)
        try assignRequest("req_user_freeze", toFolder: "folder_post", now: now)
        try assignRequest("req_echo_get", toFolder: "folder_http_echo", now: now)
        try assignRequest("req_echo_json", toFolder: "folder_http_echo", now: now)
        try assignRequest("req_echo_bearer", toFolder: "folder_http_echo", now: now)
    }

    private func upsertFolder(
        id folderID: String,
        collectionID: String,
        parentFolderID: String?,
        name: String,
        sortOrder: Int,
        now: String
    ) throws {
        let exists = try database.query("""
        SELECT id
        FROM request_folders
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(folderID)]).first != nil

        if exists {
            try database.run("""
            UPDATE request_folders
            SET collection_id = ?,
                parent_folder_id = ?,
                sort_order = ?,
                updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text(collectionID),
                parentFolderID.map { .text($0) } ?? .null,
                .integer(Int64(sortOrder)),
                .text(now),
                .text(folderID)
            ])
        } else {
            try database.run("""
            INSERT INTO request_folders (
              id, collection_id, parent_folder_id, name, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """, bindings: [
                .text(folderID),
                .text(collectionID),
                parentFolderID.map { .text($0) } ?? .null,
                .text(name),
                .integer(Int64(sortOrder)),
                .text(now),
                .text(now)
            ])
        }
    }

    private func assignRequest(_ requestID: String, toFolder folderID: String, now: String) throws {
        try database.run("""
        UPDATE requests
        SET folder_id = ?,
            updated_at = ?
        WHERE id = ?;
        """, bindings: [
            .text(folderID),
            .text(now),
            .text(requestID)
        ])
    }

    func loadWorkspace() throws -> Workspace {
        guard let workspaceRow = try database.query("""
        SELECT id, name
        FROM workspaces
        ORDER BY created_at
        LIMIT 1;
        """).first else {
            throw WorkspaceStoreError.workspaceMissing
        }

        let workspaceID = try text(workspaceRow, "id")
        let collections = try loadCollections(workspaceID: workspaceID)
        let environments = try loadEnvironments(workspaceID: workspaceID)

        return Workspace(
            id: workspaceID,
            name: try text(workspaceRow, "name"),
            collections: collections,
            environments: environments
        )
    }

    func createRequest(_ draft: RequestDraft) throws -> String {
        let collectionExists = try database.query("""
        SELECT id
        FROM collections
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(draft.collectionID)]).first != nil

        guard collectionExists else {
            throw WorkspaceStoreError.collectionMissing
        }

        try validateFolder(draft.folderID, belongsTo: draft.collectionID)

        let now = ISO8601DateFormatter().string(from: Date())
        let requestID = "req_\(UUID().uuidString.lowercased())"
        let sortOrder = try nextRequestSortOrder(collectionID: draft.collectionID, folderID: draft.folderID)

        try database.transaction {
            try database.run("""
            INSERT INTO requests (
              id, collection_id, folder_id, alias, name, description, method, url_template,
              auth_json, headers_json, body_mode, body_template,
              tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, bindings: [
                .text(requestID),
                .text(draft.collectionID),
                draft.folderID.map { .text($0) } ?? .null,
                .text(draft.alias),
                .text(draft.name),
                .text(draft.description),
                .text(draft.method.rawValue),
                .text(draft.urlTemplate),
                .text(try jsonString(draft.auth)),
                .text(try jsonString(draft.headers)),
                .text(draft.bodyMode.rawValue),
                .text(draft.bodyTemplate),
                .text(try jsonString(draft.tags)),
                .text(draft.safetyLevel.rawValue),
                .text(draft.aiSummary),
                .integer(sortOrder),
                .text(now),
                .text(now)
            ])

            try createCase(
                draft.initialCase,
                requestID: requestID,
                isDefault: true,
                now: now
            )
        }

        return requestID
    }

    func createFolder(collectionID: String, parentFolderID: String?, name: String) throws -> String {
        let collectionExists = try database.query("""
        SELECT id
        FROM collections
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(collectionID)]).first != nil

        guard collectionExists else {
            throw WorkspaceStoreError.collectionMissing
        }

        try validateFolder(parentFolderID, belongsTo: collectionID)

        let folderID = "folder_\(UUID().uuidString.lowercased())"
        let now = ISO8601DateFormatter().string(from: Date())
        let sortOrder = try nextFolderSortOrder(collectionID: collectionID, parentFolderID: parentFolderID)

        try database.run("""
        INSERT INTO request_folders (
          id, collection_id, parent_folder_id, name, sort_order, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(folderID),
            .text(collectionID),
            parentFolderID.map { .text($0) } ?? .null,
            .text(name),
            .integer(sortOrder),
            .text(now),
            .text(now)
        ])

        return folderID
    }

    func updateCollectionName(id collectionID: String, name: String) throws {
        let collectionExists = try database.query("""
        SELECT id
        FROM collections
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(collectionID)]).first != nil

        guard collectionExists else {
            throw WorkspaceStoreError.collectionMissing
        }

        try database.run("""
        UPDATE collections
        SET name = ?,
            updated_at = ?
        WHERE id = ?;
        """, bindings: [
            .text(name),
            .text(ISO8601DateFormatter().string(from: Date())),
            .text(collectionID)
        ])
    }

    func deleteCollection(id collectionID: String) throws {
        let collectionCount = try database.query("""
        SELECT COUNT(*) AS count
        FROM collections;
        """).first?["count"]?.integerValue ?? 0

        guard collectionCount > 1 else {
            throw WorkspaceStoreError.lastCollectionCannotBeDeleted
        }

        let collectionExists = try database.query("""
        SELECT id
        FROM collections
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(collectionID)]).first != nil

        guard collectionExists else {
            throw WorkspaceStoreError.collectionMissing
        }

        try database.run("DELETE FROM collections WHERE id = ?;", bindings: [.text(collectionID)])
    }

    func updateFolderName(id folderID: String, name: String) throws {
        let folderExists = try database.query("""
        SELECT id
        FROM request_folders
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(folderID)]).first != nil

        guard folderExists else {
            throw WorkspaceStoreError.folderMissing
        }

        try database.run("""
        UPDATE request_folders
        SET name = ?,
            updated_at = ?
        WHERE id = ?;
        """, bindings: [
            .text(name),
            .text(ISO8601DateFormatter().string(from: Date())),
            .text(folderID)
        ])
    }

    func deleteFolder(id folderID: String) throws {
        let folderExists = try database.query("""
        SELECT id
        FROM request_folders
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(folderID)]).first != nil

        guard folderExists else {
            throw WorkspaceStoreError.folderMissing
        }

        let folderIDs = try descendantFolderIDs(including: folderID)
        let now = ISO8601DateFormatter().string(from: Date())

        try database.transaction {
            for id in folderIDs {
                try database.run("""
                UPDATE requests
                SET folder_id = NULL,
                    updated_at = ?
                WHERE folder_id = ?;
                """, bindings: [
                    .text(now),
                    .text(id)
                ])
            }

            try database.run("DELETE FROM request_folders WHERE id = ?;", bindings: [.text(folderID)])
        }
    }

    func createCase(_ draft: RequestCaseDraft, requestID: String) throws -> String {
        let requestExists = try database.query("""
        SELECT id
        FROM requests
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(requestID)]).first != nil

        guard requestExists else {
            throw WorkspaceStoreError.requestMissing
        }

        return try createCase(
            draft,
            requestID: requestID,
            isDefault: false,
            now: ISO8601DateFormatter().string(from: Date())
        )
    }

    func updateRequest(id requestID: String, draft: RequestUpdateDraft) throws {
        let requestExists = try database.query("""
        SELECT id
        FROM requests
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(requestID)]).first != nil

        guard requestExists else {
            throw WorkspaceStoreError.requestMissing
        }

        let now = ISO8601DateFormatter().string(from: Date())

        try database.run("""
        UPDATE requests
        SET alias = ?,
            name = ?,
            description = ?,
            method = ?,
            url_template = ?,
            auth_json = ?,
            headers_json = ?,
            body_mode = ?,
            body_template = ?,
            tags_json = ?,
            safety_level = ?,
            ai_summary = ?,
            updated_at = ?
        WHERE id = ?;
        """, bindings: [
            .text(draft.alias),
            .text(draft.name),
            .text(draft.description),
            .text(draft.method.rawValue),
            .text(draft.urlTemplate),
            .text(try jsonString(draft.auth)),
            .text(try jsonString(draft.headers)),
            .text(draft.bodyMode.rawValue),
            .text(draft.bodyTemplate),
            .text(try jsonString(draft.tags)),
            .text(draft.safetyLevel.rawValue),
            .text(draft.aiSummary),
            .text(now),
            .text(requestID)
        ])
    }

    func updateCase(id caseID: String, draft: RequestCaseDraft) throws {
        let caseExists = try database.query("""
        SELECT id
        FROM request_cases
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(caseID)]).first != nil

        guard caseExists else {
            throw WorkspaceStoreError.caseMissing
        }

        let now = ISO8601DateFormatter().string(from: Date())

        try database.run("""
        UPDATE request_cases
        SET alias = ?,
            name = ?,
            description = ?,
            variables_json = ?,
            header_overrides_json = ?,
            body_mode_override = ?,
            body_override = ?,
            expected_notes = ?,
            safety_override = ?,
            is_favorite = ?,
            is_locked = ?,
            updated_at = ?
        WHERE id = ?;
        """, bindings: [
            .text(draft.alias),
            .text(draft.name),
            .text(draft.description),
            .text(try jsonString(draft.variables)),
            .text(try jsonString(draft.headerOverrides)),
            draft.bodyModeOverride.map { .text($0.rawValue) } ?? .null,
            .text(draft.bodyOverride),
            .text(draft.expectedNotes),
            draft.safetyOverride.map { .text($0.rawValue) } ?? .null,
            .integer(draft.isFavorite ? 1 : 0),
            .integer(draft.isLocked ? 1 : 0),
            .text(now),
            .text(caseID)
        ])
    }

    func createEnvironment(name rawName: String) throws -> String {
        let trimmedName = trimmed(rawName)
        let name = trimmedName.isEmpty ? "New Environment" : trimmedName
        let workspaceID = try defaultWorkspaceID()
        let environmentID = "env_\(UUID().uuidString.lowercased())"
        let slug = try uniqueEnvironmentSlug(for: name, workspaceID: workspaceID)
        let sortOrder = try nextSortOrder(table: "environments", parentColumn: "workspace_id", parentID: workspaceID)
        let now = ISO8601DateFormatter().string(from: Date())
        let shouldBeDefault = try environmentCount(workspaceID: workspaceID) == 0

        try database.run("""
        INSERT INTO environments (
          id, workspace_id, slug, name, safety_zone, variables_json, is_default,
          sort_order, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(environmentID),
            .text(workspaceID),
            .text(slug),
            .text(name),
            .text("non-prod"),
            .text(try jsonString([String: String]())),
            .integer(shouldBeDefault ? 1 : 0),
            .integer(sortOrder),
            .text(now),
            .text(now)
        ])

        return environmentID
    }

    func updateEnvironment(id environmentID: String, variables: [String: String]) throws {
        let row = try environmentRow(id: environmentID)
        let draft = EnvironmentUpdateDraft(
            name: try text(row, "name"),
            slug: try text(row, "slug"),
            variables: variables
                .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
                .map { EnvironmentVariableDraft(key: $0.key, value: $0.value, isSecret: false) },
            isDefault: bool(row, "is_default")
        )
        try updateEnvironment(id: environmentID, draft: draft)
    }

    func updateEnvironment(id environmentID: String, draft: EnvironmentUpdateDraft) throws {
        let row = try environmentRow(id: environmentID)
        let workspaceID = try text(row, "workspace_id")
        let existingRawVariables = try json([String: String].self, row, "variables_json")
        let draftName = trimmed(draft.name)
        let draftSlug = trimmed(draft.slug)
        let name = draftName.isEmpty ? "Untitled Environment" : draftName
        let slug = try uniqueEnvironmentSlug(
            for: draftSlug.isEmpty ? name : draftSlug,
            workspaceID: workspaceID,
            excluding: environmentID
        )
        let storedVariables = try storedEnvironmentVariables(
            from: draft.variables,
            environmentID: environmentID,
            existingRawVariables: existingRawVariables
        )
        let now = ISO8601DateFormatter().string(from: Date())

        try database.transaction {
            if draft.isDefault {
                try database.run("""
                UPDATE environments
                SET is_default = 0,
                    updated_at = ?
                WHERE workspace_id = ?;
                """, bindings: [.text(now), .text(workspaceID)])
            }

            try database.run("""
            UPDATE environments
            SET slug = ?,
                name = ?,
                variables_json = ?,
                is_default = ?,
                updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text(slug),
                .text(name),
                .text(try jsonString(storedVariables)),
                .integer(draft.isDefault ? 1 : 0),
                .text(now),
                .text(environmentID)
            ])

            if !draft.isDefault {
                try ensureDefaultEnvironmentExists()
            }
        }

        deleteUnusedSecrets(previous: existingRawVariables, current: storedVariables)
    }

    func deleteEnvironment(id environmentID: String) throws {
        let row = try environmentRow(id: environmentID)
        let workspaceID = try text(row, "workspace_id")
        let environmentCount = try environmentCount(workspaceID: workspaceID)

        guard environmentCount > 1 else {
            throw WorkspaceStoreError.lastEnvironmentCannotBeDeleted
        }

        let rawVariables = try json([String: String].self, row, "variables_json")

        try database.transaction {
            try database.run("DELETE FROM environments WHERE id = ?;", bindings: [.text(environmentID)])
            try ensureDefaultEnvironmentExists()
        }

        deleteEnvironmentSecrets(rawVariables)
    }

    func setDefaultEnvironment(id environmentID: String) throws {
        let row = try environmentRow(id: environmentID)
        let workspaceID = try text(row, "workspace_id")
        let now = ISO8601DateFormatter().string(from: Date())

        try database.transaction {
            try database.run("""
            UPDATE environments
            SET is_default = 0,
                updated_at = ?
            WHERE workspace_id = ?;
            """, bindings: [.text(now), .text(workspaceID)])

            try database.run("""
            UPDATE environments
            SET is_default = 1,
                updated_at = ?
            WHERE id = ?;
            """, bindings: [.text(now), .text(environmentID)])
        }
    }

    func deleteCase(id caseID: String) throws {
        guard let row = try database.query("""
        SELECT request_id, is_default
        FROM request_cases
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(caseID)]).first else {
            throw WorkspaceStoreError.caseMissing
        }

        let requestID = try text(row, "request_id")
        let isDefault = bool(row, "is_default")
        let caseCount = try database.query("""
        SELECT COUNT(*) AS count
        FROM request_cases
        WHERE request_id = ?;
        """, bindings: [.text(requestID)]).first?["count"]?.integerValue ?? 0

        guard caseCount > 1 else {
            throw WorkspaceStoreError.lastCaseCannotBeDeleted
        }

        let now = ISO8601DateFormatter().string(from: Date())
        try database.transaction {
            try database.run("""
            DELETE FROM request_cases
            WHERE id = ?;
            """, bindings: [.text(caseID)])

            if isDefault {
                try database.run("""
                UPDATE request_cases
                SET is_default = 1,
                    updated_at = ?
                WHERE id = (
                    SELECT id
                    FROM request_cases
                    WHERE request_id = ?
                    ORDER BY sort_order ASC, created_at ASC
                    LIMIT 1
                );
                """, bindings: [
                    .text(now),
                    .text(requestID)
                ])
            }

            try database.run("""
            UPDATE requests
            SET updated_at = ?
            WHERE id = ?;
            """, bindings: [
                .text(now),
                .text(requestID)
            ])
        }
    }

    func recordHistory(_ draft: RequestHistoryDraft) throws -> String {
        let historyID = "hist_\(UUID().uuidString.lowercased())"
        let createdAt = ISO8601DateFormatter().string(from: Date())
        let redactedBody = redactSensitiveText(draft.responseBody)
        let redactedPreview = redactSensitiveText(draft.responseBodyPreview)
        let redactionReport: [String: Int] = [
            "patternsApplied": redactedBody == draft.responseBody && redactedPreview == draft.responseBodyPreview ? 0 : 1
        ]

        try database.run("""
        INSERT INTO request_history (
          id, request_id, case_id, environment_id, method, url, status_code,
          duration_ms, request_headers_json, request_body_text,
          response_headers_json, response_body_text, response_body_preview,
          response_size_bytes, error_message, redaction_report_json,
          case_alias, case_name, case_description, case_variables_json,
          case_header_overrides_json, case_expected_notes, case_safety_override,
          created_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(historyID),
            .text(draft.requestID),
            draft.caseID.map { .text($0) } ?? .null,
            draft.environmentID.map { .text($0) } ?? .null,
            .text(draft.method.rawValue),
            .text(draft.url),
            draft.statusCode.map { .integer(Int64($0)) } ?? .null,
            draft.durationMilliseconds.map { .integer(Int64($0)) } ?? .null,
            .text(try jsonString(redactHeaders(draft.requestHeaders))),
            .text(redactSensitiveText(draft.requestBody)),
            .text(try jsonString(redactHeaders(draft.responseHeaders))),
            .text(redactedBody),
            .text(redactedPreview),
            draft.responseSizeBytes.map { .integer(Int64($0)) } ?? .null,
            draft.errorMessage.map { .text($0) } ?? .null,
            .text(try jsonString(redactionReport)),
            .text(draft.caseAlias),
            .text(draft.caseName),
            .text(draft.caseDescription),
            .text(try jsonString(draft.caseVariables)),
            .text(try jsonString(draft.caseHeaderOverrides)),
            .text(draft.caseExpectedNotes),
            draft.caseSafetyOverride.map { .text($0.rawValue) } ?? .null,
            .text(createdAt)
        ])

        return historyID
    }

    func loadHistory(requestID: String, caseID: String?, limit: Int = 12) throws -> [RequestHistoryEntry] {
        let rows: [[String: SQLiteValue]]

        if let caseID {
            rows = try database.query("""
            SELECT id, request_id, case_id, environment_id, method, url, status_code,
                   duration_ms, request_headers_json, request_body_text,
                   response_headers_json, response_body_text,
                   response_body_preview, response_size_bytes,
                   error_message, created_at, case_alias, case_name,
                   case_description, case_variables_json, case_header_overrides_json,
                   case_expected_notes, case_safety_override
            FROM request_history
            WHERE request_id = ? AND case_id = ?
            ORDER BY created_at DESC
            LIMIT ?;
            """, bindings: [
                .text(requestID),
                .text(caseID),
                .integer(Int64(limit))
            ])
        } else {
            rows = try database.query("""
            SELECT id, request_id, case_id, environment_id, method, url, status_code,
                   duration_ms, request_headers_json, request_body_text,
                   response_headers_json, response_body_text,
                   response_body_preview, response_size_bytes,
                   error_message, created_at, case_alias, case_name,
                   case_description, case_variables_json, case_header_overrides_json,
                   case_expected_notes, case_safety_override
            FROM request_history
            WHERE request_id = ?
            ORDER BY created_at DESC
            LIMIT ?;
            """, bindings: [
                .text(requestID),
                .integer(Int64(limit))
            ])
        }

        return try rows.map { row in
            let methodRaw = try text(row, "method")
            guard let method = HTTPMethod(rawValue: methodRaw) else {
                throw WorkspaceStoreError.invalidMethod(methodRaw)
            }

            let safetyOverrideRaw = try optionalText(row, "case_safety_override")
            let safetyOverride = safetyOverrideRaw.flatMap(SafetyLevel.init(rawValue:))

            let responseBodyPreview = try text(row, "response_body_preview")
            let responseBody = try text(row, "response_body_text")

            return RequestHistoryEntry(
                id: try text(row, "id"),
                requestID: try text(row, "request_id"),
                caseID: try optionalText(row, "case_id"),
                environmentID: try optionalText(row, "environment_id"),
                method: method,
                url: try text(row, "url"),
                caseAlias: try optionalText(row, "case_alias"),
                caseName: try optionalText(row, "case_name"),
                caseDescription: try optionalText(row, "case_description"),
                caseVariables: try json([String: String].self, row, "case_variables_json"),
                caseHeaderOverrides: try json([String: String].self, row, "case_header_overrides_json"),
                caseExpectedNotes: try optionalText(row, "case_expected_notes"),
                caseSafetyOverride: safetyOverride,
                requestHeaders: try json([String: String].self, row, "request_headers_json"),
                requestBody: try text(row, "request_body_text"),
                statusCode: row["status_code"]?.integerValue.map(Int.init),
                durationMilliseconds: row["duration_ms"]?.integerValue.map(Int.init),
                responseHeaders: try json([String: String].self, row, "response_headers_json"),
                responseBody: responseBody.isEmpty ? responseBodyPreview : responseBody,
                responseBodyPreview: responseBodyPreview,
                responseSizeBytes: row["response_size_bytes"]?.integerValue.map(Int.init),
                errorMessage: try optionalText(row, "error_message"),
                createdAt: try text(row, "created_at")
            )
        }
    }

    func deleteHistory(id historyID: String) throws {
        try database.run("""
        DELETE FROM request_history
        WHERE id = ?;
        """, bindings: [.text(historyID)])
    }

    func clearHistory(requestID: String, caseID: String?) throws {
        if let caseID {
            try database.run("""
            DELETE FROM request_history
            WHERE request_id = ? AND case_id = ?;
            """, bindings: [.text(requestID), .text(caseID)])
        } else {
            try database.run("""
            DELETE FROM request_history
            WHERE request_id = ?;
            """, bindings: [.text(requestID)])
        }
    }

    private func insert(workspace: Workspace) throws {
        let now = ISO8601DateFormatter().string(from: Date())

        try database.run("""
        INSERT INTO workspaces (id, name, created_at, updated_at)
        VALUES (?, ?, ?, ?);
        """, bindings: [
            .text(workspace.id),
            .text(workspace.name),
            .text(now),
            .text(now)
        ])

        for (collectionIndex, collection) in workspace.collections.enumerated() {
            try database.run("""
            INSERT INTO collections (
              id, workspace_id, name, description, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """, bindings: [
                .text(collection.id),
                .text(workspace.id),
                .text(collection.name),
                .text(collection.description),
                .integer(Int64(collectionIndex)),
                .text(now),
                .text(now)
            ])

            for (folderIndex, folder) in collection.folders.enumerated() {
                try insert(folder: folder, collectionID: collection.id, parentFolderID: nil, sortOrder: folderIndex, now: now)
            }

            for (requestIndex, request) in collection.requests.enumerated() {
                try insert(request: request, collectionID: collection.id, folderID: nil, sortOrder: requestIndex, now: now)
            }
        }

        for (environmentIndex, environment) in workspace.environments.enumerated() {
            try database.run("""
            INSERT INTO environments (
              id, workspace_id, slug, name, safety_zone, variables_json, is_default, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, bindings: [
                .text(environment.id),
                .text(workspace.id),
                .text(environment.slug),
                .text(environment.name),
                .text(environment.safetyZone),
                .text(try jsonString(environment.variables)),
                .integer(environment.isDefault ? 1 : 0),
                .integer(Int64(environmentIndex)),
                .text(now),
                .text(now)
            ])
        }
    }

    private func insert(folder: RequestFolder, collectionID: String, parentFolderID: String?, sortOrder: Int, now: String) throws {
        try database.run("""
        INSERT INTO request_folders (
          id, collection_id, parent_folder_id, name, sort_order, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(folder.id),
            .text(collectionID),
            parentFolderID.map { .text($0) } ?? .null,
            .text(folder.name),
            .integer(Int64(sortOrder)),
            .text(now),
            .text(now)
        ])

        for (childIndex, childFolder) in folder.folders.enumerated() {
            try insert(folder: childFolder, collectionID: collectionID, parentFolderID: folder.id, sortOrder: childIndex, now: now)
        }

        for (requestIndex, request) in folder.requests.enumerated() {
            try insert(request: request, collectionID: collectionID, folderID: folder.id, sortOrder: requestIndex, now: now)
        }
    }

    private func insert(request: APIRequest, collectionID: String, folderID: String?, sortOrder: Int, now: String) throws {
        try database.run("""
        INSERT INTO requests (
          id, collection_id, folder_id, alias, name, description, method, url_template,
          auth_json, headers_json, body_mode, body_template,
          tags_json, safety_level, ai_summary, sort_order, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(request.id),
            .text(collectionID),
            folderID.map { .text($0) } ?? .null,
            .text(request.alias),
            .text(request.name),
            .text(request.description),
            .text(request.method.rawValue),
            .text(request.urlTemplate),
            .text(try jsonString(request.auth)),
            .text(try jsonString(request.headers)),
            .text(request.bodyMode.rawValue),
            .text(request.bodyTemplate),
            .text(try jsonString(request.tags)),
            .text(request.safetyLevel.rawValue),
            .text(request.aiSummary),
            .integer(Int64(sortOrder)),
            .text(now),
            .text(now)
        ])

        for (caseIndex, requestCase) in request.cases.enumerated() {
            try database.run("""
            INSERT INTO request_cases (
              id, request_id, alias, name, description, variables_json,
              header_overrides_json, body_mode_override, body_override,
              expected_notes, safety_override,
              is_default, is_favorite, is_locked, sort_order, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """, bindings: [
                .text(requestCase.id),
                .text(request.id),
                .text(requestCase.alias),
                .text(requestCase.name),
                .text(requestCase.description),
                .text(try jsonString(requestCase.variables)),
                .text(try jsonString(requestCase.headerOverrides)),
                requestCase.bodyModeOverride.map { .text($0.rawValue) } ?? .null,
                .text(requestCase.bodyOverride),
                .text(requestCase.expectedNotes),
                requestCase.safetyOverride.map { .text($0.rawValue) } ?? .null,
                .integer(requestCase.isDefault ? 1 : 0),
                .integer(requestCase.isFavorite ? 1 : 0),
                .integer(requestCase.isLocked ? 1 : 0),
                .integer(Int64(caseIndex)),
                .text(now),
                .text(now)
            ])
        }
    }

    @discardableResult
    private func createCase(
        _ draft: RequestCaseDraft,
        requestID: String,
        isDefault: Bool,
        now: String
    ) throws -> String {
        let caseID = "case_\(UUID().uuidString.lowercased())"
        let alias = try uniqueCaseAlias(for: draft.alias, requestID: requestID)
        let sortOrder = try nextSortOrder(
            table: "request_cases",
            parentColumn: "request_id",
            parentID: requestID
        )

        try database.run("""
        INSERT INTO request_cases (
          id, request_id, alias, name, description, variables_json,
          header_overrides_json, body_mode_override, body_override,
          expected_notes, safety_override,
          is_default, is_favorite, is_locked, sort_order, created_at, updated_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(caseID),
            .text(requestID),
            .text(alias),
            .text(draft.name),
            .text(draft.description),
            .text(try jsonString(draft.variables)),
            .text(try jsonString(draft.headerOverrides)),
            draft.bodyModeOverride.map { .text($0.rawValue) } ?? .null,
            .text(draft.bodyOverride),
            .text(draft.expectedNotes),
            draft.safetyOverride.map { .text($0.rawValue) } ?? .null,
            .integer(isDefault ? 1 : 0),
            .integer(draft.isFavorite ? 1 : 0),
            .integer(draft.isLocked ? 1 : 0),
            .integer(sortOrder),
            .text(now),
            .text(now)
        ])

        return caseID
    }

    private func uniqueCaseAlias(for value: String, requestID: String) throws -> String {
        let base = sanitizedAlias(value).isEmpty ? "imported" : sanitizedAlias(value)
        var candidate = base
        var index = 2

        while try !database.query("""
        SELECT id
        FROM request_cases
        WHERE request_id = ? AND alias = ?
        LIMIT 1;
        """, bindings: [.text(requestID), .text(candidate)]).isEmpty {
            candidate = "\(base)-\(index)"
            index += 1
        }

        return candidate
    }

    private func sanitizedAlias(_ value: String) -> String {
        var output = ""
        var previousWasDot = false

        for character in value.trimmingCharacters(in: .whitespacesAndNewlines) {
            if character.isLetter || character.isNumber || character == "_" || character == "-" {
                output.append(character)
                previousWasDot = false
            } else if character == "." {
                if !previousWasDot {
                    output.append(character)
                    previousWasDot = true
                }
            } else if !previousWasDot {
                output.append(".")
                previousWasDot = true
            }
        }

        return output.trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
    }

    private func defaultWorkspaceID() throws -> String {
        guard let row = try database.query("""
        SELECT id
        FROM workspaces
        ORDER BY created_at
        LIMIT 1;
        """).first else {
            throw WorkspaceStoreError.workspaceMissing
        }

        return try text(row, "id")
    }

    private func environmentRow(id environmentID: String) throws -> [String: SQLiteValue] {
        guard let row = try database.query("""
        SELECT id, workspace_id, slug, name, safety_zone, variables_json, is_default
        FROM environments
        WHERE id = ?
        LIMIT 1;
        """, bindings: [.text(environmentID)]).first else {
            throw WorkspaceStoreError.environmentMissing
        }

        return row
    }

    private func environmentCount(workspaceID: String) throws -> Int {
        let count = try database.query("""
        SELECT COUNT(*) AS count
        FROM environments
        WHERE workspace_id = ?;
        """, bindings: [.text(workspaceID)])
            .first?["count"]?.integerValue ?? 0

        return Int(count)
    }

    private func ensureDefaultEnvironmentExists() throws {
        let rows = try database.query("""
        SELECT workspace_id
        FROM environments
        GROUP BY workspace_id
        HAVING SUM(CASE WHEN is_default = 1 THEN 1 ELSE 0 END) = 0;
        """)

        for row in rows {
            let workspaceID = try text(row, "workspace_id")
            let now = ISO8601DateFormatter().string(from: Date())
            try database.run("""
            UPDATE environments
            SET is_default = 1,
                updated_at = ?
            WHERE id = (
              SELECT id
              FROM environments
              WHERE workspace_id = ?
              ORDER BY sort_order, name
              LIMIT 1
            );
            """, bindings: [.text(now), .text(workspaceID)])
        }
    }

    private func uniqueEnvironmentSlug(
        for value: String,
        workspaceID: String,
        excluding environmentID: String? = nil
    ) throws -> String {
        let slugBase = environmentSlug(value)
        let base = slugBase.isEmpty ? "environment" : slugBase
        var candidate = base
        var index = 2

        while try environmentSlugExists(candidate, workspaceID: workspaceID, excluding: environmentID) {
            candidate = "\(base)-\(index)"
            index += 1
        }

        return candidate
    }

    private func environmentSlugExists(
        _ slug: String,
        workspaceID: String,
        excluding environmentID: String?
    ) throws -> Bool {
        let rows: [[String: SQLiteValue]]
        if let environmentID {
            rows = try database.query("""
            SELECT id
            FROM environments
            WHERE workspace_id = ? AND slug = ? AND id != ?
            LIMIT 1;
            """, bindings: [.text(workspaceID), .text(slug), .text(environmentID)])
        } else {
            rows = try database.query("""
            SELECT id
            FROM environments
            WHERE workspace_id = ? AND slug = ?
            LIMIT 1;
            """, bindings: [.text(workspaceID), .text(slug)])
        }

        return rows.first != nil
    }

    private func environmentSlug(_ rawValue: String) -> String {
        var result = ""
        var needsSeparator = false

        for scalar in rawValue.lowercased().unicodeScalars {
            switch scalar.value {
            case 48...57, 97...122:
                if needsSeparator && !result.isEmpty {
                    result.append("-")
                }
                result.append(Character(scalar))
                needsSeparator = false
            default:
                needsSeparator = !result.isEmpty
            }
        }

        return result
    }

    private func storedEnvironmentVariables(
        from drafts: [EnvironmentVariableDraft],
        environmentID: String,
        existingRawVariables: [String: String]
    ) throws -> [String: String] {
        var output: [String: String] = [:]

        for draft in drafts {
            let key = trimmed(draft.key)
            guard !key.isEmpty else {
                continue
            }

            if draft.isSecret {
                if draft.value == EnvironmentSecretStore.placeholder,
                   let existingValue = existingRawVariables[key],
                   EnvironmentSecretStore.isReference(existingValue) {
                    output[key] = existingValue
                } else {
                    if draft.value == EnvironmentSecretStore.placeholder {
                        throw WorkspaceStoreError.keychain("Enter a new value for secret variable \(key).")
                    }
                    output[key] = try EnvironmentSecretStore.save(
                        value: draft.value,
                        environmentID: environmentID,
                        key: key
                    )
                }
            } else {
                output[key] = draft.value
            }
        }

        return output
    }

    private func resolvedEnvironmentVariables(
        rawVariables: [String: String]
    ) -> (variables: [String: String], secretKeys: Set<String>) {
        var variables: [String: String] = [:]
        var secretKeys = Set<String>()

        for (key, value) in rawVariables {
            if EnvironmentSecretStore.isReference(value) {
                secretKeys.insert(key)
                variables[key] = EnvironmentSecretStore.read(reference: value) ?? ""
            } else {
                variables[key] = value
            }
        }

        return (variables, secretKeys)
    }

    private func deleteUnusedSecrets(previous: [String: String], current: [String: String]) {
        for (key, value) in previous where EnvironmentSecretStore.isReference(value) {
            guard current[key] != value else {
                continue
            }
            EnvironmentSecretStore.delete(reference: value)
        }
    }

    private func deleteEnvironmentSecrets(_ variables: [String: String]) {
        for value in variables.values where EnvironmentSecretStore.isReference(value) {
            EnvironmentSecretStore.delete(reference: value)
        }
    }

    private func ensureAppSettingsTable() throws {
        try database.execute("""
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );
        """)
    }

    private func ensureSchemaCompatible() throws {
        let rows = try database.query("""
        SELECT value
        FROM app_settings
        WHERE key = 'schema_version'
        LIMIT 1;
        """)
        let rawVersion = rows.first?["value"]?.textValue ?? "0"
        guard let version = Int(rawVersion), version >= 0 else {
            throw WorkspaceStoreError.unsupportedSchemaVersion(current: -1, supported: Self.currentSchemaVersion)
        }
        guard version <= Self.currentSchemaVersion else {
            throw WorkspaceStoreError.unsupportedSchemaVersion(current: version, supported: Self.currentSchemaVersion)
        }
    }

    private func writeAppSetting(key: String, value: String) throws {
        try database.run("""
        INSERT OR REPLACE INTO app_settings (key, value, updated_at)
        VALUES (?, ?, datetime('now'));
        """, bindings: [
            .text(key),
            .text(value)
        ])
    }

    private func addColumnIfMissing(table: String, column: String, definition: String) throws {
        let rows = try database.query("PRAGMA table_info(\(table));")
        let columnExists = try rows.contains { row in
            try text(row, "name") == column
        }

        if !columnExists {
            try database.run("ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
        }
    }

    private func nextSortOrder(table: String, parentColumn: String, parentID: String) throws -> Int64 {
        let rows = try database.query("""
        SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
        FROM \(table)
        WHERE \(parentColumn) = ?;
        """, bindings: [.text(parentID)])

        return rows.first?["next_sort_order"]?.integerValue ?? 0
    }

    private func nextRequestSortOrder(collectionID: String, folderID: String?) throws -> Int64 {
        if let folderID {
            let rows = try database.query("""
            SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
            FROM requests
            WHERE collection_id = ? AND folder_id = ?;
            """, bindings: [.text(collectionID), .text(folderID)])
            return rows.first?["next_sort_order"]?.integerValue ?? 0
        }

        let rows = try database.query("""
        SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
        FROM requests
        WHERE collection_id = ? AND folder_id IS NULL;
        """, bindings: [.text(collectionID)])
        return rows.first?["next_sort_order"]?.integerValue ?? 0
    }

    private func nextFolderSortOrder(collectionID: String, parentFolderID: String?) throws -> Int64 {
        if let parentFolderID {
            let rows = try database.query("""
            SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
            FROM request_folders
            WHERE collection_id = ? AND parent_folder_id = ?;
            """, bindings: [.text(collectionID), .text(parentFolderID)])
            return rows.first?["next_sort_order"]?.integerValue ?? 0
        }

        let rows = try database.query("""
        SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_sort_order
        FROM request_folders
        WHERE collection_id = ? AND parent_folder_id IS NULL;
        """, bindings: [.text(collectionID)])
        return rows.first?["next_sort_order"]?.integerValue ?? 0
    }

    private func validateFolder(_ folderID: String?, belongsTo collectionID: String) throws {
        guard let folderID else {
            return
        }

        let folderExists = try database.query("""
        SELECT id
        FROM request_folders
        WHERE id = ? AND collection_id = ?
        LIMIT 1;
        """, bindings: [.text(folderID), .text(collectionID)]).first != nil

        guard folderExists else {
            throw WorkspaceStoreError.folderMissing
        }
    }

    private func descendantFolderIDs(including folderID: String) throws -> [String] {
        let childRows = try database.query("""
        SELECT id
        FROM request_folders
        WHERE parent_folder_id = ?
        ORDER BY sort_order, name;
        """, bindings: [.text(folderID)])

        var ids = [folderID]
        for row in childRows {
            ids.append(contentsOf: try descendantFolderIDs(including: try text(row, "id")))
        }
        return ids
    }

    private func loadCollections(workspaceID: String) throws -> [APICollection] {
        let rows = try database.query("""
        SELECT id, name, description
        FROM collections
        WHERE workspace_id = ?
        ORDER BY sort_order, name;
        """, bindings: [.text(workspaceID)])

        return try rows.map { row in
            let collectionID = try text(row, "id")
            return APICollection(
                id: collectionID,
                name: try text(row, "name"),
                description: try text(row, "description"),
                folders: try loadFolders(collectionID: collectionID, parentFolderID: nil),
                requests: try loadRequests(collectionID: collectionID, folderID: nil)
            )
        }
    }

    private func loadFolders(collectionID: String, parentFolderID: String?) throws -> [RequestFolder] {
        let rows: [[String: SQLiteValue]]
        if let parentFolderID {
            rows = try database.query("""
            SELECT id, name
            FROM request_folders
            WHERE collection_id = ? AND parent_folder_id = ?
            ORDER BY sort_order, name;
            """, bindings: [.text(collectionID), .text(parentFolderID)])
        } else {
            rows = try database.query("""
            SELECT id, name
            FROM request_folders
            WHERE collection_id = ? AND parent_folder_id IS NULL
            ORDER BY sort_order, name;
            """, bindings: [.text(collectionID)])
        }

        return try rows.map { row in
            let folderID = try text(row, "id")
            return RequestFolder(
                id: folderID,
                name: try text(row, "name"),
                folders: try loadFolders(collectionID: collectionID, parentFolderID: folderID),
                requests: try loadRequests(collectionID: collectionID, folderID: folderID)
            )
        }
    }

    private func loadRequests(collectionID: String, folderID: String?) throws -> [APIRequest] {
        let rows: [[String: SQLiteValue]]
        if let folderID {
            rows = try database.query("""
            SELECT id, folder_id, alias, name, description, method, url_template, auth_json,
                   headers_json, body_mode, body_template, tags_json, safety_level, ai_summary
            FROM requests
            WHERE collection_id = ? AND folder_id = ?
            ORDER BY sort_order, name;
            """, bindings: [.text(collectionID), .text(folderID)])
        } else {
            rows = try database.query("""
            SELECT id, folder_id, alias, name, description, method, url_template, auth_json,
                   headers_json, body_mode, body_template, tags_json, safety_level, ai_summary
            FROM requests
            WHERE collection_id = ? AND folder_id IS NULL
            ORDER BY sort_order, name;
            """, bindings: [.text(collectionID)])
        }

        return try rows.map { row in
            let requestID = try text(row, "id")
            let methodRaw = try text(row, "method")
            let safetyRaw = try text(row, "safety_level")
            let bodyModeRaw = try text(row, "body_mode")

            guard let method = HTTPMethod(rawValue: methodRaw) else {
                throw WorkspaceStoreError.invalidMethod(methodRaw)
            }
            guard let safetyLevel = SafetyLevel(rawValue: safetyRaw) else {
                throw WorkspaceStoreError.invalidSafetyLevel(safetyRaw)
            }
            guard let bodyMode = RequestBodyMode(rawValue: bodyModeRaw) else {
                throw WorkspaceStoreError.invalidBodyMode(bodyModeRaw)
            }

            return APIRequest(
                id: requestID,
                folderID: try optionalText(row, "folder_id"),
                alias: try text(row, "alias"),
                name: try text(row, "name"),
                description: try text(row, "description"),
                method: method,
                urlTemplate: try text(row, "url_template"),
                auth: try json(RequestAuth.self, row, "auth_json"),
                headers: try json([String: String].self, row, "headers_json"),
                bodyMode: bodyMode,
                bodyTemplate: try text(row, "body_template"),
                tags: try json([String].self, row, "tags_json"),
                safetyLevel: safetyLevel,
                aiSummary: try text(row, "ai_summary"),
                cases: try loadCases(requestID: requestID, parentSafety: safetyLevel)
            )
        }
    }

    private func loadCases(requestID: String, parentSafety: SafetyLevel) throws -> [RequestCase] {
        let rows = try database.query("""
        SELECT id, alias, name, description, variables_json, header_overrides_json,
               body_mode_override, body_override, expected_notes, safety_override,
               is_default, is_favorite, is_locked
        FROM request_cases
        WHERE request_id = ?
        ORDER BY sort_order, name;
        """, bindings: [.text(requestID)])

        return try rows.map { row in
            let safetyOverride = try optionalText(row, "safety_override")
                .flatMap(SafetyLevel.init(rawValue:))
            let bodyModeOverride = try optionalText(row, "body_mode_override").map { rawValue in
                guard let mode = RequestBodyMode(rawValue: rawValue) else {
                    throw WorkspaceStoreError.invalidBodyMode(rawValue)
                }
                return mode
            }

            return RequestCase(
                id: try text(row, "id"),
                alias: try text(row, "alias"),
                name: try text(row, "name"),
                description: try text(row, "description"),
                variables: try json([String: String].self, row, "variables_json"),
                headerOverrides: try json([String: String].self, row, "header_overrides_json"),
                bodyModeOverride: bodyModeOverride,
                bodyOverride: try text(row, "body_override"),
                expectedNotes: try text(row, "expected_notes"),
                safetyOverride: safetyOverride,
                isDefault: bool(row, "is_default"),
                isFavorite: bool(row, "is_favorite"),
                isLocked: bool(row, "is_locked")
            )
        }
    }

    private func loadEnvironments(workspaceID: String) throws -> [APIEnvironment] {
        let rows = try database.query("""
        SELECT id, slug, name, safety_zone, variables_json, is_default
        FROM environments
        WHERE workspace_id = ?
        ORDER BY sort_order, name;
        """, bindings: [.text(workspaceID)])

        return try rows.map { row in
            let rawVariables = try json([String: String].self, row, "variables_json")
            let resolved = resolvedEnvironmentVariables(rawVariables: rawVariables)
            return APIEnvironment(
                id: try text(row, "id"),
                slug: try text(row, "slug"),
                name: try text(row, "name"),
                safetyZone: try text(row, "safety_zone"),
                variables: resolved.variables,
                isDefault: bool(row, "is_default"),
                secretVariableKeys: resolved.secretKeys
            )
        }
    }

    private func jsonString<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    private func json<T: Decodable>(_ type: T.Type, _ row: [String: SQLiteValue], _ column: String) throws -> T {
        guard let source = try optionalText(row, column) else {
            throw WorkspaceStoreError.invalidJSON(column)
        }

        do {
            return try decoder.decode(type, from: Data(source.utf8))
        } catch {
            throw WorkspaceStoreError.invalidJSON(column)
        }
    }

    private func text(_ row: [String: SQLiteValue], _ column: String) throws -> String {
        guard let value = try optionalText(row, column) else {
            throw WorkspaceStoreError.missingColumn(column)
        }
        return value
    }

    private func optionalText(_ row: [String: SQLiteValue], _ column: String) throws -> String? {
        guard let value = row[column] else {
            throw WorkspaceStoreError.missingColumn(column)
        }
        return value.textValue
    }

    private func bool(_ row: [String: SQLiteValue], _ column: String) -> Bool {
        (row[column]?.integerValue ?? 0) != 0
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func redactHeaders(_ headers: [String: String]) -> [String: String] {
        headers.reduce(into: [:]) { result, entry in
            if isSensitive(entry.key) {
                result[entry.key] = "[REDACTED]"
            } else {
                result[entry.key] = entry.value
            }
        }
    }

    private func redactSensitiveText(_ value: String) -> String {
        let patterns = [
            #"(?i)("?(?:token|secret|password|passwd|api_key|apikey|session|credential)"?\s*[:=]\s*)("[^"]+"|[^\s,}]+)"#,
            #"(?i)(authorization\s*[:=]\s*)(bearer\s+)?[^\s,}]+"#
        ]

        return patterns.reduce(value) { current, pattern in
            current.replacingOccurrences(
                of: pattern,
                with: "$1[REDACTED]",
                options: [.regularExpression]
            )
        }
    }

    private func isSensitive(_ key: String) -> Bool {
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

enum EnvironmentSecretStore {
    static let placeholder = "********"

    private static let service = "dev.apiman.ApiMan.environment"
    private static let referencePrefix = "keychain://dev.apiman.ApiMan/env/"

    static func isReference(_ value: String) -> Bool {
        value.hasPrefix(referencePrefix)
    }

    static func save(value: String, environmentID: String, key: String) throws -> String {
        let account = account(environmentID: environmentID, key: key)
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw WorkspaceStoreError.keychain(statusMessage(status))
        }

        return referencePrefix + base64URLEncode(account)
    }

    static func read(reference: String) -> String? {
        guard let account = account(reference: reference) else {
            return nil
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    static func delete(reference: String) {
        guard let account = account(reference: reference) else {
            return
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func account(environmentID: String, key: String) -> String {
        "\(environmentID):\(key)"
    }

    private static func account(reference: String) -> String? {
        guard reference.hasPrefix(referencePrefix) else {
            return nil
        }

        let encoded = String(reference.dropFirst(referencePrefix.count))
        return base64URLDecode(encoded)
    }

    private static func base64URLEncode(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ value: String) -> String? {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let padding = (4 - base64.count % 4) % 4
        if padding > 0 {
            base64.append(String(repeating: "=", count: padding))
        }

        guard let data = Data(base64Encoded: base64) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func statusMessage(_ status: OSStatus) -> String {
        if let message = SecCopyErrorMessageString(status, nil) as String? {
            return message
        }
        return "OSStatus \(status)"
    }
}
