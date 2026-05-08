import Foundation

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@main
struct CheckNativeCurlParser {
    static func main() throws {
        let command = """
        curl -X POST https://api.example.test/users \
          -H 'Content-Type: application/json' \
          -H 'Authorization: Bearer secret-token' \
          --data-raw '{"name":"Ada","token":"secret-token"}'
        """

        let parsed = try CurlImportParser.parse(command)
        try expect(parsed.method == .post, "method should be POST")
        try expect(parsed.url == "https://api.example.test/users", "URL should be parsed")
        try expect(parsed.auth.type == .bearer, "Bearer auth should be extracted")
        try expect(parsed.auth.bearerToken == "secret-token", "Bearer token should be preserved for execution")
        try expect(parsed.headers["Authorization"] == nil, "Authorization should move out of headers")
        try expect(parsed.bodyMode == .json, "JSON body mode should be inferred")
        try expect(parsed.bodyTemplate.contains("Ada"), "body should be preserved")

        let variableParsed = try CurlImportParser.parse("curl 'https://api.example.test/users/42?include=posts'")
        try expect(variableParsed.urlTemplate == "https://api.example.test/users/:userId?include=:include", "URL variables should be extracted")
        try expect(variableParsed.variables["userId"] == "42", "path variable should be preserved")
        try expect(variableParsed.variables["include"] == "posts", "query variable should be preserved")

        let draft = try CurlImportParser.requestDraft(
            from: command,
            collectionID: "col_user",
            suggestedTags: ["user"]
        )
        try expect(draft.collectionID == "col_user", "collection should be preserved")
        try expect(draft.alias == "curl.post.users", "alias should be suggested from method and path")
        try expect(draft.safetyLevel == .safeRead, "Imported requests should run in debug mode by default")
        try expect(draft.initialCase.alias == "imported", "native import should create an Imported saved case")
        try expect(draft.initialCase.isLocked == false, "imported case should start editable")

        print("Native cURL parser check passed.")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        if !condition {
            throw CheckError(message)
        }
    }
}

struct CheckError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
