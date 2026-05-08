import Foundation

enum HTTPMethod: String, CaseIterable, Hashable, Codable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

enum SafetyLevel: String, CaseIterable, Hashable, Codable {
    case safeRead = "safe-read"
    case internalDebug = "internal-debug"
    case mutating = "mutating"
    case dangerous = "dangerous"
    case prodBlocked = "prod-blocked"

    var title: String {
        switch self {
        case .safeRead:
            return "Safe read"
        case .internalDebug:
            return "Internal debug"
        case .mutating:
            return "Mutating"
        case .dangerous:
            return "Dangerous"
        case .prodBlocked:
            return "Prod blocked"
        }
    }
}

enum RequestBodyMode: String, CaseIterable, Hashable, Codable {
    case none = "none"
    case json = "json"
    case text = "text"
    case formURLEncoded = "form-url-encoded"

    var title: String {
        switch self {
        case .none:
            return "None"
        case .json:
            return "JSON"
        case .text:
            return "Text"
        case .formURLEncoded:
            return "Form URL Encoded"
        }
    }
}

enum RequestAuthType: String, CaseIterable, Hashable, Codable {
    case none = "none"
    case bearer = "bearer"
    case basic = "basic"
    case apiKeyHeader = "api-key-header"

    var title: String {
        switch self {
        case .none:
            return "None"
        case .bearer:
            return "Bearer Token"
        case .basic:
            return "Basic Auth"
        case .apiKeyHeader:
            return "API Key Header"
        }
    }
}

struct RequestAuth: Hashable, Codable {
    var type: RequestAuthType = .none
    var bearerToken: String = ""
    var username: String = ""
    var password: String = ""
    var apiKeyHeader: String = ""
    var apiKeyValue: String = ""

    static let none = RequestAuth()

    init(
        type: RequestAuthType = .none,
        bearerToken: String = "",
        username: String = "",
        password: String = "",
        apiKeyHeader: String = "",
        apiKeyValue: String = ""
    ) {
        self.type = type
        self.bearerToken = bearerToken
        self.username = username
        self.password = password
        self.apiKeyHeader = apiKeyHeader
        self.apiKeyValue = apiKeyValue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(RequestAuthType.self, forKey: .type) ?? .none
        bearerToken = try container.decodeIfPresent(String.self, forKey: .bearerToken) ?? ""
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try container.decodeIfPresent(String.self, forKey: .password) ?? ""
        apiKeyHeader = try container.decodeIfPresent(String.self, forKey: .apiKeyHeader) ?? ""
        apiKeyValue = try container.decodeIfPresent(String.self, forKey: .apiKeyValue) ?? ""
    }
}

struct Workspace: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let collections: [APICollection]
    let environments: [APIEnvironment]

    var allRequests: [APIRequest] {
        collections.flatMap(\.allRequests)
    }
}

struct APICollection: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let description: String
    var folders: [RequestFolder] = []
    let requests: [APIRequest]

    var allRequests: [APIRequest] {
        requests + folders.flatMap(\.allRequests)
    }
}

struct RequestFolder: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let folders: [RequestFolder]
    let requests: [APIRequest]

    var allRequests: [APIRequest] {
        requests + folders.flatMap(\.allRequests)
    }

    var suggestedTags: [String] {
        let slug = name
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: "-")
        return slug.isEmpty ? [] : [slug]
    }
}

struct APIRequest: Identifiable, Hashable, Codable {
    let id: String
    var folderID: String? = nil
    let alias: String
    let name: String
    let description: String
    let method: HTTPMethod
    let urlTemplate: String
    var auth: RequestAuth = .none
    let headers: [String: String]
    var bodyMode: RequestBodyMode = .none
    var bodyTemplate: String = ""
    let tags: [String]
    let safetyLevel: SafetyLevel
    let aiSummary: String
    let cases: [RequestCase]

    var defaultCase: RequestCase? {
        cases.first(where: \.isDefault) ?? cases.first
    }
}

struct RequestCase: Identifiable, Hashable, Codable {
    let id: String
    let alias: String
    let name: String
    let description: String
    let variables: [String: String]
    let headerOverrides: [String: String]
    var bodyModeOverride: RequestBodyMode? = nil
    var bodyOverride: String = ""
    let expectedNotes: String
    let safetyOverride: SafetyLevel?
    let isDefault: Bool
    let isFavorite: Bool
    let isLocked: Bool

