import Combine
import Foundation

@MainActor
final class WorkspaceViewModel: ObservableObject {
    @Published var workspace: Workspace?
    @Published var errorMessage: String?

    private var store: SQLiteWorkspaceStore?

    init() {
        load()
    }

    func load() {
        do {
            let store = try SQLiteWorkspaceStore.live()
            self.store = store
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
        } catch {
            self.store = nil
            self.workspace = SampleWorkspace.local
            self.errorMessage = String(describing: error)
        }
    }

    func createRequest(_ draft: RequestDraft) -> String? {
        do {
            let store = try writableStore()
            let requestID = try store.createRequest(draft)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return requestID
        } catch {
            self.errorMessage = String(describing: error)
            return nil
        }
    }

    func createFolder(collectionID: String, parentFolderID: String?, name: String) -> String? {
        do {
            let store = try writableStore()
            let folderID = try store.createFolder(collectionID: collectionID, parentFolderID: parentFolderID, name: name)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return folderID
        } catch {
            self.errorMessage = String(describing: error)
            return nil
        }
    }

    func updateCollectionName(id collectionID: String, name: String) -> Bool {
        do {
            let store = try writableStore()
            try store.updateCollectionName(id: collectionID, name: name)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func deleteCollection(id collectionID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.deleteCollection(id: collectionID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func updateFolderName(id folderID: String, name: String) -> Bool {
        do {
            let store = try writableStore()
            try store.updateFolderName(id: folderID, name: name)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func deleteFolder(id folderID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.deleteFolder(id: folderID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func createCase(_ draft: RequestCaseDraft, requestID: String) -> String? {
        do {
            let store = try writableStore()
            let caseID = try store.createCase(draft, requestID: requestID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return caseID
        } catch {
            self.errorMessage = String(describing: error)
            return nil
        }
    }

    func updateRequest(id requestID: String, draft: RequestUpdateDraft) -> Bool {
        do {
            let store = try writableStore()
            try store.updateRequest(id: requestID, draft: draft)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func updateCase(id caseID: String, draft: RequestCaseDraft) -> Bool {
        do {
            let store = try writableStore()
            try store.updateCase(id: caseID, draft: draft)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func deleteCase(id caseID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.deleteCase(id: caseID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func updateEnvironment(id environmentID: String, variables: [String: String]) -> Bool {
        do {
            let store = try writableStore()
            try store.updateEnvironment(id: environmentID, variables: variables)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func createEnvironment(name: String) -> String? {
        do {
            let store = try writableStore()
            let environmentID = try store.createEnvironment(name: name)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return environmentID
        } catch {
            self.errorMessage = String(describing: error)
            return nil
        }
    }

    func updateEnvironment(id environmentID: String, draft: EnvironmentUpdateDraft) -> Bool {
        do {
            let store = try writableStore()
            try store.updateEnvironment(id: environmentID, draft: draft)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func deleteEnvironment(id environmentID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.deleteEnvironment(id: environmentID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func setDefaultEnvironment(id environmentID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.setDefaultEnvironment(id: environmentID)
            self.workspace = try store.loadWorkspace()
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func recordHistory(_ draft: RequestHistoryDraft) -> String? {
        do {
            let store = try writableStore()
            let historyID = try store.recordHistory(draft)
            self.errorMessage = nil
            return historyID
        } catch {
            self.errorMessage = String(describing: error)
            return nil
        }
    }

    func loadHistory(requestID: String, caseID: String?) -> [RequestHistoryEntry] {
        do {
            let store = try writableStore()
            let history = try store.loadHistory(requestID: requestID, caseID: caseID)
            self.errorMessage = nil
            return history
        } catch {
            self.errorMessage = String(describing: error)
            return []
        }
    }

    func deleteHistory(id historyID: String) -> Bool {
        do {
            let store = try writableStore()
            try store.deleteHistory(id: historyID)
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    func clearHistory(requestID: String, caseID: String?) -> Bool {
        do {
            let store = try writableStore()
            try store.clearHistory(requestID: requestID, caseID: caseID)
            self.errorMessage = nil
            return true
        } catch {
            self.errorMessage = String(describing: error)
            return false
        }
    }

    private func writableStore() throws -> SQLiteWorkspaceStore {
        if let store {
            return store
        }

        let store = try SQLiteWorkspaceStore.live()
        self.store = store
        return store
    }
}
