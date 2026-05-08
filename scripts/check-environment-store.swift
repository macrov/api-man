import Foundation

@main
struct EnvironmentStoreCheck {
    static func main() throws {
        let databasePath = CommandLine.arguments[1]
        let store = SQLiteWorkspaceStore(database: try SQLiteDatabase(path: databasePath))
        let workspace = try store.loadWorkspace()

        guard let environment = workspace.environments.first(where: { $0.id == "env_test" }) else {
            fatalError("Expected env_test to exist.")
        }

        guard environment.isDefault else {
            fatalError("Demo environment should be the seeded default.")
        }

        var updatedVariables = environment.variables
        updatedVariables["uiCheck"] = "env-editor"
        try store.updateEnvironment(id: environment.id, variables: updatedVariables)

        let updatedWorkspace = try store.loadWorkspace()
        guard let updatedEnvironment = updatedWorkspace.environments.first(where: { $0.id == environment.id }) else {
            fatalError("Expected updated environment to load.")
        }

        guard updatedEnvironment.variables["uiCheck"] == "env-editor" else {
            fatalError("Environment variables did not persist.")
        }

        try store.updateEnvironment(id: environment.id, variables: environment.variables)

        let restoredWorkspace = try store.loadWorkspace()
        let restoredEnvironment = restoredWorkspace.environments.first { $0.id == environment.id }
        guard restoredEnvironment?.variables["uiCheck"] == nil else {
            fatalError("Environment variable restore failed.")
        }

        guard let createdEnvironmentID = try? store.createEnvironment(name: "QA Secrets") else {
            fatalError("Environment creation failed.")
        }

        let secretDraft = EnvironmentUpdateDraft(
            name: "QA Secrets",
            slug: "qa-secrets",
            variables: [
                EnvironmentVariableDraft(key: "host", value: "https://example.test", isSecret: false),
                EnvironmentVariableDraft(key: "apiToken", value: "secret-value", isSecret: true)
            ],
            isDefault: true
        )
        try store.updateEnvironment(id: createdEnvironmentID, draft: secretDraft)

        let secretWorkspace = try store.loadWorkspace()
        guard let secretEnvironment = secretWorkspace.environments.first(where: { $0.id == createdEnvironmentID }) else {
            fatalError("Created environment did not load.")
        }
        guard secretEnvironment.isDefault else {
            fatalError("Created environment should become default.")
        }
        guard secretEnvironment.variables["host"] == "https://example.test" else {
            fatalError("Non-secret environment variable did not persist.")
        }
        guard secretEnvironment.variables["apiToken"] == "secret-value" else {
            fatalError("Secret environment variable did not resolve from Keychain.")
        }
        guard secretEnvironment.secretVariableKeys.contains("apiToken") else {
            fatalError("Secret environment key metadata did not persist.")
        }

        try store.deleteEnvironment(id: createdEnvironmentID)
        let deletedWorkspace = try store.loadWorkspace()
        guard !deletedWorkspace.environments.contains(where: { $0.id == createdEnvironmentID }) else {
            fatalError("Environment deletion failed.")
        }
        guard deletedWorkspace.environments.contains(where: \.isDefault) else {
            fatalError("Deleting the default environment should promote another default.")
        }

        print("Environment store check passed.")
    }
}