    func effectiveSafety(parent: SafetyLevel) -> SafetyLevel {
        safetyOverride ?? parent
    }
}

struct APIEnvironment: Identifiable, Hashable, Codable {
    let id: String
    let slug: String
    let name: String
    let safetyZone: String
    let variables: [String: String]
    let isDefault: Bool
    let secretVariableKeys: Set<String>

    init(
        id: String,
        slug: String,
        name: String,
        safetyZone: String,
        variables: [String: String],
        isDefault: Bool = false,
        secretVariableKeys: Set<String> = []
    ) {
        self.id = id
        self.slug = slug
        self.name = name
        self.safetyZone = safetyZone
        self.variables = variables
        self.isDefault = isDefault
        self.secretVariableKeys = secretVariableKeys
    }
}

struct EnvironmentVariableDraft: Hashable, Codable {
    var key: String
    var value: String
    var isSecret: Bool
}

struct EnvironmentUpdateDraft: Hashable, Codable {
    var name: String
    var slug: String
    var variables: [EnvironmentVariableDraft]
    var isDefault: Bool
}

struct RequestHistoryEntry: Identifiable, Hashable, Codable {
    let id: String
    let requestID: String
    let caseID: String?
    let environmentID: String?
    let method: HTTPMethod
    let url: String
    let caseAlias: String?
    let caseName: String?
    let caseDescription: String?
    let caseVariables: [String: String]
    let caseHeaderOverrides: [String: String]
    let caseExpectedNotes: String?
    let caseSafetyOverride: SafetyLevel?
    let requestHeaders: [String: String]
    let requestBody: String
    let statusCode: Int?
    let durationMilliseconds: Int?
    let responseHeaders: [String: String]
    let responseBody: String
    let responseBodyPreview: String
    let responseSizeBytes: Int?
    let errorMessage: String?
    let createdAt: String
}

struct RequestHistoryDraft {
    let requestID: String
    let caseID: String?
    let environmentID: String?
    let method: HTTPMethod
    let url: String
    let caseAlias: String
    let caseName: String
    let caseDescription: String
    let caseVariables: [String: String]
    let caseHeaderOverrides: [String: String]
    let caseExpectedNotes: String
    let caseSafetyOverride: SafetyLevel?
    let requestHeaders: [String: String]
    let requestBody: String
    let statusCode: Int?
    let durationMilliseconds: Int?
    let responseHeaders: [String: String]
    let responseBody: String
    let responseBodyPreview: String
    let responseSizeBytes: Int?
    let errorMessage: String?
}

struct RequestDraft {
    var collectionID: String
    var folderID: String? = nil
    var alias: String
    var name: String
    var description: String
    var method: HTTPMethod
    var urlTemplate: String
    var auth: RequestAuth = .none
    var headers: [String: String]
    var bodyMode: RequestBodyMode = .none
    var bodyTemplate: String = ""
    var tags: [String]
    var safetyLevel: SafetyLevel
    var aiSummary: String
    var initialCase: RequestCaseDraft
}

struct RequestUpdateDraft {
    var alias: String
    var name: String
    var description: String
    var method: HTTPMethod
    var urlTemplate: String
    var auth: RequestAuth = .none
    var headers: [String: String]
    var bodyMode: RequestBodyMode = .none
    var bodyTemplate: String = ""
    var tags: [String]
    var safetyLevel: SafetyLevel
    var aiSummary: String
}

struct RequestCaseDraft {
    var alias: String
    var name: String
    var description: String
    var variables: [String: String]
    var headerOverrides: [String: String]
    var bodyModeOverride: RequestBodyMode? = nil
    var bodyOverride: String = ""
    var expectedNotes: String
    var safetyOverride: SafetyLevel?
    var isFavorite: Bool
    var isLocked: Bool
}

