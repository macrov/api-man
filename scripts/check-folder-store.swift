import Foundation

@main
struct FolderStoreCheck {
    static func main() throws {
        let databasePath = CommandLine.arguments[1]
        let store = SQLiteWorkspaceStore(database: try SQLiteDatabase(path: databasePath))
        let workspace = try store.loadWorkspace()

        guard let collection = workspace.collections.first(where: { $0.id == "col_user" }) else {
            fatalError("Expected col_user to exist.")
        }

        guard collection.folders.contains(where: { $0.id == "folder_user" }) else {
            fatalError("Expected seeded User folder to load.")
        }

        try store.updateCollectionName(id: collection.id, name: "Renamed Demo API")
        let renamedCollection = try store.loadWorkspace().collections.first { $0.id == collection.id }
        guard renamedCollection?.name == "Renamed Demo API" else {
            fatalError("Collection rename did not persist.")
        }
        try store.updateCollectionName(id: collection.id, name: collection.name)

        let folderID = try store.createFolder(collectionID: collection.id, parentFolderID: "folder_user", name: "Nested Check")
        var withFolder = try store.loadWorkspace()
        let nestedFolder = withFolder.collections
            .first { $0.id == collection.id }?
            .folder(containingFolderID: folderID)
        guard nestedFolder?.name == "Nested Check" else {
            fatalError("Nested folder did not load.")
        }

        try store.updateFolderName(id: folderID, name: "Nested Renamed")
        withFolder = try store.loadWorkspace()
        let renamedFolder = withFolder.collections
            .first { $0.id == collection.id }?
            .folder(containingFolderID: folderID)
        guard renamedFolder?.name == "Nested Renamed" else {
            fatalError("Folder rename did not persist.")
        }

        try store.deleteFolder(id: folderID)
        let afterDelete = try store.loadWorkspace()
        let deletedFolder = afterDelete.collections
            .first { $0.id == collection.id }?
            .folder(containingFolderID: folderID)
        guard deletedFolder == nil else {
            fatalError("Folder delete did not persist.")
        }

        print("Folder store check passed.")
    }
}

private extension APICollection {
    func folder(containingFolderID folderID: RequestFolder.ID) -> RequestFolder? {
        folders.compactMap { $0.folder(containingFolderID: folderID) }.first
    }
}

private extension RequestFolder {
    func folder(containingFolderID folderID: RequestFolder.ID) -> RequestFolder? {
        if id == folderID {
            return self
        }
        return folders.compactMap { $0.folder(containingFolderID: folderID) }.first
    }
}