enum SampleWorkspace {
    static let local = Workspace(
        id: "ws_local",
        name: "Local Workspace",
        collections: [
            APICollection(
                id: "col_user",
                name: "Demo API",
                description: "Common user-profile and account-state requests.",
                folders: [
                    RequestFolder(
                        id: "folder_user",
                        name: "User",
                        folders: [],
                        requests: [
                            APIRequest(
                                id: "req_user_profile",
                                folderID: "folder_user",
                                alias: "demo.getUser",
                                name: "Get demo user",
                                description: "Fetch a public JSONPlaceholder user by ID.",
                                method: .get,
                                urlTemplate: "{{host}}/users/:userId",
                                headers: [
                                    "accept": "application/json"
                                ],
                                tags: ["demo", "user"],
                                safetyLevel: .safeRead,
                                aiSummary: "Runnable demo request for inspecting a public user JSON payload.",
                                cases: [
                                    RequestCase(
                                        id: "case_user_normal",
                                        alias: "leanne",
                                        name: "Leanne Graham",
                                        description: "Fetch JSONPlaceholder user 1.",
                                        variables: ["userId": "1"],
                                        headerOverrides: [:],
                                        expectedNotes: "",
                                        safetyOverride: nil,
                                        isDefault: true,
                                        isFavorite: false,
                                        isLocked: true
                                    ),
                                    RequestCase(
                                        id: "case_user_frozen",
                                        alias: "clementine",
                                        name: "Clementine Bauch",
                                        description: "Fetch JSONPlaceholder user 3.",
                                        variables: ["userId": "3"],
                                        headerOverrides: [:],
                                        expectedNotes: "",
                                        safetyOverride: nil,
                                        isDefault: false,
                                        isFavorite: false,
                                        isLocked: true
                                    )
                                ]
                            )
                        ]
                    ),
                    RequestFolder(
                        id: "folder_post",
                        name: "Post",
                        folders: [],
                        requests: [
                            APIRequest(
                                id: "req_user_freeze",
                                folderID: "folder_post",
                                alias: "demo.getPost",
                                name: "Get demo post",
                                description: "Fetch a public JSONPlaceholder post by ID.",
                                method: .get,
                                urlTemplate: "{{host}}/posts/:postId",
                                headers: [
                                    "accept": "application/json"
                                ],
                                tags: ["demo", "post"],
                                safetyLevel: .safeRead,
                                aiSummary: "Runnable demo request for inspecting a public post JSON payload.",
                                cases: [
                                    RequestCase(
                                        id: "case_freeze_test_user",
                                        alias: "first",
                                        name: "First post",
                                        description: "Fetch JSONPlaceholder post 1.",
                                        variables: ["postId": "1"],
                                        headerOverrides: [:],
                                        expectedNotes: "",
                                        safetyOverride: nil,
                                        isDefault: true,
                                        isFavorite: false,
                                        isLocked: true
                                    ),
                                    RequestCase(
                                        id: "case_post_second",
                                        alias: "second",
                                        name: "Second post",
                                        description: "Fetch JSONPlaceholder post 2.",
                                        variables: ["postId": "2"],
                                        headerOverrides: [:],
                                        expectedNotes: "",
                                        safetyOverride: nil,
                                        isDefault: false,
                                        isFavorite: false,
                                        isLocked: true
                                    )
                                ]
                            )
                        ]
                    )
                ],
                requests: []
            ),
            APICollection(
                id: "col_http_echo",
                name: "HTTP Echo",
                description: "Public httpbin.org requests for testing params, bodies, headers, and auth.",
                requests: [
                    APIRequest(
                        id: "req_echo_get",
                        alias: "echo.get",
                        name: "Echo query",
                        description: "Send a GET request to httpbin and inspect echoed query values.",
                        method: .get,
                        urlTemplate: "{{echoHost}}/get?source=apiman&case=:caseName",
                        headers: [
                            "accept": "application/json"
                        ],
                        tags: ["demo", "echo", "params"],
                        safetyLevel: .safeRead,
                        aiSummary: "Runnable public httpbin GET demo. Useful for checking case variables and echoed request metadata.",
                        cases: [
                            RequestCase(
                                id: "case_echo_get_quick",
                                alias: "quick",
                                name: "Quick echo",
                                description: "Echo a quick query case.",
                                variables: ["caseName": "quick"],
                                headerOverrides: [:],
                                expectedNotes: "",
                                safetyOverride: nil,
                                isDefault: true,
                                isFavorite: false,
                                isLocked: true
                            ),
                            RequestCase(
                                id: "case_echo_get_audit",
                                alias: "audit",
                                name: "Audit echo",
                                description: "Echo a second query case for quick switching.",
                                variables: ["caseName": "audit"],
                                headerOverrides: ["x-demo-case": "audit"],
                                expectedNotes: "",
                                safetyOverride: nil,
                                isDefault: false,
                                isFavorite: false,
                                isLocked: true
                            )
                        ]
                    ),
                    APIRequest(
                        id: "req_echo_json",
                        alias: "echo.postJson",
                        name: "Echo JSON body",
                        description: "POST JSON to httpbin and inspect the echoed payload.",
                        method: .post,
                        urlTemplate: "{{echoHost}}/anything/orders",
                        headers: [
                            "accept": "application/json"
                        ],
                        bodyMode: .json,
                        bodyTemplate: """
                        {
                          "orderId": "{{orderId}}",
                          "amount": {{amount}},
                          "currency": "{{currency}}",
                          "note": "{{note}}"
                        }
                        """,
                        tags: ["demo", "echo", "body"],
                        safetyLevel: .safeRead,
                        aiSummary: "Runnable public httpbin POST demo for inspecting echoed JSON bodies.",
                        cases: [
                            RequestCase(
                                id: "case_echo_json_small",
                                alias: "small-order",
                                name: "Small order",
                                description: "Echo a small order JSON payload.",
                                variables: [
                                    "orderId": "A-1001",
                                    "amount": "42",
                                    "currency": "USD",
                                    "note": "case-small"
                                ],
                                headerOverrides: [:],
                                expectedNotes: "",
                                safetyOverride: nil,
                                isDefault: true,
                                isFavorite: false,
                                isLocked: true
                            ),
                            RequestCase(
                                id: "case_echo_json_refund",
                                alias: "refund-order",
                                name: "Refund order",
                                description: "Echo an alternate order JSON payload.",
                                variables: [
                                    "orderId": "R-2002",
                                    "amount": "-15",
                                    "currency": "USD",
                                    "note": "case-refund"
                                ],
                                headerOverrides: ["x-demo-case": "refund"],
                                expectedNotes: "",
                                safetyOverride: nil,
                                isDefault: false,
                                isFavorite: false,
                                isLocked: true
                            )
                        ]
                    ),
                    APIRequest(
                        id: "req_echo_bearer",
                        alias: "echo.bearerAuth",
                        name: "Echo bearer auth",
                        description: "Call httpbin bearer auth with a demo token.",
                        method: .get,
                        urlTemplate: "{{echoHost}}/bearer",
                        auth: RequestAuth(type: .bearer, bearerToken: "{{demoToken}}"),
                        headers: [
                            "accept": "application/json"
                        ],
                        tags: ["demo", "echo", "auth"],
                        safetyLevel: .safeRead,
                        aiSummary: "Runnable public httpbin bearer-auth demo. Shows auth handling while redacting tokens from AI-visible output.",
                        cases: [
                            RequestCase(
                                id: "case_echo_bearer_demo",
                                alias: "demo-token",
                                name: "Demo token",
                                description: "Use the demoToken environment variable as a Bearer token.",
                                variables: [:],
                                headerOverrides: [:],
                                expectedNotes: "",
                                safetyOverride: nil,
                                isDefault: true,
                                isFavorite: false,
                                isLocked: true
                            )
                        ]
                    )
                ]
            )
        ],
        environments: [
            APIEnvironment(
                id: "env_test",
                slug: "demo",
                name: "Demo API",
                safetyZone: "non-prod",
                variables: [
                    "host": "https://jsonplaceholder.typicode.com",
                    "echoHost": "https://httpbin.org",
                    "demoToken": "demo-token"
                ],
                isDefault: true
            ),
            APIEnvironment(
                id: "env_local",
                slug: "local",
                name: "Local",
                safetyZone: "local",
                variables: [
                    "host": "http://localhost:8080",
                    "echoHost": "https://httpbin.org",
                    "demoToken": "demo-token",
                    "tenantId": "local"
                ]
            )
        ]
    )
}
