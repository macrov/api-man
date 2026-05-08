import AppKit
import SwiftUI

enum APMDesign {
    static let bg = Color(red: 250 / 255, green: 249 / 255, blue: 247 / 255)
    static let panel = Color(red: 245 / 255, green: 243 / 255, blue: 238 / 255)
    static let panel2 = Color(red: 239 / 255, green: 237 / 255, blue: 230 / 255)
    static let card = Color.white
    static let line = Color(red: 229 / 255, green: 225 / 255, blue: 216 / 255)
    static let line2 = Color(red: 216 / 255, green: 211 / 255, blue: 199 / 255)
    static let ink = Color(red: 26 / 255, green: 23 / 255, blue: 20 / 255)
    static let ink2 = Color(red: 61 / 255, green: 56 / 255, blue: 51 / 255)
    static let ink3 = Color(red: 110 / 255, green: 102 / 255, blue: 92 / 255)
    static let ink4 = Color(red: 154 / 255, green: 146 / 255, blue: 133 / 255)
    static let readOnlyField = Color(red: 248 / 255, green: 247 / 255, blue: 243 / 255)
    static let accent = Color(red: 194 / 255, green: 87 / 255, blue: 11 / 255)
    static let accentHi = Color(red: 226 / 255, green: 114 / 255, blue: 18 / 255)
    static let accentBg = Color(red: 251 / 255, green: 241 / 255, blue: 230 / 255)
    static let accentLine = Color(red: 240 / 255, green: 217 / 255, blue: 181 / 255)
    static let sidebarWidth: CGFloat = 280
    static let sidebarWidthRange: ClosedRange<CGFloat> = 240...360
    static let historySidebarWidth: CGFloat = 320
    static let historySidebarWidthRange: ClosedRange<CGFloat> = 280...420
    static let minimumMainWidth: CGFloat = 620

    static func methodColor(_ method: HTTPMethod) -> Color {
        switch method {
        case .get:
            return Color(red: 43 / 255, green: 122 / 255, blue: 61 / 255)
        case .post:
            return Color(red: 165 / 255, green: 99 / 255, blue: 0)
        case .put:
            return Color(red: 31 / 255, green: 98 / 255, blue: 168 / 255)
        case .patch:
            return Color(red: 122 / 255, green: 77 / 255, blue: 171 / 255)
        case .delete:
            return Color(red: 178 / 255, green: 58 / 255, blue: 42 / 255)
        }
    }

    static func statusColor(_ statusCode: Int?) -> Color {
        guard let statusCode else {
            return ink3
        }
        if statusCode >= 500 {
            return Color(red: 178 / 255, green: 58 / 255, blue: 42 / 255)
        }
        if statusCode >= 400 {
            return Color(red: 165 / 255, green: 99 / 255, blue: 0)
        }
        if statusCode >= 300 {
            return Color(red: 31 / 255, green: 98 / 255, blue: 168 / 255)
        }
        if statusCode >= 200 {
            return Color(red: 43 / 255, green: 122 / 255, blue: 61 / 255)
        }
        return ink3
    }
}

private func clamped(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
    min(max(value, range.lowerBound), range.upperBound)
}

private enum ResizeHandleAxis {
    case horizontal
    case vertical
}

private enum CurlCommandBuilder {
    static func command(for plan: ResolvedHTTPRequest) -> String {
        var parts = [
            "curl",
            "-X",
            shellQuote(plan.urlRequest.httpMethod ?? "GET"),
            shellQuote(plan.displayURL)
        ]

        let headers = plan.urlRequest.allHTTPHeaderFields ?? plan.displayHeaders
        for header in headers.sorted(by: { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }) {
            parts.append("-H")
            parts.append(shellQuote("\(header.key): \(header.value)"))
        }

        if let body = plan.displayBody, !body.trimmed.isEmpty {
            parts.append("--data-raw")
            parts.append(shellQuote(body))
        }

        return parts.joined(separator: " ")
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

private struct ResolvedRequestPreviewContext {
    let plan: ResolvedHTTPRequest
    let bodyMode: RequestBodyMode
}

private struct ResolvedRequestHeaderLine: Identifiable {
    let key: String
    let value: String

    var id: String {
        "\(key):\(value)"
    }
}

private struct ResolvedRequestPreview {
    enum Kind {
        case success
        case error
    }

    let kind: Kind
    let method: String
    let url: String
    let headers: [ResolvedRequestHeaderLine]
    let bodySummary: String
    let curlCommand: String?
    let context: ResolvedRequestPreviewContext?
    let errorMessage: String?

    static func success(
        method: String,
        url: String,
        headers: [ResolvedRequestHeaderLine],
        bodySummary: String,
        curlCommand: String,
        context: ResolvedRequestPreviewContext
    ) -> ResolvedRequestPreview {
        ResolvedRequestPreview(
            kind: .success,
            method: method,
            url: url,
            headers: headers,
            bodySummary: bodySummary,
            curlCommand: curlCommand,
            context: context,
            errorMessage: nil
        )
    }

    static func error(_ message: String) -> ResolvedRequestPreview {
        ResolvedRequestPreview(
            kind: .error,
            method: "ERR",
            url: "",
            headers: [],
            bodySummary: "Preview unavailable",
            curlCommand: nil,
            context: nil,
            errorMessage: message
        )
    }

    var headerSummary: String {
        guard !headers.isEmpty else {
            return "No headers"
        }
        return headers
            .prefix(3)
            .map { "\($0.key): \($0.value)" }
            .joined(separator: " · ")
    }
}

private enum ResolvedPreviewError: LocalizedError {
    case noEnvironment
    case invalidBodyMode

    var errorDescription: String? {
        switch self {
        case .noEnvironment:
            return "No environment selected."
        case .invalidBodyMode:
            return "Choose a valid case body mode."
        }
    }
}

private struct CaseSelection: Equatable {
    var requestID: APIRequest.ID?
    var caseID: RequestCase.ID?
}

private struct CaseActionTarget {
    let requestID: APIRequest.ID
    let caseID: RequestCase.ID
    let caseName: String
}

private struct HistorySaveTarget: Identifiable {
    let entry: RequestHistoryEntry

    var id: String {
        entry.id
    }
}

private struct HistoryDeletionTarget: Identifiable {
    let entry: RequestHistoryEntry

    var id: String {
        entry.id
    }
}

private struct HistoryPresentationModifier: ViewModifier {
    @Binding var historySaveTarget: HistorySaveTarget?
    @Binding var historyPendingDeletion: HistoryDeletionTarget?
    @Binding var isShowingClearHistoryAlert: Bool
    let saveHistoryAsCase: (RequestHistoryEntry, String, String) -> Bool
    let confirmHistoryDeletion: () -> Void
    let cancelHistoryDeletion: () -> Void
    let confirmClearHistory: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $historySaveTarget) { target in
                HistorySaveAsCaseSheet(
                    entry: target.entry,
                    save: { name, description in
                        saveHistoryAsCase(target.entry, name, description)
                    }
                )
            }
            .alert(
                "Delete History",
                isPresented: Binding(
                    get: { historyPendingDeletion != nil },
                    set: { isPresented in
                        if !isPresented {
                            historyPendingDeletion = nil
                        }
                    }
                )
            ) {
                Button("Delete", role: .destructive) {
                    confirmHistoryDeletion()
                }
                Button("Cancel", role: .cancel) {
                    cancelHistoryDeletion()
                }
            } message: {
                if let historyPendingDeletion {
                    Text("Delete this history entry from \(historyPendingDeletion.entry.createdAt)? This cannot be undone.")
                } else {
                    Text("Delete this history entry? This cannot be undone.")
                }
            }
            .alert("Clear History", isPresented: $isShowingClearHistoryAlert) {
                Button("Clear", role: .destructive) {
                    confirmClearHistory()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clear all visible history for this request? This cannot be undone.")
            }
    }
}

private struct EditableCaseDraft: Equatable {
    let sourceCaseID: RequestCase.ID
    var alias: String
    var name: String
    var description: String
    var variables: String
    var headerOverrides: String
    var bodyModeChoice: String
    var bodyOverride: String
    var isLocked: Bool

    init(requestCase: RequestCase) {
        self.sourceCaseID = requestCase.id
        self.alias = requestCase.alias
        self.name = requestCase.name
        self.description = requestCase.description
        self.variables = KeyValueParser.format(requestCase.variables)
        self.headerOverrides = KeyValueParser.format(requestCase.headerOverrides)
        self.bodyModeChoice = requestCase.bodyModeOverride?.rawValue ?? "inherit"
        self.bodyOverride = requestCase.bodyOverride
        self.isLocked = requestCase.isLocked
    }

    init(caseID: RequestCase.ID, draft: RequestCaseDraft) {
        self.sourceCaseID = caseID
        self.alias = draft.alias
        self.name = draft.name
        self.description = draft.description
        self.variables = KeyValueParser.format(draft.variables)
        self.headerOverrides = KeyValueParser.format(draft.headerOverrides)
        self.bodyModeChoice = draft.bodyModeOverride?.rawValue ?? "inherit"
        self.bodyOverride = draft.bodyOverride
        self.isLocked = draft.isLocked
    }

    func requestCaseDraft(asCopy: Bool, sourceCase: RequestCase, request: APIRequest) throws -> RequestCaseDraft {
        let bodyModeOverride: RequestBodyMode?
        if bodyModeChoice == "inherit" {
            bodyModeOverride = nil
        } else if let mode = RequestBodyMode(rawValue: bodyModeChoice) {
            bodyModeOverride = mode
        } else {
            throw ValidationError.invalidBodyMode
        }

        let resolvedAlias = asCopy && alias.trimmed == sourceCase.alias
            ? NewCaseSheet.copyAlias(for: sourceCase, in: request)
            : alias.trimmed
        let resolvedName = asCopy && name.trimmed == sourceCase.name
            ? NewCaseSheet.copyName(for: sourceCase, in: request)
            : name.trimmed

        guard !resolvedAlias.isEmpty, !resolvedName.isEmpty else {
            throw ValidationError.missingRequiredFields
        }

        return RequestCaseDraft(
            alias: resolvedAlias,
            name: resolvedName,
            description: description.trimmed,
            variables: try KeyValueParser.parse(variables),
            headerOverrides: try KeyValueParser.parse(headerOverrides),
            bodyModeOverride: bodyModeOverride,
            bodyOverride: bodyOverride,
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: isLocked
        )
    }

    enum ValidationError: LocalizedError {
        case invalidBodyMode
        case missingRequiredFields

        var errorDescription: String? {
            switch self {
            case .invalidBodyMode:
                return "Choose a valid body mode override."
            case .missingRequiredFields:
                return "Case name is required."
            }
        }
    }
}

private enum RequestEditorTab: String, CaseIterable, Identifiable {
    case params
    case headers
    case body
    case auth
    case aiNotes

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .params:
            return "Params"
        case .headers:
            return "Headers"
        case .body:
            return "Body"
        case .auth:
            return "Auth"
        case .aiNotes:
            return "AI Notes"
        }
    }
}

private struct CollectionDeletion {
    let id: APICollection.ID
    let name: String
    let requestCount: Int
}

private struct FolderDeletion {
    let id: RequestFolder.ID
    let name: String
    let requestCount: Int
}

private enum SidebarNameEdit: Identifiable {
    case createFolder(collectionID: APICollection.ID, parentFolderID: RequestFolder.ID?)
    case renameCollection(id: APICollection.ID, name: String)
    case renameFolder(id: RequestFolder.ID, name: String)

    var id: String {
        switch self {
        case .createFolder(let collectionID, let parentFolderID):
            return "create-folder-\(collectionID)-\(parentFolderID ?? "root")"
        case .renameCollection(let id, _):
            return "rename-collection-\(id)"
        case .renameFolder(let id, _):
            return "rename-folder-\(id)"
        }
    }

    var title: String {
        switch self {
        case .createFolder:
            return "New Folder"
        case .renameCollection:
            return "Rename Collection"
        case .renameFolder:
            return "Rename Folder"
        }
    }

    var label: String {
        switch self {
        case .createFolder, .renameFolder:
            return "Folder name"
        case .renameCollection:
            return "Collection name"
        }
    }

    var initialName: String {
        switch self {
        case .createFolder:
            return "New Folder"
        case .renameCollection(_, let name), .renameFolder(_, let name):
            return name
        }
    }
}

struct ShellView: View {
    let workspace: Workspace
    let createRequest: (RequestDraft) -> String?
    let createFolder: (APICollection.ID, RequestFolder.ID?, String) -> String?
    let updateCollectionName: (APICollection.ID, String) -> Bool
    let deleteCollection: (APICollection.ID) -> Bool
    let updateFolderName: (RequestFolder.ID, String) -> Bool
    let deleteFolder: (RequestFolder.ID) -> Bool
    let createCase: (RequestCaseDraft, APIRequest.ID) -> String?
    let updateRequest: (APIRequest.ID, RequestUpdateDraft) -> Bool
    let updateCase: (RequestCase.ID, RequestCaseDraft) -> Bool
    let deleteCase: (RequestCase.ID) -> Bool
    let updateEnvironment: (APIEnvironment.ID, [String: String]) -> Bool
    let createEnvironment: (String) -> APIEnvironment.ID?
    let updateEnvironmentDetails: (APIEnvironment.ID, EnvironmentUpdateDraft) -> Bool
    let deleteEnvironment: (APIEnvironment.ID) -> Bool
    let setDefaultEnvironment: (APIEnvironment.ID) -> Bool
    let recordHistory: (RequestHistoryDraft) -> String?
    let loadHistory: (APIRequest.ID, RequestCase.ID?) -> [RequestHistoryEntry]
    let deleteHistory: (RequestHistoryEntry.ID) -> Bool
    let clearHistory: (APIRequest.ID, RequestCase.ID?) -> Bool

    @State private var selectedRequestID: APIRequest.ID?
    @State private var selectedCaseID: RequestCase.ID?
    @State private var selectedEnvironmentID: APIEnvironment.ID?
    @State private var sidebarSearchText = ""
    @State private var historyEntries: [RequestHistoryEntry] = []
    @State private var requestDrafts: [APIRequest.ID: EditableCaseDraft] = [:]
    @State private var isHistorySidebarVisible = true
    @State private var sidebarWidth = APMDesign.sidebarWidth
    @State private var historySidebarWidth = APMDesign.historySidebarWidth
    @State private var requestPaneHeightOverride: CGFloat?
    @State private var activeSelection: CaseSelection
    @State private var pendingSelection: CaseSelection?
    @State private var pendingSelectionAction: (() -> Void)?
    @State private var casePendingDeletion: CaseActionTarget?
    @State private var historySaveTarget: HistorySaveTarget?
    @State private var historyPendingDeletion: HistoryDeletionTarget?
    @State private var isShowingClearHistoryAlert = false
    @State private var selectedHistoryID: RequestHistoryEntry.ID?
    @State private var isRestoringSelection = false
    @State private var isShowingUnsavedCaseAlert = false
    @State private var caseDraft: EditableCaseDraft?
    @State private var savedCaseDraft: EditableCaseDraft?
    @State private var caseDraftErrorMessage: String?
    @State private var isShowingNewRequest = false
    @State private var isShowingImportCurl = false
    @State private var isShowingNewCase = false
    @State private var isShowingEditRequest = false
    @State private var isShowingEnvironmentEditor = false
    @State private var sidebarNameEdit: SidebarNameEdit?
    @State private var collectionPendingDeletion: CollectionDeletion?
    @State private var folderPendingDeletion: FolderDeletion?
    @State private var newRequestCollectionID: APICollection.ID?
    @State private var newRequestFolderID: RequestFolder.ID?
    @State private var newRequestSuggestedTags: [String] = []
    @StateObject private var requestRunner = RequestRunner()

    init(
        workspace: Workspace,
        createRequest: @escaping (RequestDraft) -> String?,
        createFolder: @escaping (APICollection.ID, RequestFolder.ID?, String) -> String?,
        updateCollectionName: @escaping (APICollection.ID, String) -> Bool,
        deleteCollection: @escaping (APICollection.ID) -> Bool,
        updateFolderName: @escaping (RequestFolder.ID, String) -> Bool,
        deleteFolder: @escaping (RequestFolder.ID) -> Bool,
        createCase: @escaping (RequestCaseDraft, APIRequest.ID) -> String?,
        updateRequest: @escaping (APIRequest.ID, RequestUpdateDraft) -> Bool,
        updateCase: @escaping (RequestCase.ID, RequestCaseDraft) -> Bool,
        deleteCase: @escaping (RequestCase.ID) -> Bool,
        updateEnvironment: @escaping (APIEnvironment.ID, [String: String]) -> Bool,
        createEnvironment: @escaping (String) -> APIEnvironment.ID?,
        updateEnvironmentDetails: @escaping (APIEnvironment.ID, EnvironmentUpdateDraft) -> Bool,
        deleteEnvironment: @escaping (APIEnvironment.ID) -> Bool,
        setDefaultEnvironment: @escaping (APIEnvironment.ID) -> Bool,
        recordHistory: @escaping (RequestHistoryDraft) -> String?,
        loadHistory: @escaping (APIRequest.ID, RequestCase.ID?) -> [RequestHistoryEntry],
        deleteHistory: @escaping (RequestHistoryEntry.ID) -> Bool,
        clearHistory: @escaping (APIRequest.ID, RequestCase.ID?) -> Bool
    ) {
        self.workspace = workspace
        self.createRequest = createRequest
        self.createFolder = createFolder
        self.updateCollectionName = updateCollectionName
        self.deleteCollection = deleteCollection
        self.updateFolderName = updateFolderName
        self.deleteFolder = deleteFolder
        self.createCase = createCase
        self.updateRequest = updateRequest
        self.updateCase = updateCase
        self.deleteCase = deleteCase
        self.updateEnvironment = updateEnvironment
        self.createEnvironment = createEnvironment
        self.updateEnvironmentDetails = updateEnvironmentDetails
        self.deleteEnvironment = deleteEnvironment
        self.setDefaultEnvironment = setDefaultEnvironment
        self.recordHistory = recordHistory
        self.loadHistory = loadHistory
        self.deleteHistory = deleteHistory
        self.clearHistory = clearHistory
        let initialRequest = workspace.collections
            .flatMap(\.allRequests)
            .first { $0.alias == "echo.get" }
            ?? workspace.collections.first?.allRequests.first
        let initialSelection = CaseSelection(
            requestID: initialRequest?.id,
            caseID: nil
        )
        _selectedRequestID = State(initialValue: initialSelection.requestID)
        _selectedCaseID = State(initialValue: initialSelection.caseID)
        _activeSelection = State(initialValue: initialSelection)
        _selectedEnvironmentID = State(initialValue: workspace.environments.first(where: \.isDefault)?.id ?? workspace.environments.first?.id)
    }

    private var selectedRequest: APIRequest? {
        workspace.collections
            .flatMap(\.allRequests)
            .first { $0.id == selectedRequestID }
    }

    private var selectedEnvironment: APIEnvironment? {
        workspace.environments.first { $0.id == selectedEnvironmentID }
    }

    private var selectedSavedCase: RequestCase? {
        guard let selectedCaseID else {
            return nil
        }
        return selectedRequest?.cases.first { $0.id == selectedCaseID }
    }

    private var selectedCase: RequestCase? {
        guard let selectedRequest else {
            return nil
        }

        if let selectedSavedCase {
            return selectedSavedCase
        }

        let activeDraft = caseDraft?.sourceCaseID == draftID(for: selectedRequest.id) ? caseDraft : nil
        let draft = activeDraft ?? requestDrafts[selectedRequest.id] ?? defaultDraft(for: selectedRequest)
        return requestCase(from: draft, request: selectedRequest, isDraft: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeaderView(
                workspace: workspace,
                selectedRequest: selectedRequest,
                selectedCase: selectedCase,
                environments: workspace.environments,
                selectedEnvironmentID: $selectedEnvironmentID,
                searchText: $sidebarSearchText,
                isHistorySidebarVisible: $isHistorySidebarVisible,
                sidebarWidth: sidebarWidth,
                canCopyCurl: selectedRequest != nil && selectedCase != nil && selectedEnvironment != nil,
                addRequest: addRequestFromHeader,
                importCurl: importCurlFromHeader,
                editEnvironment: {
                    isShowingEnvironmentEditor = true
                },
                saveRequestName: saveSelectedRequestName,
                copyCurl: copySelectedCurlCommand
            )

            GeometryReader { proxy in
                let effectiveHistoryWidth = isHistorySidebarVisible ? clamped(historySidebarWidth, to: historyWidthRange(totalWidth: proxy.size.width, sidebarWidth: sidebarWidth)) : 0
                let effectiveSidebarWidth = clamped(sidebarWidth, to: sidebarWidthRange(totalWidth: proxy.size.width, historyWidth: effectiveHistoryWidth))
                let requestPaneHeightRange = requestPaneHeightRange(totalHeight: proxy.size.height)
                let defaultRequestPaneHeight = clamped(proxy.size.height * 0.52, to: requestPaneHeightRange)
                let requestPaneHeight = clamped(requestPaneHeightOverride ?? defaultRequestPaneHeight, to: requestPaneHeightRange)

                HStack(spacing: 0) {
                    SidebarView(
                        workspace: workspace,
                        searchText: $sidebarSearchText,
                        selectedRequestID: selectedRequestID,
                        selectedCaseID: selectedCaseID,
                        dirtyCaseID: isCaseDirty ? selectedCaseID : nil,
                        selectRequest: { request in
                            selectedRequestID = request.id
                            selectedCaseID = nil
                        },
                        selectCase: { request, requestCase in
                            selectedRequestID = request.id
                            selectedCaseID = requestCase.id
                        },
                        editCase: { request, requestCase in
                            editCaseFromSidebar(request: request, requestCase: requestCase)
                        },
                        duplicateCase: { request, requestCase in
                            duplicateCaseFromSidebar(request: request, requestCase: requestCase)
                        },
                        toggleCaseLock: { request, requestCase in
                            toggleCaseLock(request: request, requestCase: requestCase)
                        },
                        deleteCase: { request, requestCase in
                            requestCaseDeletion(request: request, requestCase: requestCase)
                        },
                        addRequest: { collectionID, folderID, suggestedTags in
                            newRequestCollectionID = collectionID
                            newRequestFolderID = folderID
                            newRequestSuggestedTags = suggestedTags
                            isShowingNewRequest = true
                        },
                        addFolder: { collectionID, parentFolderID in
                            sidebarNameEdit = .createFolder(collectionID: collectionID, parentFolderID: parentFolderID)
                        },
                        renameCollection: { collection in
                            sidebarNameEdit = .renameCollection(id: collection.id, name: collection.name)
                        },
                        deleteCollection: { collection in
                            collectionPendingDeletion = CollectionDeletion(
                                id: collection.id,
                                name: collection.name,
                                requestCount: collection.allRequests.count
                            )
                        },
                        renameFolder: { folder in
                            sidebarNameEdit = .renameFolder(id: folder.id, name: folder.name)
                        },
                        deleteFolder: { folder in
                            folderPendingDeletion = FolderDeletion(
                                id: folder.id,
                                name: folder.name,
                                requestCount: folder.allRequests.count
                            )
                        },
                        addCase: { request in
                            selectedRequestID = request.id
                            selectedCaseID = nil
                            isShowingNewCase = true
                        },
                        editRequest: { request in
                            selectedRequestID = request.id
                            selectedCaseID = nil
                            isShowingEditRequest = true
                        }
                    )
                    .frame(width: effectiveSidebarWidth)

                    VerticalResizeHandle(
                        value: Binding(
                            get: { effectiveSidebarWidth },
                            set: { self.sidebarWidth = $0 }
                        ),
                        range: sidebarWidthRange(totalWidth: proxy.size.width, historyWidth: effectiveHistoryWidth),
                        direction: 1,
                        accessibilityLabel: "Resize sidebar"
                    )

                    VStack(spacing: 0) {
                        Group {
                            if let request = selectedRequest {
                                RequestDetailView(
                                    request: request,
                                    environment: selectedEnvironment,
                                    caseDraft: $caseDraft,
                                    isDraftCase: selectedCaseID == nil,
                                    isCaseDirty: isCaseDirty,
                                    caseDraftErrorMessage: caseDraftErrorMessage,
                                    canSend: canSend,
                                    isSending: isSending,
                                    addCase: {
                                        isShowingNewCase = true
                                    },
                                    duplicateCase: {
                                        duplicateSelectedCase()
                                    },
                                    editRequest: {
                                        isShowingEditRequest = true
                                    },
                                    saveCase: {
                                        _ = saveSelectedCase()
                                    },
                                    discardCaseChanges: discardSelectedCaseChanges,
                                    saveCaseAsNew: {
                                        _ = saveSelectedCaseAsNew(selectNewCase: true)
                                    },
                                    saveRequestEdits: saveSelectedRequestEdits,
                                    saveRequestDescription: saveSelectedRequestDescription,
                                    sendRequest: {
                                        Task {
                                            await sendSelectedRequest()
                                        }
                                    }
                                )
                            } else {
                                ContentUnavailableView(
                                    "No Request Selected",
                                    systemImage: "tray",
                                    description: Text("Select a request from the sidebar.")
                                )
                                .background(APMDesign.bg)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: requestPaneHeight)

                        HorizontalResizeHandle(
                            value: Binding(
                                get: { requestPaneHeight },
                                set: { requestPaneHeightOverride = $0 }
                            ),
                            range: requestPaneHeightRange,
                            accessibilityLabel: "Resize response area"
                        )

                        ResponsePaneView(
                            request: selectedRequest,
                            requestCase: selectedCase,
                            environment: selectedEnvironment,
                            state: requestRunner.state,
                            historyEntries: historyEntries
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isHistorySidebarVisible {
                        VerticalResizeHandle(
                            value: Binding(
                                get: { effectiveHistoryWidth },
                                set: { historySidebarWidth = $0 }
                            ),
                            range: historyWidthRange(totalWidth: proxy.size.width, sidebarWidth: effectiveSidebarWidth),
                            direction: -1,
                            accessibilityLabel: "Resize history sidebar"
                        )

                        HistorySidebarView(
                            historyEntries: historyEntries,
                            selectedHistoryID: selectedHistoryID,
                            viewHistory: viewHistoryEntry,
                            restoreHistory: restoreHistoryToDraft,
                            saveHistoryAsCase: beginSaveHistoryAsCase,
                            deleteHistory: beginHistoryDeletion,
                            clearHistory: {
                                isShowingClearHistoryAlert = true
                            }
                        )
                        .frame(width: effectiveHistoryWidth)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .background(APMDesign.bg)
        .tint(APMDesign.accent)
        .accessibilityElement(children: .contain)
        .onAppear {
            loadDraftFromSelectedCase()
            reloadHistory()
        }
        .onChange(of: selectedRequestID) {
            handleSelectionChange()
        }
        .onChange(of: selectedCaseID) {
            handleSelectionChange()
        }
        .onChange(of: selectedEnvironmentID) {
            requestRunner.reset()
        }
        .onChange(of: workspace) {
            reconcileSelectionWithWorkspace()
        }
        .onChange(of: caseDraft) {
            if activeSelection.caseID == nil {
                persistActiveDraftIfNeeded()
            }
        }
        .sheet(isPresented: $isShowingNewRequest) {
            NewRequestSheet(
                collections: workspace.collections,
                defaultCollectionID: newRequestCollectionID,
                defaultFolderID: newRequestFolderID,
                suggestedTags: newRequestSuggestedTags,
                createRequest: createRequest,
                onCreated: { requestID in
                    selectedRequestID = requestID
                    selectedCaseID = nil
                    reloadHistory()
                }
            )
        }
        .sheet(isPresented: $isShowingImportCurl) {
            ImportCurlSheet(
                collections: workspace.collections,
                defaultCollectionID: newRequestCollectionID,
                defaultFolderID: newRequestFolderID,
                suggestedTags: newRequestSuggestedTags,
                createRequest: createRequest,
                createCase: createCase,
                onCreated: { requestID, caseID in
                    selectedRequestID = requestID
                    selectedCaseID = caseID
                    reloadHistory()
                }
            )
        }
        .sheet(isPresented: $isShowingNewCase) {
            if let selectedRequest {
                NewCaseSheet(
                    request: selectedRequest,
                    createCase: { draft in
                        createCase(draft, selectedRequest.id)
                    },
                    onCreated: { caseID in
                        selectedCaseID = caseID
                        reloadHistory()
                    }
                )
            }
        }
        .sheet(isPresented: $isShowingEditRequest) {
            if let selectedRequest {
                EditRequestSheet(
                    request: selectedRequest,
                    updateRequest: { draft in
                        updateRequest(selectedRequest.id, draft)
                    },
                    onUpdated: {
                        selectedRequestID = selectedRequest.id
                        reloadHistory()
                    }
                )
            }
        }
        .sheet(isPresented: $isShowingEnvironmentEditor) {
            EnvironmentVariablesSheet(
                environments: workspace.environments,
                selectedEnvironmentID: $selectedEnvironmentID,
                createEnvironment: createEnvironment,
                updateEnvironment: updateEnvironmentDetails,
                deleteEnvironment: deleteEnvironment,
                setDefaultEnvironment: setDefaultEnvironment,
                onChanged: {
                    requestRunner.reset()
                }
            )
        }
        .sheet(item: $sidebarNameEdit) { edit in
            NameEditSheet(
                title: edit.title,
                label: edit.label,
                initialName: edit.initialName,
                save: { name in
                    saveSidebarNameEdit(edit, name: name)
                }
            )
        }
        .modifier(historyPresentationModifier)
        .alert("Unsaved case changes", isPresented: $isShowingUnsavedCaseAlert) {
            Button("Save") {
                if saveSelectedCase() {
                    applyPendingSelection()
                }
            }
            Button("Save as New") {
                if saveSelectedCaseAsNew(selectNewCase: false) {
                    applyPendingSelection()
                }
            }
            Button("Discard", role: .destructive) {
                discardSelectedCaseChanges()
                applyPendingSelection()
            }
            Button("Cancel", role: .cancel) {
                pendingSelection = nil
                pendingSelectionAction = nil
            }
        } message: {
            Text("Save, discard, or save the edited values as a new case before leaving this case.")
        }
        .alert(
            "Delete Case",
            isPresented: Binding(
                get: { casePendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        casePendingDeletion = nil
                    }
                }
            )
        ) {
            Button("Delete", role: .destructive) {
                confirmCaseDeletion()
            }
            Button("Cancel", role: .cancel) {
                casePendingDeletion = nil
            }
        } message: {
            if let casePendingDeletion {
                Text("Delete \"\(casePendingDeletion.caseName)\"? This cannot be undone.")
            } else {
                Text("Delete this case? This cannot be undone.")
            }
        }
        .alert(
            "Delete Collection",
            isPresented: Binding(
                get: { collectionPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        collectionPendingDeletion = nil
                    }
                }
            )
        ) {
            Button("Delete", role: .destructive) {
                confirmCollectionDeletion()
            }
            Button("Cancel", role: .cancel) {
                collectionPendingDeletion = nil
            }
        } message: {
            if let collectionPendingDeletion {
                Text("Delete \"\(collectionPendingDeletion.name)\" and its \(collectionPendingDeletion.requestCount) requests? This cannot be undone.")
            } else {
                Text("Delete this collection? This cannot be undone.")
            }
        }
        .alert(
            "Delete Folder",
            isPresented: Binding(
                get: { folderPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        folderPendingDeletion = nil
                    }
                }
            )
        ) {
            Button("Delete", role: .destructive) {
                confirmFolderDeletion()
            }
            Button("Cancel", role: .cancel) {
                folderPendingDeletion = nil
            }
        } message: {
            if let folderPendingDeletion {
                Text("Delete \"\(folderPendingDeletion.name)\"? Its \(folderPendingDeletion.requestCount) requests will move to the collection root.")
            } else {
                Text("Delete this folder? Requests will move to the collection root.")
            }
        }
    }

    private var environmentPicker: some View {
        Picker("Environment", selection: $selectedEnvironmentID) {
            ForEach(workspace.environments) { environment in
                Text(environment.name).tag(Optional(environment.id))
            }
        }
        .pickerStyle(.menu)
        .frame(width: 180)
    }

    private var sendButton: some View {
        Button {
            Task {
                await sendSelectedRequest()
            }
        } label: {
            if case .sending = requestRunner.state {
                Label("Sending", systemImage: "hourglass")
            } else {
                Label("Send", systemImage: "paperplane.fill")
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canSend)
    }

    private var isCaseDirty: Bool {
        guard selectedCaseID != nil else {
            return false
        }
        guard let caseDraft, let savedCaseDraft else {
            return false
        }
        return caseDraft != savedCaseDraft
    }

    private var canSend: Bool {
        selectedRequest != nil && selectedCase != nil && selectedEnvironment != nil
    }

    private var isSending: Bool {
        if case .sending = requestRunner.state {
            return true
        }
        return false
    }

    private var historyPresentationModifier: HistoryPresentationModifier {
        HistoryPresentationModifier(
            historySaveTarget: $historySaveTarget,
            historyPendingDeletion: $historyPendingDeletion,
            isShowingClearHistoryAlert: $isShowingClearHistoryAlert,
            saveHistoryAsCase: saveHistoryAsCase,
            confirmHistoryDeletion: confirmHistoryDeletion,
            cancelHistoryDeletion: {
                historyPendingDeletion = nil
            },
            confirmClearHistory: confirmClearHistory
        )
    }

    private func addRequestFromHeader() {
        let context = requestCreationContext()
        newRequestCollectionID = context.collectionID
        newRequestFolderID = context.folderID
        newRequestSuggestedTags = context.suggestedTags
        isShowingNewRequest = true
    }

    private func importCurlFromHeader() {
        let context = requestCreationContext()
        newRequestCollectionID = context.collectionID
        newRequestFolderID = context.folderID
        newRequestSuggestedTags = context.suggestedTags
        isShowingImportCurl = true
    }

    private func requestCreationContext() -> (collectionID: APICollection.ID?, folderID: RequestFolder.ID?, suggestedTags: [String]) {
        guard let selectedRequest else {
            return (workspace.collections.first?.id, nil, [])
        }

        for collection in workspace.collections {
            guard collection.allRequests.contains(where: { $0.id == selectedRequest.id }) else {
                continue
            }

            let folder = collection.folder(containingRequestID: selectedRequest.id)

            return (collection.id, folder?.id, folder?.suggestedTags ?? [])
        }

        return (workspace.collections.first?.id, nil, [])
    }

    private func saveSidebarNameEdit(_ edit: SidebarNameEdit, name: String) -> Bool {
        let trimmedName = name.trimmed
        guard !trimmedName.isEmpty else {
            return false
        }

        switch edit {
        case .createFolder(let collectionID, let parentFolderID):
            return createFolder(collectionID, parentFolderID, trimmedName) != nil
        case .renameCollection(let id, _):
            return updateCollectionName(id, trimmedName)
        case .renameFolder(let id, _):
            return updateFolderName(id, trimmedName)
        }
    }

    private func confirmCollectionDeletion() {
        guard let deletion = collectionPendingDeletion else {
            return
        }

        if deleteCollection(deletion.id) {
            collectionPendingDeletion = nil
            reconcileSelectionWithWorkspace()
        }
    }

    private func confirmFolderDeletion() {
        guard let deletion = folderPendingDeletion else {
            return
        }

        if deleteFolder(deletion.id) {
            folderPendingDeletion = nil
            reconcileSelectionWithWorkspace()
        }
    }

    private func reconcileSelectionWithWorkspace() {
        if let selectedEnvironmentID,
           !workspace.environments.contains(where: { $0.id == selectedEnvironmentID }) {
            self.selectedEnvironmentID = workspace.environments.first(where: \.isDefault)?.id ?? workspace.environments.first?.id
            requestRunner.reset()
        } else if selectedEnvironmentID == nil {
            selectedEnvironmentID = workspace.environments.first(where: \.isDefault)?.id ?? workspace.environments.first?.id
        }

        guard let selectedRequestID else {
            selectFirstAvailableRequestIfNeeded()
            return
        }

        guard let request = workspace.allRequests.first(where: { $0.id == selectedRequestID }) else {
            self.selectedRequestID = nil
            selectedCaseID = nil
            selectFirstAvailableRequestIfNeeded()
            return
        }

        if let selectedCaseID, !request.cases.contains(where: { $0.id == selectedCaseID }) {
            self.selectedCaseID = nil
        }
    }

    private func selectFirstAvailableRequestIfNeeded() {
        guard selectedRequestID == nil else {
            return
        }

        if let firstRequest = workspace.collections.first?.allRequests.first {
            selectedRequestID = firstRequest.id
            selectedCaseID = nil
        }
    }

    private func copySelectedCurlCommand() -> Bool {
        guard let selectedRequest, let selectedCase, let selectedEnvironment else {
            NSSound.beep()
            return false
        }

        do {
            let plan = try RequestResolver.resolve(
                request: selectedRequest,
                requestCase: selectedCase,
                environment: selectedEnvironment
            )
            let command = CurlCommandBuilder.command(for: plan)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            return true
        } catch {
            NSSound.beep()
            return false
        }
    }

    private func draftID(for requestID: APIRequest.ID) -> RequestCase.ID {
        "draft_\(requestID)"
    }

    private func defaultDraft(for request: APIRequest) -> EditableCaseDraft {
        if let existingDraft = requestDrafts[request.id] {
            return existingDraft
        }

        let base = request.defaultCase
        let draft = RequestCaseDraft(
            alias: "draft",
            name: "Draft",
            description: base?.description ?? "",
            variables: base?.variables ?? [:],
            headerOverrides: base?.headerOverrides ?? [:],
            bodyModeOverride: base?.bodyModeOverride,
            bodyOverride: base?.bodyOverride ?? "",
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: false
        )
        return EditableCaseDraft(caseID: draftID(for: request.id), draft: draft)
    }

    private func requestCase(from draft: EditableCaseDraft, request: APIRequest, isDraft: Bool) -> RequestCase? {
        let bodyModeOverride: RequestBodyMode?
        if draft.bodyModeChoice == "inherit" {
            bodyModeOverride = nil
        } else if let mode = RequestBodyMode(rawValue: draft.bodyModeChoice) {
            bodyModeOverride = mode
        } else {
            return nil
        }

        guard let variables = try? KeyValueParser.parse(draft.variables),
              let headerOverrides = try? KeyValueParser.parse(draft.headerOverrides) else {
            return nil
        }

        return RequestCase(
            id: isDraft ? draftID(for: request.id) : draft.sourceCaseID,
            alias: draft.alias.trimmed.isEmpty ? "draft" : draft.alias.trimmed,
            name: draft.name.trimmed.isEmpty ? "Draft" : draft.name.trimmed,
            description: draft.description.trimmed,
            variables: variables,
            headerOverrides: headerOverrides,
            bodyModeOverride: bodyModeOverride,
            bodyOverride: draft.bodyOverride,
            expectedNotes: "",
            safetyOverride: nil,
            isDefault: isDraft,
            isFavorite: false,
            isLocked: draft.isLocked
        )
    }

    private func persistActiveDraftIfNeeded() {
        guard activeSelection.caseID == nil,
              let requestID = activeSelection.requestID,
              let caseDraft else {
            return
        }

        requestDrafts[requestID] = caseDraft
    }

    private func createCaseFromDraft(
        _ editableDraft: EditableCaseDraft,
        request: APIRequest,
        selectNewCase: Bool,
        aliasBase: String? = nil,
        nameFallback: String? = nil
    ) -> Bool {
        guard let sourceCase = requestCase(from: editableDraft, request: request, isDraft: true) else {
            caseDraftErrorMessage = "Fix invalid draft variables or headers before saving."
            return false
        }

        do {
            var draft = try editableDraft.requestCaseDraft(
                asCopy: false,
                sourceCase: sourceCase,
                request: request
            )
            let proposedAlias = aliasBase ?? draft.alias
            draft.alias = uniqueCaseAlias(
                base: proposedAlias == "draft" ? "draft-case" : proposedAlias,
                in: request
            )
            if draft.name == "Draft", let nameFallback {
                draft.name = nameFallback
            }
            draft.isLocked = false

            guard let caseID = createCase(draft, request.id) else {
                caseDraftErrorMessage = "Could not save draft as a case."
                return false
            }

            caseDraftErrorMessage = nil
            if selectNewCase {
                let savedDraft = EditableCaseDraft(caseID: caseID, draft: draft)
                isRestoringSelection = true
                selectedRequestID = request.id
                selectedCaseID = caseID
                isRestoringSelection = false
                commitSelection(CaseSelection(requestID: request.id, caseID: caseID))
                caseDraft = savedDraft
                savedCaseDraft = savedDraft
            }
            return true
        } catch {
            caseDraftErrorMessage = error.localizedDescription
            return false
        }
    }

    private func uniqueCaseAlias(base: String, in request: APIRequest) -> String {
        let normalized = base
            .trimmed
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-._"))
        let resolvedBase = normalized.isEmpty ? "case" : normalized
        let existingAliases = Set(request.cases.map(\.alias))
        guard existingAliases.contains(resolvedBase) else {
            return resolvedBase
        }

        var index = 2
        while existingAliases.contains("\(resolvedBase)-\(index)") {
            index += 1
        }
        return "\(resolvedBase)-\(index)"
    }

    private func restoreHistoryToDraft(_ entry: RequestHistoryEntry) {
        let selection = CaseSelection(requestID: entry.requestID, caseID: nil)
        if activeSelection != selection, isCaseDirty {
            pendingSelection = selection
            pendingSelectionAction = {
                applyHistorySnapshot(entry)
            }
            restoreActiveSelection()
            isShowingUnsavedCaseAlert = true
            return
        }

        persistActiveDraftIfNeeded()
        isRestoringSelection = true
        selectedRequestID = entry.requestID
        selectedCaseID = nil
        isRestoringSelection = false
        commitSelection(selection)
        applyHistorySnapshot(entry)
    }

    private func applyHistorySnapshot(_ entry: RequestHistoryEntry) {
        guard let request = workspace.collections
            .flatMap(\.allRequests)
            .first(where: { $0.id == entry.requestID }) else {
            return
        }

        if let environmentID = entry.environmentID {
            selectedEnvironmentID = environmentID
        }

        let draft = editableDraft(from: entry, request: request)
        requestDrafts[request.id] = draft
        caseDraft = draft
        savedCaseDraft = draft
        requestRunner.showHistory(entry)
        reloadHistory()
    }

    private func viewHistoryEntry(_ entry: RequestHistoryEntry) {
        guard workspace.allRequests.contains(where: { $0.id == entry.requestID }) else {
            return
        }

        if selectedRequestID != entry.requestID {
            isRestoringSelection = true
            selectedRequestID = entry.requestID
            selectedCaseID = entry.caseID
            isRestoringSelection = false
            commitSelection(CaseSelection(requestID: entry.requestID, caseID: entry.caseID))
        }

        if let environmentID = entry.environmentID,
           workspace.environments.contains(where: { $0.id == environmentID }) {
            selectedEnvironmentID = environmentID
        }

        selectedHistoryID = entry.id
        requestRunner.showHistory(entry)
    }

    private func beginSaveHistoryAsCase(_ entry: RequestHistoryEntry) {
        historySaveTarget = HistorySaveTarget(entry: entry)
    }

    private func saveHistoryAsCase(_ entry: RequestHistoryEntry, name: String, description: String) -> Bool {
        guard let request = workspace.collections
            .flatMap(\.allRequests)
            .first(where: { $0.id == entry.requestID }) else {
            return false
        }

        var draft = editableDraft(from: entry, request: request)
        draft.name = name.trimmed
        draft.description = description.trimmed
        let shortID = entry.id.replacingOccurrences(of: "hist_", with: "").prefix(8)
        return createCaseFromDraft(
            draft,
            request: request,
            selectNewCase: true,
            aliasBase: "history-\(shortID)",
            nameFallback: name.trimmed.isEmpty ? "History \(shortID)" : name.trimmed
        )
    }

    private func beginHistoryDeletion(_ entry: RequestHistoryEntry) {
        historyPendingDeletion = HistoryDeletionTarget(entry: entry)
    }

    private func confirmHistoryDeletion() {
        guard let target = historyPendingDeletion else {
            return
        }

        if deleteHistory(target.entry.id) {
            historyPendingDeletion = nil
            if selectedHistoryID == target.entry.id {
                selectedHistoryID = nil
                requestRunner.reset()
            }
            reloadHistory()
        }
    }

    private func confirmClearHistory() {
        guard let selectedRequest else {
            return
        }

        if clearHistory(selectedRequest.id, nil) {
            selectedHistoryID = nil
            requestRunner.reset()
            reloadHistory()
        }
    }

    private func editableDraft(from entry: RequestHistoryEntry, request: APIRequest) -> EditableCaseDraft {
        let fallback = defaultDraft(for: request)
        let draft = RequestCaseDraft(
            alias: "draft",
            name: "Draft",
            description: entry.caseDescription?.trimmed.isEmpty == false
                ? entry.caseDescription ?? ""
                : fallback.description,
            variables: entry.caseVariables.isEmpty ? (try? KeyValueParser.parse(fallback.variables)) ?? [:] : entry.caseVariables,
            headerOverrides: entry.caseHeaderOverrides.isEmpty ? (try? KeyValueParser.parse(fallback.headerOverrides)) ?? [:] : entry.caseHeaderOverrides,
            bodyModeOverride: fallback.bodyModeChoice == "inherit" ? nil : RequestBodyMode(rawValue: fallback.bodyModeChoice),
            bodyOverride: fallback.bodyOverride,
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: false
        )
        return EditableCaseDraft(caseID: draftID(for: request.id), draft: draft)
    }

    private func handleSelectionChange() {
        guard !isRestoringSelection else {
            return
        }

        let nextSelection = CaseSelection(requestID: selectedRequestID, caseID: selectedCaseID)
        guard nextSelection != activeSelection else {
            return
        }

        if isCaseDirty {
            pendingSelection = nextSelection
            pendingSelectionAction = nil
            restoreActiveSelection()
            isShowingUnsavedCaseAlert = true
            return
        }

        commitSelection(nextSelection)
    }

    private func restoreActiveSelection() {
        isRestoringSelection = true
        selectedRequestID = activeSelection.requestID
        selectedCaseID = activeSelection.caseID
        isRestoringSelection = false
    }

    private func commitSelection(_ selection: CaseSelection) {
        persistActiveDraftIfNeeded()
        activeSelection = selection
        selectedHistoryID = nil
        requestRunner.reset()
        reloadHistory()
        loadDraftFromSelectedCase()
    }

    private func applyPendingSelection() {
        guard let pendingSelection else {
            return
        }

        let action = pendingSelectionAction
        self.pendingSelection = nil
        pendingSelectionAction = nil
        isRestoringSelection = true
        selectedRequestID = pendingSelection.requestID
        selectedCaseID = pendingSelection.caseID
        isRestoringSelection = false
        commitSelection(pendingSelection)
        action?()
    }

    private func selectCaseForAction(
        request: APIRequest,
        requestCase: RequestCase,
        action: (() -> Void)? = nil
    ) {
        let selection = CaseSelection(requestID: request.id, caseID: requestCase.id)
        if selection != activeSelection, isCaseDirty {
            pendingSelection = selection
            pendingSelectionAction = action
            restoreActiveSelection()
            isShowingUnsavedCaseAlert = true
            return
        }

        isRestoringSelection = true
        selectedRequestID = request.id
        selectedCaseID = requestCase.id
        isRestoringSelection = false
        commitSelection(selection)
        action?()
    }

    private func loadDraftFromSelectedCase() {
        if let selectedRequest, selectedCaseID == nil {
            let draft = requestDrafts[selectedRequest.id] ?? defaultDraft(for: selectedRequest)
            caseDraft = draft
            savedCaseDraft = draft
        } else if let selectedSavedCase {
            let draft = EditableCaseDraft(requestCase: selectedSavedCase)
            caseDraft = draft
            savedCaseDraft = draft
        } else {
            caseDraft = nil
            savedCaseDraft = nil
        }
        caseDraftErrorMessage = nil
    }

    private func saveSelectedCase() -> Bool {
        guard let selectedRequest, let caseDraft else {
            return false
        }

        guard let selectedSavedCase else {
            return createCaseFromDraft(caseDraft, request: selectedRequest, selectNewCase: true)
        }

        do {
            let draft = try caseDraft.requestCaseDraft(
                asCopy: false,
                sourceCase: selectedSavedCase,
                request: selectedRequest
            )
            guard updateCase(selectedSavedCase.id, draft) else {
                caseDraftErrorMessage = "Could not save case."
                return false
            }
            let savedDraft = EditableCaseDraft(caseID: selectedSavedCase.id, draft: draft)
            self.caseDraft = savedDraft
            savedCaseDraft = savedDraft
            caseDraftErrorMessage = nil
            reloadHistory()
            return true
        } catch {
            caseDraftErrorMessage = error.localizedDescription
            return false
        }
    }

    private func discardSelectedCaseChanges() {
        loadDraftFromSelectedCase()
    }

    private func saveSelectedCaseAsNew(selectNewCase: Bool) -> Bool {
        guard let selectedRequest, let caseDraft else {
            return false
        }

        if selectedCaseID == nil {
            return createCaseFromDraft(caseDraft, request: selectedRequest, selectNewCase: selectNewCase)
        }

        guard let selectedSavedCase else {
            return false
        }

        do {
            let draft = try caseDraft.requestCaseDraft(
                asCopy: true,
                sourceCase: selectedSavedCase,
                request: selectedRequest
            )
            guard let caseID = createCase(draft, selectedRequest.id) else {
                caseDraftErrorMessage = "Could not create case."
                return false
            }

            caseDraftErrorMessage = nil
            if selectNewCase {
                pendingSelection = nil
                let savedDraft = EditableCaseDraft(caseID: caseID, draft: draft)
                isRestoringSelection = true
                selectedCaseID = caseID
                isRestoringSelection = false
                commitSelection(CaseSelection(requestID: selectedRequest.id, caseID: caseID))
                self.caseDraft = savedDraft
                savedCaseDraft = savedDraft
            }
            return true
        } catch {
            caseDraftErrorMessage = error.localizedDescription
            return false
        }
    }

    private func duplicateSelectedCase() {
        guard let selectedRequest, let selectedCase else {
            return
        }

        var draft: RequestCaseDraft
        do {
            if let caseDraft {
                draft = try caseDraft.requestCaseDraft(
                    asCopy: true,
                    sourceCase: selectedCase,
                    request: selectedRequest
                )
            } else {
                draft = RequestCaseDraft(
                    alias: NewCaseSheet.copyAlias(for: selectedCase, in: selectedRequest),
                    name: NewCaseSheet.copyName(for: selectedCase, in: selectedRequest),
                    description: selectedCase.description,
                    variables: selectedCase.variables,
                    headerOverrides: selectedCase.headerOverrides,
                    bodyModeOverride: selectedCase.bodyModeOverride,
                    bodyOverride: selectedCase.bodyOverride,
                    expectedNotes: "",
                    safetyOverride: nil,
                    isFavorite: false,
                    isLocked: false
                )
            }
        } catch {
            caseDraftErrorMessage = error.localizedDescription
            return
        }
        draft.isLocked = false

        guard let caseID = createCase(draft, selectedRequest.id) else {
            caseDraftErrorMessage = "Could not duplicate case."
            return
        }

        let savedDraft = EditableCaseDraft(caseID: caseID, draft: draft)
        isRestoringSelection = true
        selectedCaseID = caseID
        isRestoringSelection = false
        commitSelection(CaseSelection(requestID: selectedRequest.id, caseID: caseID))
        caseDraft = savedDraft
        savedCaseDraft = savedDraft
        caseDraftErrorMessage = nil
    }

    private func editCaseFromSidebar(request: APIRequest, requestCase: RequestCase) {
        selectCaseForAction(request: request, requestCase: requestCase) {
            if caseDraft?.isLocked == true {
                caseDraft?.isLocked = false
            }
        }
    }

    private func duplicateCaseFromSidebar(request: APIRequest, requestCase: RequestCase) {
        selectCaseForAction(request: request, requestCase: requestCase) {
            duplicateSelectedCase()
        }
    }

    private func toggleCaseLock(request: APIRequest, requestCase: RequestCase) {
        if activeSelection == CaseSelection(requestID: request.id, caseID: requestCase.id), isCaseDirty {
            caseDraft?.isLocked.toggle()
            return
        }

        var draft = requestCaseDraft(from: requestCase)
        draft.isLocked.toggle()
        guard updateCase(requestCase.id, draft) else {
            caseDraftErrorMessage = "Could not update case lock."
            return
        }

        if activeSelection == CaseSelection(requestID: request.id, caseID: requestCase.id) {
            let savedDraft = EditableCaseDraft(caseID: requestCase.id, draft: draft)
            caseDraft = savedDraft
            savedCaseDraft = savedDraft
        }
        caseDraftErrorMessage = nil
    }

    private func requestCaseDeletion(request: APIRequest, requestCase: RequestCase) {
        guard request.cases.count > 1 else {
            selectCaseForAction(request: request, requestCase: requestCase)
            caseDraftErrorMessage = "A request must keep at least one case."
            return
        }

        casePendingDeletion = CaseActionTarget(
            requestID: request.id,
            caseID: requestCase.id,
            caseName: requestCase.name
        )
    }

    private func confirmCaseDeletion() {
        guard let target = casePendingDeletion,
              let request = workspace.collections
                .flatMap(\.allRequests)
                .first(where: { $0.id == target.requestID }) else {
            casePendingDeletion = nil
            return
        }

        let nextCaseID = request.cases.first(where: { $0.id != target.caseID })?.id
        let deletedActiveCase = activeSelection == CaseSelection(requestID: target.requestID, caseID: target.caseID)

        guard deleteCase(target.caseID) else {
            caseDraftErrorMessage = "Could not delete case."
            casePendingDeletion = nil
            return
        }

        casePendingDeletion = nil
        if deletedActiveCase {
            let nextSelection = CaseSelection(requestID: target.requestID, caseID: nextCaseID)
            isRestoringSelection = true
            selectedRequestID = nextSelection.requestID
            selectedCaseID = nextSelection.caseID
            isRestoringSelection = false
            commitSelection(nextSelection)
        } else {
            reloadHistory()
        }
    }

    private func requestCaseDraft(from requestCase: RequestCase) -> RequestCaseDraft {
        RequestCaseDraft(
            alias: requestCase.alias,
            name: requestCase.name,
            description: requestCase.description,
            variables: requestCase.variables,
            headerOverrides: requestCase.headerOverrides,
            bodyModeOverride: requestCase.bodyModeOverride,
            bodyOverride: requestCase.bodyOverride,
            expectedNotes: "",
            safetyOverride: nil,
            isFavorite: false,
            isLocked: requestCase.isLocked
        )
    }

    private func saveSelectedRequestName(_ name: String) -> String? {
        guard let selectedRequest else {
            return "No request selected."
        }

        let trimmedName = name.trimmed
        guard !trimmedName.isEmpty else {
            return "Request name is required."
        }

        return saveSelectedRequestMetadata(
            request: selectedRequest,
            name: trimmedName,
            description: selectedRequest.description
        )
    }

    private func saveSelectedRequestDescription(_ description: String) -> String? {
        guard let selectedRequest else {
            return "No request selected."
        }

        return saveSelectedRequestMetadata(
            request: selectedRequest,
            name: selectedRequest.name,
            description: description.trimmed
        )
    }

    private func saveSelectedRequestMetadata(
        request selectedRequest: APIRequest,
        name: String,
        description: String
    ) -> String? {
        if name == selectedRequest.name, description == selectedRequest.description {
            return nil
        }

        let draft = RequestUpdateDraft(
            alias: selectedRequest.alias,
            name: name,
            description: description,
            method: selectedRequest.method,
            urlTemplate: selectedRequest.urlTemplate,
            auth: selectedRequest.auth,
            headers: selectedRequest.headers,
            bodyMode: selectedRequest.bodyMode,
            bodyTemplate: selectedRequest.bodyTemplate,
            tags: selectedRequest.tags,
            safetyLevel: .safeRead,
            aiSummary: selectedRequest.aiSummary
        )

        guard updateRequest(selectedRequest.id, draft) else {
            return "Could not save request."
        }

        reloadHistory()
        return nil
    }

    private func saveSelectedRequestEdits(
        method: HTTPMethod,
        urlTemplate: String,
        headers: [String: String],
        bodyMode: RequestBodyMode,
        bodyTemplate: String,
        auth: RequestAuth
    ) -> String? {
        guard let selectedRequest else {
            return "No request selected."
        }

        let trimmedURL = urlTemplate.trimmed
        guard !trimmedURL.isEmpty else {
            return "Request URL is required."
        }

        let draft = RequestUpdateDraft(
            alias: selectedRequest.alias,
            name: selectedRequest.name,
            description: selectedRequest.description,
            method: method,
            urlTemplate: trimmedURL,
            auth: auth,
            headers: headers,
            bodyMode: bodyMode,
            bodyTemplate: bodyTemplate,
            tags: selectedRequest.tags,
            safetyLevel: .safeRead,
            aiSummary: selectedRequest.aiSummary
        )

        guard updateRequest(selectedRequest.id, draft) else {
            return "Could not save request edits."
        }

        reloadHistory()
        return nil
    }

    private func sendSelectedRequest() async {
        guard let selectedRequest, let selectedCase, let selectedEnvironment else {
            return
        }

        if let historyDraft = await requestRunner.send(
            request: selectedRequest,
            requestCase: selectedCase,
            environment: selectedEnvironment
        ) {
            selectedHistoryID = nil
            _ = recordHistory(historyDraft)
            reloadHistory()
        }
    }

    private func sidebarWidthRange(totalWidth: CGFloat, historyWidth: CGFloat) -> ClosedRange<CGFloat> {
        let upperLimit = totalWidth - historyWidth - APMDesign.minimumMainWidth
        let upperBound = max(APMDesign.sidebarWidthRange.lowerBound, min(APMDesign.sidebarWidthRange.upperBound, upperLimit))
        return APMDesign.sidebarWidthRange.lowerBound...upperBound
    }

    private func historyWidthRange(totalWidth: CGFloat, sidebarWidth: CGFloat) -> ClosedRange<CGFloat> {
        let upperLimit = totalWidth - sidebarWidth - APMDesign.minimumMainWidth
        let upperBound = max(APMDesign.historySidebarWidthRange.lowerBound, min(APMDesign.historySidebarWidthRange.upperBound, upperLimit))
        return APMDesign.historySidebarWidthRange.lowerBound...upperBound
    }

    private func requestPaneHeightRange(totalHeight: CGFloat) -> ClosedRange<CGFloat> {
        let lowerBound = min(CGFloat(320), max(CGFloat(240), totalHeight - 180))
        let upperLimit = totalHeight - 160
        let upperBound = max(lowerBound, min(CGFloat(560), upperLimit))
        return lowerBound...upperBound
    }

    private func reloadHistory() {
        guard let selectedRequest else {
            historyEntries = []
            selectedHistoryID = nil
            return
        }

        historyEntries = loadHistory(selectedRequest.id, nil)
        if let selectedHistoryID,
           !historyEntries.contains(where: { $0.id == selectedHistoryID }) {
            self.selectedHistoryID = nil
        }
    }
}

private struct VerticalResizeHandle: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let direction: CGFloat
    let accessibilityLabel: String

    var body: some View {
        ZStack {
            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1)
            NativeResizeHandle(
                value: $value,
                range: range,
                axis: .horizontal,
                direction: direction,
                accessibilityLabel: accessibilityLabel
            )
        }
        .frame(width: 9)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct HorizontalResizeHandle: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let accessibilityLabel: String

    var body: some View {
        ZStack {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
            NativeResizeHandle(
                value: $value,
                range: range,
                axis: .vertical,
                direction: -1,
                accessibilityLabel: accessibilityLabel
            )
        }
        .frame(height: 9)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct NativeResizeHandle: NSViewRepresentable {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let axis: ResizeHandleAxis
    let direction: CGFloat
    let accessibilityLabel: String

    func makeNSView(context: Context) -> ResizeHandleNSView {
        let view = ResizeHandleNSView()
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        update(view)
        return view
    }

    func updateNSView(_ nsView: ResizeHandleNSView, context: Context) {
        update(nsView)
    }

    private func update(_ view: ResizeHandleNSView) {
        view.value = value
        view.range = range
        view.axis = axis
        view.direction = direction
        view.accessibilityLabelText = accessibilityLabel
        view.onValueChanged = { nextValue in
            value = nextValue
        }
    }
}

private final class ResizeHandleNSView: NSView {
    var value: CGFloat = 0
    var range: ClosedRange<CGFloat> = 0...0
    var axis: ResizeHandleAxis = .horizontal {
        didSet {
            window?.invalidateCursorRects(for: self)
        }
    }
    var direction: CGFloat = 1
    var accessibilityLabelText: String = ""
    var onValueChanged: ((CGFloat) -> Void)?

    private var dragStartValue: CGFloat?
    private var dragStartLocation: NSPoint?

    override var acceptsFirstResponder: Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cursor)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        window?.invalidateCursorRects(for: self)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragStartValue = value
        dragStartLocation = event.locationInWindow
        cursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStartValue, let dragStartLocation else {
            return
        }

        let delta: CGFloat
        switch axis {
        case .horizontal:
            delta = event.locationInWindow.x - dragStartLocation.x
        case .vertical:
            delta = event.locationInWindow.y - dragStartLocation.y
        }

        let nextValue = clamped(dragStartValue + delta * direction, to: range)
        value = nextValue
        onValueChanged?(nextValue)
        cursor.set()
    }

    override func mouseUp(with event: NSEvent) {
        dragStartValue = nil
        dragStartLocation = nil
        cursor.set()
    }

    override func mouseEntered(with event: NSEvent) {
        cursor.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor.set()
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .splitter
    }

    override func accessibilityLabel() -> String? {
        accessibilityLabelText
    }

    private var cursor: NSCursor {
        switch axis {
        case .horizontal:
            return .resizeLeftRight
        case .vertical:
            return .resizeUpDown
        }
    }
}

private struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragRegionNSView {
        WindowDragRegionNSView()
    }

    func updateNSView(_ nsView: WindowDragRegionNSView, context: Context) {}
}

private final class WindowDragRegionNSView: NSView {
    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

private enum CopyCurlFeedback: Equatable {
    case idle
    case copied
    case failed
}

private struct InlineEditableText: View {
    let text: String
    let placeholder: String
    let font: Font
    let displayForeground: Color
    var height: CGFloat = 24
    let submit: (String) -> String?

    @State private var draft = ""
    @State private var isEditing = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField(placeholder, text: $draft)
                    .font(font)
                    .foregroundStyle(APMDesign.ink)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 6)
                    .frame(height: height)
                    .background(APMDesign.card)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(errorMessage == nil ? APMDesign.accentLine : APMDesign.statusColor(500), lineWidth: 1)
                    }
                    .focused($isFocused)
                    .onSubmit(commitDraft)
                    .onExitCommand(perform: cancelEditing)
                    .onChange(of: isFocused) { _, focused in
                        if !focused && isEditing {
                            commitDraft()
                        }
                    }
                    .help(errorMessage ?? "Return to save, Esc to cancel")
            } else {
                Text(displayText)
                    .font(font)
                    .foregroundStyle(text.trimmed.isEmpty ? APMDesign.ink4 : displayForeground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: height, alignment: .center)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2, perform: beginEditing)
                    .help("Double-click to edit")
            }
        }
        .onChange(of: text) { _, newValue in
            if !isEditing {
                draft = newValue
            }
        }
    }

    private var displayText: String {
        text.trimmed.isEmpty ? placeholder : text
    }

    private func beginEditing() {
        draft = text
        errorMessage = nil
        isEditing = true
        DispatchQueue.main.async {
            isFocused = true
        }
    }

    private func cancelEditing() {
        errorMessage = nil
        draft = text
        isEditing = false
        isFocused = false
    }

    private func commitDraft() {
        guard isEditing else {
            return
        }

        if let error = submit(draft) {
            errorMessage = error
            NSSound.beep()
            DispatchQueue.main.async {
                isFocused = true
            }
            return
        }

        errorMessage = nil
        isEditing = false
        isFocused = false
    }
}

private struct AppHeaderView: View {
    let workspace: Workspace
    let selectedRequest: APIRequest?
    let selectedCase: RequestCase?
    let environments: [APIEnvironment]
    @Binding var selectedEnvironmentID: APIEnvironment.ID?
    @Binding var searchText: String
    @Binding var isHistorySidebarVisible: Bool
    let sidebarWidth: CGFloat
    let canCopyCurl: Bool
    let addRequest: () -> Void
    let importCurl: () -> Void
    let editEnvironment: () -> Void
    let saveRequestName: (String) -> String?
    let copyCurl: () -> Bool
    @State private var copyCurlFeedback: CopyCurlFeedback = .idle

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
                .overlay(APMDesign.line)
            requestBar
            Divider()
                .overlay(APMDesign.line)
        }
        .tint(APMDesign.ink2)
        .background(APMDesign.panel)
    }

    private var topBar: some View {
        ZStack {
            Text(windowTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(APMDesign.ink3)
                .lineLimit(1)
        }
        .frame(height: 34)
        .background(WindowDragRegion())
        .overlay {
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: 150)
                    .allowsHitTesting(false)
                WindowDragRegion()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var requestBar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                HeaderSearchField(searchText: $searchText)
                Menu {
                    Button {
                        addRequest()
                    } label: {
                        Label("New Request", systemImage: "plus")
                    }
                    Button {
                        importCurl()
                    } label: {
                        Label("Import cURL", systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(APMDesign.ink2)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .help("New request")
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .frame(width: sidebarWidth, height: 40)

            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1, height: 40)

            HStack(spacing: 10) {
                if let selectedRequest {
                    InlineEditableText(
                        text: selectedRequest.name,
                        placeholder: "Request name",
                        font: .system(size: 15, weight: .bold),
                        displayForeground: APMDesign.ink,
                        height: 28,
                        submit: saveRequestName
                    )
                    .frame(maxWidth: 360, alignment: .leading)

                } else {
                    Text(workspace.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(APMDesign.ink)
                    Text("No request selected")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(APMDesign.ink4)
                }

                Spacer(minLength: 16)

                HStack(spacing: 8) {
                    Text("ENV")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(APMDesign.ink4)
                    environmentMenu
                }

                Rectangle()
                    .fill(APMDesign.line2)
                    .frame(width: 1, height: 20)

                Button {
                    isHistorySidebarVisible.toggle()
                } label: {
                    Label("History", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 12, weight: .semibold))
                        .labelStyle(.iconOnly)
                        .frame(width: 30, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(isHistorySidebarVisible ? APMDesign.accent : APMDesign.ink3)
                .background(isHistorySidebarVisible ? APMDesign.accentBg : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .help("Toggle history sidebar")

                Button(action: copyCurlFromHeader) {
                    Label(copyCurlTitle, systemImage: copyCurlSystemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(copyCurlForeground)
                .background(copyCurlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(copyCurlBorder, lineWidth: 1)
                }
                .disabled(!canCopyCurl)
                .opacity(canCopyCurl ? 1 : 0.55)
                .help("Copy cURL")
            }
            .padding(.horizontal, 18)
            .frame(height: 40)
        }
        .frame(height: 40)
    }

    private var copyCurlTitle: String {
        switch copyCurlFeedback {
        case .idle:
            return "cURL"
        case .copied:
            return "Copied"
        case .failed:
            return "Failed"
        }
    }

    private var copyCurlSystemImage: String {
        switch copyCurlFeedback {
        case .idle:
            return "doc.on.doc"
        case .copied:
            return "checkmark"
        case .failed:
            return "exclamationmark.triangle"
        }
    }

    private var copyCurlForeground: Color {
        switch copyCurlFeedback {
        case .idle:
            return APMDesign.ink2
        case .copied:
            return APMDesign.statusColor(200)
        case .failed:
            return APMDesign.statusColor(500)
        }
    }

    private var copyCurlBackground: Color {
        switch copyCurlFeedback {
        case .idle:
            return APMDesign.card
        case .copied:
            return Color(red: 235 / 255, green: 247 / 255, blue: 238 / 255)
        case .failed:
            return Color(red: 252 / 255, green: 238 / 255, blue: 235 / 255)
        }
    }

    private var copyCurlBorder: Color {
        switch copyCurlFeedback {
        case .idle:
            return APMDesign.line2
        case .copied:
            return APMDesign.statusColor(200).opacity(0.35)
        case .failed:
            return APMDesign.statusColor(500).opacity(0.35)
        }
    }

    private func copyCurlFromHeader() {
        let feedback: CopyCurlFeedback = copyCurl() ? .copied : .failed
        withAnimation(.easeOut(duration: 0.12)) {
            copyCurlFeedback = feedback
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copyCurlFeedback == feedback {
                withAnimation(.easeOut(duration: 0.12)) {
                    copyCurlFeedback = .idle
                }
            }
        }
    }

    private var environmentMenu: some View {
        Menu {
            ForEach(environments) { environment in
                Button {
                    selectedEnvironmentID = environment.id
                } label: {
                    if selectedEnvironmentID == environment.id {
                        Label(environment.name, systemImage: "checkmark")
                    } else {
                        Text(environment.name)
                    }
                }
            }
            Divider()
            Button {
                editEnvironment()
            } label: {
                Label("Manage Environments", systemImage: "slider.horizontal.3")
            }
        } label: {
            HeaderEnvironmentLabel(title: selectedEnvironmentName)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Environment")
    }

    private var selectedEnvironmentName: String {
        environments.first { $0.id == selectedEnvironmentID }?.name ?? "No environment"
    }

    private var windowTitle: String {
        guard let selectedRequest else {
            return "APIMan - \(workspace.name)"
        }
        return "APIMan — \(selectedRequest.name)"
    }
}

private struct HeaderSearchField: View {
    @Binding var searchText: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(APMDesign.ink4)
            TextField("Find...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
            Text("⌘K")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(APMDesign.ink4)
                .padding(.horizontal, 5)
                .frame(height: 20)
                .background(APMDesign.panel)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(APMDesign.line2, lineWidth: 1)
                }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line2, lineWidth: 1)
        }
    }
}

private struct HeaderEnvironmentLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(APMDesign.ink2)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(APMDesign.ink4)
        }
        .padding(.horizontal, 10)
        .frame(width: 118, height: 28)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line2, lineWidth: 1)
        }
    }
}

private extension APICollection {
    func filtered(query: String) -> APICollection? {
        let collectionMatches = name.lowercased().contains(query)
            || description.lowercased().contains(query)

        guard !collectionMatches else {
            return self
        }

        let filteredRootRequests = requests.filter { $0.matchesSidebarQuery(query) }
        let filteredFolders = folders.compactMap { $0.filtered(query: query) }

        guard !filteredRootRequests.isEmpty || !filteredFolders.isEmpty else {
            return nil
        }

        return APICollection(
            id: id,
            name: name,
            description: description,
            folders: filteredFolders,
            requests: filteredRootRequests
        )
    }

    func folder(containingRequestID requestID: APIRequest.ID) -> RequestFolder? {
        folders.compactMap { $0.folder(containingRequestID: requestID) }.first
    }
}

private extension RequestFolder {
    func filtered(query: String) -> RequestFolder? {
        let folderMatches = name.lowercased().contains(query)

        guard !folderMatches else {
            return self
        }

        let filteredRequests = requests.filter { $0.matchesSidebarQuery(query) }
        let filteredFolders = folders.compactMap { $0.filtered(query: query) }

        guard !filteredRequests.isEmpty || !filteredFolders.isEmpty else {
            return nil
        }

        return RequestFolder(
            id: id,
            name: name,
            folders: filteredFolders,
            requests: filteredRequests
        )
    }

    func folder(containingRequestID requestID: APIRequest.ID) -> RequestFolder? {
        if requests.contains(where: { $0.id == requestID }) {
            return self
        }

        return folders.compactMap { $0.folder(containingRequestID: requestID) }.first
    }
}

private extension APIRequest {
    func matchesSidebarQuery(_ query: String) -> Bool {
        name.lowercased().contains(query)
            || cases.contains { requestCase in
                requestCase.name.lowercased().contains(query)
                    || requestCase.description.lowercased().contains(query)
            }
    }
}

private struct SidebarView: View {
    let workspace: Workspace
    @Binding var searchText: String
    let selectedRequestID: APIRequest.ID?
    let selectedCaseID: RequestCase.ID?
    let dirtyCaseID: RequestCase.ID?
    let selectRequest: (APIRequest) -> Void
    let selectCase: (APIRequest, RequestCase) -> Void
    let editCase: (APIRequest, RequestCase) -> Void
    let duplicateCase: (APIRequest, RequestCase) -> Void
    let toggleCaseLock: (APIRequest, RequestCase) -> Void
    let deleteCase: (APIRequest, RequestCase) -> Void
    let addRequest: (APICollection.ID, RequestFolder.ID?, [String]) -> Void
    let addFolder: (APICollection.ID, RequestFolder.ID?) -> Void
    let renameCollection: (APICollection) -> Void
    let deleteCollection: (APICollection) -> Void
    let renameFolder: (RequestFolder) -> Void
    let deleteFolder: (RequestFolder) -> Void
    let addCase: (APIRequest) -> Void
    let editRequest: (APIRequest) -> Void

    private var filteredCollections: [APICollection] {
        let query = searchText.trimmed.lowercased()
        guard !query.isEmpty else {
            return workspace.collections
        }

        return workspace.collections.compactMap { $0.filtered(query: query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(filteredCollections) { collection in
                        SidebarCollectionView(
                            collection: collection,
                            selectedRequestID: selectedRequestID,
                            selectedCaseID: selectedCaseID,
                            dirtyCaseID: dirtyCaseID,
                            selectRequest: selectRequest,
                            selectCase: selectCase,
                            editCase: editCase,
                            duplicateCase: duplicateCase,
                            toggleCaseLock: toggleCaseLock,
                            deleteCase: deleteCase,
                            addRequest: addRequest,
                            addFolder: addFolder,
                            renameCollection: renameCollection,
                            deleteCollection: deleteCollection,
                            renameFolder: renameFolder,
                            deleteFolder: deleteFolder,
                            addCase: addCase,
                            editRequest: editRequest
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            sidebarFooter
        }
        .background(APMDesign.panel)
    }

    private var sidebarFooter: some View {
        HStack(spacing: 8) {
            Text("A")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(APMDesign.accent)
                .frame(width: 16, height: 16)
                .background(APMDesign.accentBg)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Text("local workspace")
                .font(.caption)
                .foregroundStyle(APMDesign.ink3)
            Spacer()
            Text("v0.4")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(APMDesign.ink4)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }
}

private struct SidebarCollectionView: View {
    let collection: APICollection
    let selectedRequestID: APIRequest.ID?
    let selectedCaseID: RequestCase.ID?
    let dirtyCaseID: RequestCase.ID?
    let selectRequest: (APIRequest) -> Void
    let selectCase: (APIRequest, RequestCase) -> Void
    let editCase: (APIRequest, RequestCase) -> Void
    let duplicateCase: (APIRequest, RequestCase) -> Void
    let toggleCaseLock: (APIRequest, RequestCase) -> Void
    let deleteCase: (APIRequest, RequestCase) -> Void
    let addRequest: (APICollection.ID, RequestFolder.ID?, [String]) -> Void
    let addFolder: (APICollection.ID, RequestFolder.ID?) -> Void
    let renameCollection: (APICollection) -> Void
    let deleteCollection: (APICollection) -> Void
    let renameFolder: (RequestFolder) -> Void
    let deleteFolder: (RequestFolder) -> Void
    let addCase: (APIRequest) -> Void
    let editRequest: (APIRequest) -> Void

    @State private var isExpanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(collection.requests) { request in
                    SidebarRequestGroupView(
                        request: request,
                        selectedRequestID: selectedRequestID,
                        selectedCaseID: selectedCaseID,
                        dirtyCaseID: dirtyCaseID,
                        selectRequest: selectRequest,
                        selectCase: selectCase,
                        editCase: editCase,
                        duplicateCase: duplicateCase,
                        toggleCaseLock: toggleCaseLock,
                        deleteCase: deleteCase,
                        addCase: addCase,
                        editRequest: editRequest
                    )
                }

                ForEach(collection.folders) { folder in
                    SidebarFolderView(
                        collectionID: collection.id,
                        folder: folder,
                        selectedRequestID: selectedRequestID,
                        selectedCaseID: selectedCaseID,
                        dirtyCaseID: dirtyCaseID,
                        selectRequest: selectRequest,
                        selectCase: selectCase,
                        editCase: editCase,
                        duplicateCase: duplicateCase,
                        toggleCaseLock: toggleCaseLock,
                        deleteCase: deleteCase,
                        addRequest: addRequest,
                        addFolder: addFolder,
                        renameFolder: renameFolder,
                        deleteFolder: deleteFolder,
                        addCase: addCase,
                        editRequest: editRequest
                    )
                }
            }
            .padding(.top, 2)
            .padding(.leading, 8)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "folder")
                    .font(.caption)
                    .foregroundStyle(APMDesign.ink3)
                Text(collection.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(APMDesign.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                CollectionActionMenu(
                    addRequest: {
                        addRequest(collection.id, nil, [])
                    },
                    addFolder: {
                        addFolder(collection.id, nil)
                    },
                    rename: {
                        renameCollection(collection)
                    },
                    delete: {
                        deleteCollection(collection)
                    }
                )
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
    }
}

private struct SidebarFolderView: View {
    let collectionID: APICollection.ID
    let folder: RequestFolder
    let selectedRequestID: APIRequest.ID?
    let selectedCaseID: RequestCase.ID?
    let dirtyCaseID: RequestCase.ID?
    let selectRequest: (APIRequest) -> Void
    let selectCase: (APIRequest, RequestCase) -> Void
    let editCase: (APIRequest, RequestCase) -> Void
    let duplicateCase: (APIRequest, RequestCase) -> Void
    let toggleCaseLock: (APIRequest, RequestCase) -> Void
    let deleteCase: (APIRequest, RequestCase) -> Void
    let addRequest: (APICollection.ID, RequestFolder.ID?, [String]) -> Void
    let addFolder: (APICollection.ID, RequestFolder.ID?) -> Void
    let renameFolder: (RequestFolder) -> Void
    let deleteFolder: (RequestFolder) -> Void
    let addCase: (APIRequest) -> Void
    let editRequest: (APIRequest) -> Void

    @State private var isExpanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(folder.folders) { childFolder in
                    SidebarFolderView(
                        collectionID: collectionID,
                        folder: childFolder,
                        selectedRequestID: selectedRequestID,
                        selectedCaseID: selectedCaseID,
                        dirtyCaseID: dirtyCaseID,
                        selectRequest: selectRequest,
                        selectCase: selectCase,
                        editCase: editCase,
                        duplicateCase: duplicateCase,
                        toggleCaseLock: toggleCaseLock,
                        deleteCase: deleteCase,
                        addRequest: addRequest,
                        addFolder: addFolder,
                        renameFolder: renameFolder,
                        deleteFolder: deleteFolder,
                        addCase: addCase,
                        editRequest: editRequest
                    )
                }

                ForEach(folder.requests) { request in
                    SidebarRequestGroupView(
                        request: request,
                        selectedRequestID: selectedRequestID,
                        selectedCaseID: selectedCaseID,
                        dirtyCaseID: dirtyCaseID,
                        selectRequest: selectRequest,
                        selectCase: selectCase,
                        editCase: editCase,
                        duplicateCase: duplicateCase,
                        toggleCaseLock: toggleCaseLock,
                        deleteCase: deleteCase,
                        addCase: addCase,
                        editRequest: editRequest
                    )
                }
            }
            .padding(.top, 1)
            .padding(.leading, 8)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "folder")
                    .font(.caption)
                    .foregroundStyle(APMDesign.ink3)
                Text(folder.name)
                    .font(.system(size: 12))
                    .foregroundStyle(APMDesign.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                FolderActionMenu(
                    addRequest: {
                        addRequest(collectionID, folder.id, folder.suggestedTags)
                    },
                    addFolder: {
                        addFolder(collectionID, folder.id)
                    },
                    rename: {
                        renameFolder(folder)
                    },
                    delete: {
                        deleteFolder(folder)
                    }
                )
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
    }
}

private struct SidebarRequestGroupView: View {
    let request: APIRequest
    let selectedRequestID: APIRequest.ID?
    let selectedCaseID: RequestCase.ID?
    let dirtyCaseID: RequestCase.ID?
    let selectRequest: (APIRequest) -> Void
    let selectCase: (APIRequest, RequestCase) -> Void
    let editCase: (APIRequest, RequestCase) -> Void
    let duplicateCase: (APIRequest, RequestCase) -> Void
    let toggleCaseLock: (APIRequest, RequestCase) -> Void
    let deleteCase: (APIRequest, RequestCase) -> Void
    let addCase: (APIRequest) -> Void
    let editRequest: (APIRequest) -> Void

    @State private var isExpanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 2) {
                SidebarDraftRow(
                    isSelected: selectedRequestID == request.id && selectedCaseID == nil,
                    isDirty: false,
                    select: {
                        selectRequest(request)
                    }
                )
                ForEach(request.cases) { requestCase in
                    SidebarCaseRow(
                        request: request,
                        requestCase: requestCase,
                        isSelected: selectedRequestID == request.id && selectedCaseID == requestCase.id,
                        isDirty: dirtyCaseID == requestCase.id,
                        canDelete: request.cases.count > 1,
                        select: {
                            selectCase(request, requestCase)
                        },
                        edit: {
                            editCase(request, requestCase)
                        },
                        duplicate: {
                            duplicateCase(request, requestCase)
                        },
                        toggleLock: {
                            toggleCaseLock(request, requestCase)
                        },
                        delete: {
                            deleteCase(request, requestCase)
                        }
                    )
                }
            }
            .padding(.leading, 14)
        } label: {
            Button {
                selectRequest(request)
            } label: {
                HStack(spacing: 7) {
                    MethodBadge(method: request.method)
                    Text(request.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(APMDesign.ink)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Menu {
                        Button {
                            addCase(request)
                        } label: {
                            Label("New Case", systemImage: "plus")
                        }
                        Button {
                            editRequest(request)
                        } label: {
                            Label("Edit Request", systemImage: "pencil")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 20, height: 20)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .help("Request actions")
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(rowBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .leading) {
                if selectedRequestID == request.id && selectedCaseID == nil {
                    Rectangle()
                        .fill(APMDesign.accent)
                        .frame(width: 2)
                }
            }
        }
    }

    private var rowBackground: Color {
        selectedRequestID == request.id && selectedCaseID == nil
            ? APMDesign.accentBg
            : Color.clear
    }
}

private struct SidebarDraftRow: View {
    let isSelected: Bool
    let isDirty: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 7) {
                Image(systemName: "pencil.line")
                    .font(.caption2)
                    .foregroundStyle(APMDesign.accent)
                    .frame(width: 12)
                Text("Draft")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(APMDesign.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isDirty {
                    Circle()
                        .fill(APMDesign.accent)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isSelected ? APMDesign.accentBg : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(APMDesign.accent)
                    .frame(width: 2)
            }
        }
    }
}

private struct SidebarCaseRow: View {
    let request: APIRequest
    let requestCase: RequestCase
    let isSelected: Bool
    let isDirty: Bool
    let canDelete: Bool
    let select: () -> Void
    let edit: () -> Void
    let duplicate: () -> Void
    let toggleLock: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: select) {
                HStack(spacing: 7) {
                    Text(requestCase.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isSelected ? APMDesign.ink : APMDesign.ink2)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if isDirty {
                        Circle()
                            .fill(APMDesign.accent)
                            .frame(width: 7, height: 7)
                    }
                    if requestCase.isLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(APMDesign.ink4)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button(action: edit) {
                    Label("Edit", systemImage: "pencil")
                }
                Button(action: duplicate) {
                    Label("Duplicate", systemImage: "doc.on.doc")
                }
                Button(action: toggleLock) {
                    Label(requestCase.isLocked ? "Unlock" : "Lock", systemImage: requestCase.isLocked ? "lock.open" : "lock.fill")
                }
                Divider()
                Button(role: .destructive, action: delete) {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(!canDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Case actions")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("Case actions")
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 5)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(APMDesign.accent)
                    .frame(width: 2)
            }
        }
    }

    private var rowBackground: Color {
        if isDirty {
            return APMDesign.accentBg.opacity(isSelected ? 1 : 0.7)
        }
        return isSelected ? APMDesign.accentBg : Color.clear
    }
}

private struct CollectionActionMenu: View {
    let addRequest: () -> Void
    let addFolder: () -> Void
    let rename: () -> Void
    let delete: () -> Void

    var body: some View {
        Menu {
            Button {
                addRequest()
            } label: {
                Label("New Request", systemImage: "plus")
            }
            Button {
                addFolder()
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }
            Divider()
            Button {
                rename()
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) {
                delete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Collection actions")
    }
}

private struct FolderActionMenu: View {
    let addRequest: () -> Void
    let addFolder: () -> Void
    let rename: () -> Void
    let delete: () -> Void

    var body: some View {
        Menu {
            Button {
                addRequest()
            } label: {
                Label("New Request", systemImage: "plus")
            }
            Button {
                addFolder()
            } label: {
                Label("New Subfolder", systemImage: "folder.badge.plus")
            }
            Divider()
            Button {
                rename()
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) {
                delete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Folder actions")
    }
}

private struct RequestDetailView: View {
    let request: APIRequest
    let environment: APIEnvironment?
    @Binding var caseDraft: EditableCaseDraft?
    let isDraftCase: Bool
    let isCaseDirty: Bool
    let caseDraftErrorMessage: String?
    let canSend: Bool
    let isSending: Bool
    let addCase: () -> Void
    let duplicateCase: () -> Void
    let editRequest: () -> Void
    let saveCase: () -> Void
    let discardCaseChanges: () -> Void
    let saveCaseAsNew: () -> Void
    let saveRequestEdits: (HTTPMethod, String, [String: String], RequestBodyMode, String, RequestAuth) -> String?
    let saveRequestDescription: (String) -> String?
    let sendRequest: () -> Void

    @State private var activeTab: RequestEditorTab = .params
    @State private var requestMethodDraft: HTTPMethod = .get
    @State private var savedRequestMethodDraft: HTTPMethod = .get
    @State private var requestURLDraft = ""
    @State private var savedRequestURLDraft = ""
    @State private var requestURLErrorMessage: String?
    @State private var requestHeadersDraft = ""
    @State private var savedRequestHeadersDraft = ""
    @State private var requestHeadersErrorMessage: String?
    @State private var requestBodyModeDraft: RequestBodyMode = .none
    @State private var requestBodyTemplateDraft = ""
    @State private var savedRequestBodyModeDraft: RequestBodyMode = .none
    @State private var savedRequestBodyTemplateDraft = ""
    @State private var requestBodyErrorMessage: String?
    @State private var requestAuthDraft = RequestAuth.none
    @State private var savedRequestAuthDraft = RequestAuth.none
    @State private var requestAuthErrorMessage: String?

    private var selectedCase: RequestCase? {
        if let sourceCaseID = caseDraft?.sourceCaseID,
           let selected = request.cases.first(where: { $0.id == sourceCaseID }) {
            return selected
        }
        return request.defaultCase
    }

    private var editableDraft: Binding<EditableCaseDraft>? {
        guard let selectedCase = selectedCase else {
            return nil
        }

        return Binding(
            get: {
                if let caseDraft {
                    return caseDraft
                }
                return EditableCaseDraft(requestCase: selectedCase)
            },
            set: { newValue in
                caseDraft = newValue
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                requestSummary
                requestBar
                if hasUnsavedRequestChanges || hasRequestEditErrors {
                    requestEditDirtyBar
                }
                environmentStrip
                if let editableDraft {
                    let resolvedPreview = resolvedRequestPreview(for: editableDraft.wrappedValue)
                    ResolvedRequestPreviewBar(
                        preview: resolvedPreview,
                        copyCurl: {
                            copyResolvedRequestCurl(resolvedPreview)
                        }
                    )
                    CaseDetailView(
                        request: request,
                        draft: editableDraft,
                        isDraftCase: isDraftCase,
                        isDirty: isCaseDirty,
                        errorMessage: caseDraftErrorMessage,
                        duplicateCase: duplicateCase,
                        saveCase: saveCase,
                        discardChanges: discardCaseChanges,
                        saveAsNewCase: saveCaseAsNew
                    )
                    RequestEditorTabs(selection: $activeTab)
                    editorContent(editableDraft)
                } else {
                    ContentUnavailableView(
                        "No Cases",
                        systemImage: "tray",
                        description: Text("Create a case to run this request.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(APMDesign.bg)
        .onAppear {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.id) {
            activeTab = .params
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.method) {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.urlTemplate) {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.headers) {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.bodyMode) {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.bodyTemplate) {
            syncRequestDraftsFromRequest()
        }
        .onChange(of: request.auth) {
            syncRequestDraftsFromRequest()
        }
    }

    @ViewBuilder
    private func editorContent(_ editableDraft: Binding<EditableCaseDraft>) -> some View {
        switch activeTab {
        case .params:
            CaseParamsTabView(
                draft: editableDraft,
                requestQuery: requestQueryBinding
            )
        case .headers:
            HeadersTabView(
                requestHeaders: $requestHeadersDraft,
                caseHeaderOverrides: editableDraft.headerOverrides,
                requestHeadersDirty: requestHeadersDirty,
                requestHeadersErrorMessage: requestHeadersErrorMessage,
                caseLocked: editableDraft.wrappedValue.isLocked,
                saveRequestHeaders: saveRequestHeadersFromEditor,
                discardRequestHeaders: discardRequestHeadersChanges
            )
        case .body:
            BodyTabView(
                requestBodyMode: $requestBodyModeDraft,
                requestBodyTemplate: $requestBodyTemplateDraft,
                caseBodyModeChoice: editableDraft.bodyModeChoice,
                caseBodyOverride: editableDraft.bodyOverride,
                sendPreview: bodySendPreview(from: resolvedRequestPreview(for: editableDraft.wrappedValue)),
                bodyDirty: requestBodyDirty,
                bodyErrorMessage: requestBodyErrorMessage,
                caseLocked: editableDraft.wrappedValue.isLocked,
                saveBody: saveRequestBodyFromEditor,
                discardBody: discardRequestBodyChanges
            )
        case .auth:
            AuthTabView(
                auth: $requestAuthDraft,
                isDirty: requestAuthDirty,
                errorMessage: requestAuthErrorMessage,
                saveAuth: saveRequestAuthFromEditor,
                discardAuth: discardRequestAuthChanges
            )
        case .aiNotes:
            AINotesTabView(summary: request.aiSummary)
        }
    }

    private var requestURLDirty: Bool {
        requestMethodDraft != savedRequestMethodDraft
            || requestURLDraft != savedRequestURLDraft
    }

    private var requestHeadersDirty: Bool {
        requestHeadersDraft != savedRequestHeadersDraft
    }

    private var requestBodyDirty: Bool {
        requestBodyModeDraft != savedRequestBodyModeDraft
            || requestBodyTemplateDraft != savedRequestBodyTemplateDraft
    }

    private var requestAuthDirty: Bool {
        requestAuthDraft != savedRequestAuthDraft
    }

    private var hasUnsavedRequestChanges: Bool {
        requestURLDirty || requestHeadersDirty || requestBodyDirty || requestAuthDirty
    }

    private var hasRequestEditErrors: Bool {
        requestURLErrorMessage != nil
            || requestHeadersErrorMessage != nil
            || requestBodyErrorMessage != nil
            || requestAuthErrorMessage != nil
    }

    private var changedRequestFields: [String] {
        var fields: [String] = []
        if requestURLDirty {
            fields.append("URL/method")
        }
        if requestHeadersDirty {
            fields.append("headers")
        }
        if requestBodyDirty {
            fields.append("body")
        }
        if requestAuthDirty {
            fields.append("auth")
        }
        return fields
    }

    private var requestQueryBinding: Binding<String> {
        Binding(
            get: {
                RequestURLParts.queryText(from: requestURLDraft)
            },
            set: { newValue in
                requestURLDraft = RequestURLParts.replacingQuery(in: requestURLDraft, with: newValue)
            }
        )
    }

    private func resolvedRequestPreview(for draft: EditableCaseDraft) -> ResolvedRequestPreview {
        do {
            let context = try resolvedPreviewContext(for: draft)
            let plan = context.plan
            let bodyBytes = plan.urlRequest.httpBody?.count ?? 0
            let bodySummary = bodyBytes > 0 ? "\(context.bodyMode.title) body · \(bodyBytes) B" : "No body"
            let headers = plan.displayHeaders
                .sorted { lhs, rhs in
                    lhs.key.localizedCaseInsensitiveCompare(rhs.key) == .orderedAscending
                }
                .map { ResolvedRequestHeaderLine(key: $0.key, value: $0.value) }

            return .success(
                method: plan.urlRequest.httpMethod ?? requestMethodDraft.rawValue,
                url: plan.displayURL,
                headers: headers,
                bodySummary: bodySummary,
                curlCommand: CurlCommandBuilder.command(for: plan),
                context: context
            )
        } catch {
            return .error(error.localizedDescription)
        }
    }

    private func copyResolvedRequestCurl(_ preview: ResolvedRequestPreview) -> Bool {
        guard let curlCommand = preview.curlCommand else {
            NSSound.beep()
            return false
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(curlCommand, forType: .string)
        return true
    }

    private func bodySendPreview(from preview: ResolvedRequestPreview) -> BodySendPreview {
        switch preview.kind {
        case .success:
            guard let context = preview.context else {
                return .error("Could not build request preview.")
            }

            guard let body = context.plan.displayBody, !body.trimmed.isEmpty else {
                return .empty(modeTitle: context.bodyMode.title)
            }

            return .body(
                modeTitle: context.bodyMode.title,
                text: BodyTextFormatter.previewText(for: body, mode: context.bodyMode)
            )
        case .error:
            return .error(preview.errorMessage ?? "Could not build request preview.")
        }
    }

    private func resolvedPreviewContext(for draft: EditableCaseDraft) throws -> ResolvedRequestPreviewContext {
        guard let environment else {
            throw ResolvedPreviewError.noEnvironment
        }

        let bodyModeOverride: RequestBodyMode?
        if draft.bodyModeChoice == "inherit" {
            bodyModeOverride = nil
        } else if let mode = RequestBodyMode(rawValue: draft.bodyModeChoice) {
            bodyModeOverride = mode
        } else {
            throw ResolvedPreviewError.invalidBodyMode
        }

        let previewRequest = APIRequest(
            id: request.id,
            alias: request.alias,
            name: request.name,
            description: request.description,
            method: requestMethodDraft,
            urlTemplate: requestURLDraft,
            auth: requestAuthDraft,
            headers: try KeyValueParser.parse(requestHeadersDraft),
            bodyMode: requestBodyModeDraft,
            bodyTemplate: requestBodyTemplateDraft,
            tags: request.tags,
            safetyLevel: .safeRead,
            aiSummary: request.aiSummary,
            cases: []
        )
        let previewCase = RequestCase(
            id: draft.sourceCaseID,
            alias: draft.alias.trimmed.isEmpty ? "draft" : draft.alias.trimmed,
            name: draft.name.trimmed.isEmpty ? "Draft" : draft.name.trimmed,
            description: draft.description,
            variables: try KeyValueParser.parse(draft.variables),
            headerOverrides: try KeyValueParser.parse(draft.headerOverrides),
            bodyModeOverride: bodyModeOverride,
            bodyOverride: draft.bodyOverride,
            expectedNotes: "",
            safetyOverride: nil,
            isDefault: true,
            isFavorite: false,
            isLocked: draft.isLocked
        )
        let plan = try RequestResolver.resolve(
            request: previewRequest,
            requestCase: previewCase,
            environment: environment
        )
        return ResolvedRequestPreviewContext(
            plan: plan,
            bodyMode: bodyModeOverride ?? requestBodyModeDraft
        )
    }

    private func syncRequestDraftsFromRequest() {
        requestMethodDraft = request.method
        savedRequestMethodDraft = request.method
        requestURLDraft = request.urlTemplate
        savedRequestURLDraft = request.urlTemplate
        requestURLErrorMessage = nil

        let formatted = KeyValueParser.format(request.headers)
        requestHeadersDraft = formatted
        savedRequestHeadersDraft = formatted
        requestHeadersErrorMessage = nil
        requestBodyModeDraft = request.bodyMode
        savedRequestBodyModeDraft = request.bodyMode
        requestBodyTemplateDraft = request.bodyTemplate
        savedRequestBodyTemplateDraft = request.bodyTemplate
        requestBodyErrorMessage = nil
        requestAuthDraft = request.auth
        savedRequestAuthDraft = request.auth
        requestAuthErrorMessage = nil
    }

    private func discardRequestHeadersChanges() {
        requestHeadersDraft = savedRequestHeadersDraft
        requestHeadersErrorMessage = nil
    }

    private func saveRequestBodyFromEditor() {
        saveAllRequestEditsFromEditor()
    }

    private func discardRequestBodyChanges() {
        requestBodyModeDraft = savedRequestBodyModeDraft
        requestBodyTemplateDraft = savedRequestBodyTemplateDraft
        requestBodyErrorMessage = nil
    }

    private func saveRequestAuthFromEditor() {
        saveAllRequestEditsFromEditor()
    }

    private func discardRequestAuthChanges() {
        requestAuthDraft = savedRequestAuthDraft
        requestAuthErrorMessage = nil
    }

    private func saveRequestURLFromEditor() {
        saveAllRequestEditsFromEditor()
    }

    private func discardRequestURLChanges() {
        requestMethodDraft = savedRequestMethodDraft
        requestURLDraft = savedRequestURLDraft
        requestURLErrorMessage = nil
    }

    private func saveRequestHeadersFromEditor() {
        saveAllRequestEditsFromEditor()
    }

    private func saveAllRequestEditsFromEditor() {
        requestURLErrorMessage = nil
        requestHeadersErrorMessage = nil
        requestBodyErrorMessage = nil
        requestAuthErrorMessage = nil

        let trimmedURL = requestURLDraft.trimmed
        guard !trimmedURL.isEmpty else {
            requestURLErrorMessage = "Request URL is required."
            return
        }

        let parsedHeaders: [String: String]
        do {
            parsedHeaders = try KeyValueParser.parse(requestHeadersDraft)
        } catch {
            requestHeadersErrorMessage = error.localizedDescription
            return
        }

        if let errorMessage = saveRequestEdits(
            requestMethodDraft,
            trimmedURL,
            parsedHeaders,
            requestBodyModeDraft,
            requestBodyTemplateDraft,
            requestAuthDraft
        ) {
            requestURLErrorMessage = errorMessage
            return
        }

        requestURLDraft = trimmedURL
        savedRequestMethodDraft = requestMethodDraft
        savedRequestURLDraft = trimmedURL
        savedRequestHeadersDraft = requestHeadersDraft
        savedRequestBodyModeDraft = requestBodyModeDraft
        savedRequestBodyTemplateDraft = requestBodyTemplateDraft
        savedRequestAuthDraft = requestAuthDraft
    }

    private func discardAllRequestEdits() {
        discardRequestURLChanges()
        discardRequestHeadersChanges()
        discardRequestBodyChanges()
        discardRequestAuthChanges()
    }

    private var requestSummary: some View {
        InlineEditableText(
            text: request.description,
            placeholder: "Request description",
            font: .system(size: 13),
            displayForeground: APMDesign.ink3,
            height: 22,
            submit: saveRequestDescription
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var requestBar: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(HTTPMethod.allCases, id: \.self) { method in
                    Button {
                        requestMethodDraft = method
                    } label: {
                        Text(method.rawValue)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(requestMethodDraft.rawValue)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(APMDesign.methodColor(requestMethodDraft))
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(APMDesign.ink3)
                }
                .padding(.horizontal, 12)
                .frame(width: 104, height: 32)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .help("Request method")
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(width: 1)
            }

            TextField("Request URL", text: $requestURLDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(APMDesign.ink)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 34)

            Spacer(minLength: 8)
            Button(action: sendRequest) {
                Label(isSending ? "Sending" : "Send", systemImage: isSending ? "hourglass" : "paperplane.fill")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSend || isSending || hasUnsavedRequestChanges)
            .help(hasUnsavedRequestChanges ? "Save or discard request edits before sending." : "Send request")
            .padding(.trailing, 4)
        }
        .frame(height: 32)
        .background(APMDesign.card)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line2, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var requestEditDirtyBar: some View {
        HStack(spacing: 10) {
            if let firstError = [
                requestURLErrorMessage,
                requestHeadersErrorMessage,
                requestBodyErrorMessage,
                requestAuthErrorMessage
            ].compactMap({ $0 }).first {
                Label(firstError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Label("Request edits pending: \(changedRequestFields.joined(separator: ", "))", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(APMDesign.accent)
            }

            Spacer()

            Button("Discard All", action: discardAllRequestEdits)
            Button("Save Request", action: saveAllRequestEditsFromEditor)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(APMDesign.accentBg)
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .stroke(APMDesign.accentLine, lineWidth: 1)
        }
    }

    private var environmentStrip: some View {
        HStack(spacing: 0) {
            EnvValue(label: "Environment", value: environment?.name ?? "None")
            EnvValue(label: "Host", value: resolvedHostValue)
            EnvValue(label: "Auth", value: requestAuthDraft.type.title)
            if let accept = displayedRequestHeaders["accept"] ?? displayedRequestHeaders["Accept"] {
                EnvValue(label: "Accept", value: accept, hasDivider: false)
            }
        }
        .frame(height: 26)
        .padding(.horizontal, 1)
        .background(APMDesign.bg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
            .frame(height: 1)
        }
    }

    private var displayedRequestHeaders: [String: String] {
        (try? KeyValueParser.parse(requestHeadersDraft)) ?? request.headers
    }

    private var resolvedHostValue: String {
        if let hostVariable = hostVariableName(),
           let value = environment?.variables[hostVariable] {
            return displayHost(from: value)
        }

        guard let url = URL(string: requestURLDraft), let host = url.host else {
            return "unresolved"
        }
        return host
    }

    private func hostVariableName() -> String? {
        guard let openingRange = requestURLDraft.range(of: "{{"),
              let closingRange = requestURLDraft[openingRange.upperBound...].range(of: "}}") else {
            return nil
        }

        let variable = String(requestURLDraft[openingRange.upperBound..<closingRange.lowerBound]).trimmed
        return variable.lowercased().contains("host") ? variable : nil
    }

    private func displayHost(from value: String) -> String {
        if let url = URL(string: value), let host = url.host {
            return host
        }
        return value
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
    }

    private var aiNotes: some View {
        VStack(alignment: .leading, spacing: 10) {
            DesignSectionLabel("AI Notes")
            Text(request.aiSummary)
                .foregroundStyle(APMDesign.ink3)
        }
        .padding(.vertical, 8)
    }
}

private struct RequestEditorTabs: View {
    @Binding var selection: RequestEditorTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RequestEditorTab.allCases) { tabItem in
                Button {
                    selection = tabItem
                } label: {
                    tab(tabItem.title, isActive: selection == tabItem)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .frame(height: 28)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }

    private func tab(_ title: String, isActive: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(title)
        }
        .font(.system(size: 11, weight: isActive ? .semibold : .medium))
        .foregroundStyle(isActive ? APMDesign.accent : APMDesign.ink3)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .overlay(alignment: .bottom) {
            if isActive {
                Rectangle()
                    .fill(APMDesign.accent)
                    .frame(height: 2)
            }
        }
    }
}

private struct EnvValue: View {
    let label: String
    let value: String
    var hasDivider = true

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink4)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(APMDesign.ink)
                .lineLimit(1)
        }
        .padding(.trailing, 18)
        .padding(.leading, hasDivider ? 0 : 0)
        .overlay(alignment: .trailing) {
            if hasDivider {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(width: 1, height: 18)
                    .padding(.trailing, 9)
            }
        }
    }
}

private struct DesignSectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .textCase(.uppercase)
            .tracking(0.6)
            .foregroundStyle(APMDesign.ink3)
            .frame(height: 24, alignment: .center)
    }
}

private struct ResolvedRequestPreviewBar: View {
    let preview: ResolvedRequestPreview
    let copyCurl: () -> Bool
    @State private var copyCurlFeedback: CopyCurlFeedback = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if preview.kind == .error {
                errorContent
            } else {
                successContent
            }
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(preview.kind == .error ? APMDesign.statusColor(500).opacity(0.35) : APMDesign.line, lineWidth: 1)
        }
    }

    private var successContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Resolved Request")
                if let method = HTTPMethod(rawValue: preview.method) {
                    MethodBadge(method: method)
                } else {
                    Text(preview.method)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(APMDesign.ink3)
                }
                Text(preview.url)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(APMDesign.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button(action: copyResolvedCurl) {
                    Label(copyCurlTitle, systemImage: copyCurlSystemImage)
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(copyCurlForeground)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(copyCurlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 10)
            .frame(height: 32)

            Divider()

            HStack(spacing: 10) {
                previewMetric("Headers", value: preview.headerSummary)
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(width: 1, height: 20)
                previewMetric("Body", value: preview.bodySummary)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
        }
    }

    private var copyCurlTitle: String {
        switch copyCurlFeedback {
        case .idle:
            return "Copy cURL"
        case .copied:
            return "Copied"
        case .failed:
            return "Failed"
        }
    }

    private var copyCurlSystemImage: String {
        switch copyCurlFeedback {
        case .idle:
            return "doc.on.doc"
        case .copied:
            return "checkmark"
        case .failed:
            return "exclamationmark.triangle"
        }
    }

    private var copyCurlForeground: Color {
        switch copyCurlFeedback {
        case .idle:
            return APMDesign.accent
        case .copied:
            return APMDesign.statusColor(200)
        case .failed:
            return APMDesign.statusColor(500)
        }
    }

    private var copyCurlBackground: Color {
        switch copyCurlFeedback {
        case .idle:
            return APMDesign.accentBg.opacity(0.75)
        case .copied:
            return Color(red: 235 / 255, green: 247 / 255, blue: 238 / 255)
        case .failed:
            return Color(red: 252 / 255, green: 238 / 255, blue: 235 / 255)
        }
    }

    private func copyResolvedCurl() {
        let feedback: CopyCurlFeedback = copyCurl() ? .copied : .failed
        withAnimation(.easeOut(duration: 0.12)) {
            copyCurlFeedback = feedback
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copyCurlFeedback == feedback {
                withAnimation(.easeOut(duration: 0.12)) {
                    copyCurlFeedback = .idle
                }
            }
        }
    }

    private var errorContent: some View {
        HStack(spacing: 8) {
            DesignSectionLabel("Resolved Request")
            Label(preview.errorMessage ?? "Preview unavailable.", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(APMDesign.statusColor(500))
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(APMDesign.statusColor(500).opacity(0.05))
    }

    private func previewMetric(_ title: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink4)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(APMDesign.ink3)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CaseParamsTabView: View {
    @Binding var draft: EditableCaseDraft
    @Binding var requestQuery: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Params")
                if draft.isLocked {
                    LockBadge()
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            HStack(alignment: .top, spacing: 10) {
                EditableKeyValueTable(
                    title: "Request Query",
                    text: $requestQuery,
                    minHeight: 180,
                    isDisabled: false
                )

                EditableKeyValueTable(
                    title: "Case Variables",
                    text: $draft.variables,
                    minHeight: 180,
                    isDisabled: draft.isLocked
                )
            }
            .padding(10)
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }
}

private struct HeadersTabView: View {
    @Binding var requestHeaders: String
    @Binding var caseHeaderOverrides: String
    let requestHeadersDirty: Bool
    let requestHeadersErrorMessage: String?
    let caseLocked: Bool
    let saveRequestHeaders: () -> Void
    let discardRequestHeaders: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Headers")
                if caseLocked {
                    LockBadge()
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            if requestHeadersDirty || requestHeadersErrorMessage != nil {
                requestHeaderDirtyBar
            }

            HStack(alignment: .top, spacing: 10) {
                EditableKeyValueTable(
                    title: "Request Headers",
                    text: $requestHeaders,
                    minHeight: 180,
                    isDisabled: false
                )
                EditableKeyValueTable(
                    title: "Case Overrides",
                    text: $caseHeaderOverrides,
                    minHeight: 180,
                    isDisabled: caseLocked
                )
            }
            .padding(10)
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(requestHeadersDirty ? APMDesign.accent : APMDesign.line, lineWidth: 1)
        }
    }

    private var requestHeaderDirtyBar: some View {
        HStack(spacing: 10) {
            if let requestHeadersErrorMessage {
                Label(requestHeadersErrorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Label("Request headers changed", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(APMDesign.accent)
            }
            Spacer()
            Button("Discard", action: discardRequestHeaders)
            Button("Save", action: saveRequestHeaders)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(APMDesign.accentBg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.accentLine)
                .frame(height: 1)
        }
    }
}

private struct BodyTabView: View {
    @Binding var requestBodyMode: RequestBodyMode
    @Binding var requestBodyTemplate: String
    @Binding var caseBodyModeChoice: String
    @Binding var caseBodyOverride: String
    let sendPreview: BodySendPreview
    let bodyDirty: Bool
    let bodyErrorMessage: String?
    let caseLocked: Bool
    let saveBody: () -> Void
    let discardBody: () -> Void

    @State private var requestFormatNotice: BodyEditorNotice?
    @State private var caseFormatNotice: BodyEditorNotice?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Body")
                Text("Request template + case override")
                    .font(.system(size: 11))
                    .foregroundStyle(APMDesign.ink4)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            if bodyDirty || bodyErrorMessage != nil {
                dirtyBar
            }

            HStack(alignment: .top, spacing: 10) {
                BodyEditorCard(
                    title: "Request Template",
                    modeDetail: BodyTextFormatter.detail(for: requestBodyMode),
                    text: $requestBodyTemplate,
                    minHeight: 150,
                    isDisabled: requestBodyMode == .none,
                    emptyText: requestBodyMode == .none ? "No request body" : "Request body template",
                    notice: requestFormatNotice ?? requestValidationNotice,
                    canBeautify: BodyTextFormatter.canBeautify(requestBodyTemplate, mode: requestBodyMode),
                    beautify: beautifyRequestBody
                ) {
                    RequestBodyModeSelector(selection: $requestBodyMode)
                }

                BodyEditorCard(
                    title: "Case Override",
                    modeDetail: caseModeDetail,
                    text: $caseBodyOverride,
                    minHeight: 150,
                    isDisabled: !caseBodyCanEdit,
                    emptyText: caseEmptyText,
                    notice: caseFormatNotice ?? caseValidationNotice,
                    canBeautify: caseBodyCanEdit && BodyTextFormatter.canBeautify(caseBodyOverride, mode: effectiveCaseBodyMode),
                    beautify: beautifyCaseBody
                ) {
                    CaseBodyModeSelector(selection: $caseBodyModeChoice, isLocked: caseLocked)
                }

                BodySendPreviewView(preview: sendPreview)
            }
            .padding(10)
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(bodyDirty ? APMDesign.accent : APMDesign.line, lineWidth: 1)
        }
        .onChange(of: requestBodyTemplate) {
            requestFormatNotice = nil
        }
        .onChange(of: requestBodyMode) {
            requestFormatNotice = nil
        }
        .onChange(of: caseBodyOverride) {
            caseFormatNotice = nil
        }
        .onChange(of: caseBodyModeChoice) {
            caseFormatNotice = nil
        }
    }

    private var dirtyBar: some View {
        HStack(spacing: 10) {
            if let bodyErrorMessage {
                Label(bodyErrorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Label("Request body changed", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(APMDesign.accent)
            }
            Spacer()
            Button("Discard", action: discardBody)
            Button("Save", action: saveBody)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(APMDesign.accentBg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.accentLine)
                .frame(height: 1)
        }
    }

    private var selectedCaseBodyMode: RequestBodyMode? {
        guard caseBodyModeChoice != "inherit" else {
            return nil
        }
        return RequestBodyMode(rawValue: caseBodyModeChoice)
    }

    private var effectiveCaseBodyMode: RequestBodyMode {
        selectedCaseBodyMode ?? requestBodyMode
    }

    private var caseBodyCanEdit: Bool {
        !caseLocked && selectedCaseBodyMode != nil && effectiveCaseBodyMode != .none
    }

    private var caseModeDetail: String {
        if selectedCaseBodyMode == nil {
            return requestBodyMode == .none ? "Inherits request body" : "Uses \(requestBodyMode.title) request body"
        }
        return BodyTextFormatter.detail(for: effectiveCaseBodyMode)
    }

    private var caseEmptyText: String {
        if caseLocked {
            return "Locked case"
        }
        if selectedCaseBodyMode == nil {
            return "Using request body template"
        }
        if effectiveCaseBodyMode == .none {
            return "No case body"
        }
        return "Case body override"
    }

    private var requestValidationNotice: BodyEditorNotice? {
        BodyTextFormatter.validationNotice(for: requestBodyTemplate, mode: requestBodyMode)
    }

    private var caseValidationNotice: BodyEditorNotice? {
        guard selectedCaseBodyMode != nil else {
            return nil
        }
        return BodyTextFormatter.validationNotice(for: caseBodyOverride, mode: effectiveCaseBodyMode)
    }

    private func beautifyRequestBody() {
        do {
            requestBodyTemplate = try BodyTextFormatter.beautifyJSON(requestBodyTemplate)
            requestFormatNotice = BodyEditorNotice(text: "JSON beautified.", kind: .success)
        } catch {
            requestFormatNotice = BodyEditorNotice(text: error.localizedDescription, kind: .error)
        }
    }

    private func beautifyCaseBody() {
        do {
            caseBodyOverride = try BodyTextFormatter.beautifyJSON(caseBodyOverride)
            caseFormatNotice = BodyEditorNotice(text: "JSON beautified.", kind: .success)
        } catch {
            caseFormatNotice = BodyEditorNotice(text: error.localizedDescription, kind: .error)
        }
    }
}

private struct BodyEditorCard<ModeControl: View>: View {
    let title: String
    let modeDetail: String
    @Binding var text: String
    let minHeight: CGFloat
    let isDisabled: Bool
    let emptyText: String
    let notice: BodyEditorNotice?
    let canBeautify: Bool
    let beautify: () -> Void
    @ViewBuilder let modeControl: () -> ModeControl

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    DesignSectionLabel(title)
                    Text(modeDetail)
                        .font(.system(size: 10))
                        .foregroundStyle(APMDesign.ink4)
                        .lineLimit(1)
                }
                Spacer()
                modeControl()
                Button(action: beautify) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(canBeautify ? APMDesign.accent : APMDesign.ink4)
                .background(canBeautify ? APMDesign.accentBg.opacity(0.75) : APMDesign.panel.opacity(0.7))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .disabled(!canBeautify)
                .help("Beautify JSON")
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            ZStack(alignment: .topLeading) {
                CodeTextEditor(
                    text: $text,
                    isEditable: !isDisabled,
                    accessibilityLabel: "\(title) editor"
                )
                    .foregroundStyle(isDisabled ? APMDesign.ink3 : APMDesign.ink)
                    .frame(minHeight: minHeight)
                    .disabled(isDisabled)
                    .opacity(isDisabled ? 0.56 : 1)

                if text.trimmed.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(APMDesign.ink4)
                        .padding(.top, 14)
                        .padding(.leading, 12)
                        .allowsHitTesting(false)
                }
            }
            .background(isDisabled ? APMDesign.panel.opacity(0.65) : APMDesign.card)

            if let notice {
                BodyEditorNoticeView(notice: notice)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }
}

private struct BodySendPreview: Equatable {
    enum Kind {
        case body
        case empty
        case error
    }

    let kind: Kind
    let modeTitle: String
    let text: String

    static func body(modeTitle: String, text: String) -> BodySendPreview {
        BodySendPreview(kind: .body, modeTitle: modeTitle, text: text)
    }

    static func empty(modeTitle: String) -> BodySendPreview {
        BodySendPreview(kind: .empty, modeTitle: modeTitle, text: "No body will be sent.")
    }

    static func error(_ text: String) -> BodySendPreview {
        BodySendPreview(kind: .error, modeTitle: "Preview", text: text)
    }
}

private struct BodySendPreviewView: View {
    let preview: BodySendPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Send Body Preview")
                Text(preview.modeTitle)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(preview.kind == .error ? APMDesign.statusColor(500) : APMDesign.ink3)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(preview.kind == .error ? APMDesign.statusColor(500).opacity(0.08) : APMDesign.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            ScrollView {
                Text(preview.text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(preview.kind == .error ? APMDesign.statusColor(500) : APMDesign.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 150, maxHeight: 190)
            .background(preview.kind == .error ? APMDesign.statusColor(500).opacity(0.05) : APMDesign.card)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(preview.kind == .error ? APMDesign.statusColor(500).opacity(0.35) : APMDesign.line, lineWidth: 1)
        }
    }
}

private struct RequestBodyModeSelector: View {
    @Binding var selection: RequestBodyMode

    var body: some View {
        Menu {
            ForEach(RequestBodyMode.allCases, id: \.rawValue) { mode in
                Button(mode.title) {
                    selection = mode
                }
            }
        } label: {
            BodyModeSelectorLabel(title: selection.title)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

private struct CaseBodyModeSelector: View {
    @Binding var selection: String
    let isLocked: Bool

    var body: some View {
        if isLocked {
            BodyModeSelectorLabel(title: title)
        } else {
            Menu {
                Button("Use request body") {
                    selection = "inherit"
                }
                Divider()
                ForEach(RequestBodyMode.allCases, id: \.rawValue) { mode in
                    Button(mode.title) {
                        selection = mode.rawValue
                    }
                }
            } label: {
                BodyModeSelectorLabel(title: title)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var title: String {
        if selection == "inherit" {
            return "Inherit"
        }
        return RequestBodyMode(rawValue: selection)?.title ?? "Inherit"
    }
}

private struct BodyModeSelectorLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(APMDesign.ink2)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(APMDesign.ink4)
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .stroke(APMDesign.line2, lineWidth: 1)
        }
    }
}

private struct BodyEditorNotice: Equatable {
    enum Kind {
        case info
        case success
        case error
    }

    let text: String
    let kind: Kind
}

private struct BodyEditorNoticeView: View {
    let notice: BodyEditorNotice

    var body: some View {
        Label(notice.text, systemImage: iconName)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(foregroundColor)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(backgroundColor)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(borderColor)
                    .frame(height: 1)
            }
            .help(notice.text)
    }

    private var iconName: String {
        switch notice.kind {
        case .info:
            return "info.circle"
        case .success:
            return "checkmark.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    private var foregroundColor: Color {
        switch notice.kind {
        case .info:
            return APMDesign.ink3
        case .success:
            return APMDesign.statusColor(200)
        case .error:
            return APMDesign.statusColor(500)
        }
    }

    private var backgroundColor: Color {
        switch notice.kind {
        case .info:
            return APMDesign.panel
        case .success:
            return APMDesign.statusColor(200).opacity(0.08)
        case .error:
            return APMDesign.statusColor(500).opacity(0.08)
        }
    }

    private var borderColor: Color {
        switch notice.kind {
        case .info:
            return APMDesign.line
        case .success:
            return APMDesign.statusColor(200).opacity(0.25)
        case .error:
            return APMDesign.statusColor(500).opacity(0.25)
        }
    }
}

private enum BodyTextFormatter {
    static func detail(for mode: RequestBodyMode) -> String {
        switch mode {
        case .none:
            return "No body"
        case .json:
            return "application/json"
        case .text:
            return "text/plain"
        case .formURLEncoded:
            return "application/x-www-form-urlencoded"
        }
    }

    static func canBeautify(_ text: String, mode: RequestBodyMode) -> Bool {
        mode == .json && !text.trimmed.isEmpty && !containsTemplateTokens(text)
    }

    static func validationNotice(for text: String, mode: RequestBodyMode) -> BodyEditorNotice? {
        guard mode == .json else {
            return nil
        }
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else {
            return nil
        }
        guard !containsTemplateTokens(trimmed) else {
            return BodyEditorNotice(text: "Templated JSON resolves before send.", kind: .info)
        }
        if containsSmartQuotes(trimmed) {
            return BodyEditorNotice(
                text: "Invalid JSON: smart quotes detected. Use straight double quotes (\").",
                kind: .error
            )
        }
        do {
            _ = try parseJSON(trimmed)
            return nil
        } catch {
            return BodyEditorNotice(text: "Invalid JSON: \(error.localizedDescription)", kind: .error)
        }
    }

    static func beautifyJSON(_ text: String) throws -> String {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else {
            throw BodyTextFormatError.empty
        }
        guard !containsTemplateTokens(trimmed) else {
            throw BodyTextFormatError.templated
        }

        let object = try parseJSON(trimmed)
        guard JSONSerialization.isValidJSONObject(object) else {
            throw BodyTextFormatError.unsupportedTopLevel
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? trimmed
    }

    static func previewText(for text: String, mode: RequestBodyMode) -> String {
        guard mode == .json else {
            return text
        }
        guard !containsTemplateTokens(text), let pretty = try? beautifyJSON(text) else {
            return text
        }
        return pretty
    }

    private static func parseJSON(_ text: String) throws -> Any {
        guard let data = text.data(using: .utf8) else {
            throw BodyTextFormatError.encoding
        }
        return try JSONSerialization.jsonObject(with: data, options: [])
    }

    private static func containsTemplateTokens(_ text: String) -> Bool {
        text.contains("{{") || text.contains("}}")
    }

    private static func containsSmartQuotes(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x2018, 0x2019, 0x201C, 0x201D:
                return true
            default:
                return false
            }
        }
    }
}

private enum BodyTextFormatError: LocalizedError {
    case empty
    case templated
    case unsupportedTopLevel
    case encoding

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Body is empty."
        case .templated:
            return "Templated JSON is left unchanged."
        case .unsupportedTopLevel:
            return "JSON must be an object or array to beautify."
        case .encoding:
            return "Body is not valid UTF-8."
        }
    }
}

private struct AuthTabView: View {
    @Binding var auth: RequestAuth
    let isDirty: Bool
    let errorMessage: String?
    let saveAuth: () -> Void
    let discardAuth: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("Auth")
                Picker("Auth type", selection: $auth.type) {
                    ForEach(RequestAuthType.allCases, id: \.rawValue) { type in
                        Text(type.title).tag(type)
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(APMDesign.panel)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(APMDesign.line)
                    .frame(height: 1)
            }

            if isDirty || errorMessage != nil {
                dirtyBar
            }

            VStack(spacing: 0) {
                switch auth.type {
                case .none:
                    Text("No auth headers will be added.")
                        .font(.system(size: 12))
                        .foregroundStyle(APMDesign.ink3)
                        .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
                case .bearer:
                    compactAuthRow("Token", text: $auth.bearerToken, prompt: "{{apiToken}}")
                case .basic:
                    compactAuthRow("Username", text: $auth.username, prompt: "{{username}}")
                    Divider()
                    compactAuthRow("Password", text: $auth.password, prompt: "{{password}}")
                case .apiKeyHeader:
                    compactAuthRow("Header", text: $auth.apiKeyHeader, prompt: "x-api-key")
                    Divider()
                    compactAuthRow("Value", text: $auth.apiKeyValue, prompt: "{{apiKey}}")
                }
            }
            .padding(10)
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(isDirty ? APMDesign.accent : APMDesign.line, lineWidth: 1)
        }
    }

    private func compactAuthRow(_ title: String, text: Binding<String>, prompt: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink4)
                .frame(width: 92, alignment: .leading)
            TextField(prompt, text: text)
                .font(.system(size: 12, design: .monospaced))
        }
        .frame(height: 32)
    }

    private var dirtyBar: some View {
        HStack(spacing: 10) {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Label("Request auth changed", systemImage: "circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(APMDesign.accent)
            }
            Spacer()
            Button("Discard", action: discardAuth)
            Button("Save", action: saveAuth)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(APMDesign.accentBg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.accentLine)
                .frame(height: 1)
        }
    }
}

private struct AINotesTabView: View {
    let summary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DesignSectionLabel("AI Notes")
            Text(summary)
                .font(.system(size: 12))
                .foregroundStyle(APMDesign.ink3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(APMDesign.card)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(APMDesign.line, lineWidth: 1)
                }
        }
        .padding(10)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }
}

private struct DenseKeyValueEditor: View {
    let title: String
    @Binding var text: String
    let minHeight: CGFloat
    let isDisabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink3)
            CodeTextEditor(
                text: $text,
                isEditable: !isDisabled,
                accessibilityLabel: "\(title) editor"
            )
                .frame(minHeight: minHeight)
                .padding(5)
                .background(isDisabled ? APMDesign.readOnlyField : APMDesign.card)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(APMDesign.line, lineWidth: 1)
                }
                .disabled(isDisabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EditableKeyValueRow: Identifiable, Equatable {
    let id: UUID
    var key: String
    var value: String

    init(id: UUID = UUID(), key: String = "", value: String = "") {
        self.id = id
        self.key = key
        self.value = value
    }
}

private enum RequestURLParts {
    static func queryText(from url: String) -> String {
        let withoutFragment = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? url
        guard let queryStart = withoutFragment.firstIndex(of: "?") else {
            return ""
        }

        let query = String(withoutFragment[withoutFragment.index(after: queryStart)...])
        guard !query.isEmpty else {
            return ""
        }

        return query
            .split(separator: "&", omittingEmptySubsequences: false)
            .compactMap { item -> String? in
                guard !item.isEmpty else {
                    return nil
                }

                let itemText = String(item)
                if let equals = itemText.firstIndex(of: "=") {
                    let key = String(itemText[..<equals]).removingPercentEncoding ?? String(itemText[..<equals])
                    let value = String(itemText[itemText.index(after: equals)...]).removingPercentEncoding ?? String(itemText[itemText.index(after: equals)...])
                    return "\(key): \(value)"
                }
                let key = itemText.removingPercentEncoding ?? itemText
                return "\(key):"
            }
            .joined(separator: "\n")
    }

    static func replacingQuery(in url: String, with queryText: String) -> String {
        let fragmentSplit = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let mainURL = fragmentSplit.first.map(String.init) ?? url
        let fragmentSuffix = fragmentSplit.count > 1 ? "#\(fragmentSplit[1])" : ""
        let base = mainURL.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? mainURL
        let query = queryString(from: queryText)

        if query.isEmpty {
            return base + fragmentSuffix
        }

        return "\(base)?\(query)\(fragmentSuffix)"
    }

    private static func queryString(from queryText: String) -> String {
        queryText
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { rawLine -> String? in
                let line = String(rawLine).trimmed
                guard !line.isEmpty else {
                    return nil
                }

                let separator = line.firstIndex(of: ":") ?? line.firstIndex(of: "=")
                guard let separator else {
                    return line
                }

                let key = String(line[..<separator]).trimmed
                let value = String(line[line.index(after: separator)...]).trimmed
                guard !key.isEmpty else {
                    return nil
                }
                return "\(key)=\(value)"
            }
            .joined(separator: "&")
    }
}

private struct EditableKeyValueTable: View {
    let title: String
    @Binding var text: String
    let minHeight: CGFloat
    let isDisabled: Bool

    @State private var rows: [EditableKeyValueRow] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(APMDesign.ink3)
                Spacer()
                Button(action: appendRow) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
                .help("Add row")
            }

            VStack(spacing: 0) {
                keyValueHeader

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach($rows) { $row in
                            EditableKeyValueRowView(
                                row: $row,
                                isDisabled: isDisabled,
                                delete: {
                                    removeRow(id: row.id)
                                }
                            )
                            Divider()
                                .overlay(APMDesign.line)
                        }

                        if rows.isEmpty {
                            Text("No rows")
                                .font(.system(size: 12))
                                .foregroundStyle(APMDesign.ink3)
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                    }
                }
                .frame(minHeight: minHeight)
            }
            .background(isDisabled ? APMDesign.readOnlyField : APMDesign.card)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(APMDesign.line, lineWidth: 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            rows = Self.rows(from: text)
        }
        .onChange(of: text) { _, newValue in
            guard newValue != Self.serialize(rows) else {
                return
            }
            rows = Self.rows(from: newValue)
        }
        .onChange(of: rows) { _, newRows in
            let next = Self.serialize(newRows)
            guard next != text else {
                return
            }
            text = next
        }
    }

    private var keyValueHeader: some View {
        HStack(spacing: 0) {
            Text("Key")
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1)
            Text("Value")
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1)
            Text("")
                .frame(width: 30)
        }
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .textCase(.uppercase)
        .foregroundStyle(APMDesign.ink3)
        .frame(height: 24)
        .padding(.leading, 8)
        .background(APMDesign.panel)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }

    private func appendRow() {
        rows.append(EditableKeyValueRow())
    }

    private func removeRow(id: UUID) {
        rows.removeAll { $0.id == id }
    }

    private static func rows(from text: String) -> [EditableKeyValueRow] {
        let parsedRows = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { rawLine -> EditableKeyValueRow? in
                let line = String(rawLine).trimmed
                guard !line.isEmpty else {
                    return nil
                }

                if let separator = line.firstIndex(of: ":") ?? line.firstIndex(of: "=") {
                    let key = String(line[..<separator]).trimmed
                    let value = String(line[line.index(after: separator)...]).trimmed
                    return EditableKeyValueRow(key: key, value: value)
                }

                return EditableKeyValueRow(key: line, value: "")
            }

        return parsedRows.isEmpty ? [EditableKeyValueRow()] : parsedRows
    }

    private static func serialize(_ rows: [EditableKeyValueRow]) -> String {
        rows
            .map { row in
                (key: row.key.trimmed, value: row.value.trimmed)
            }
            .filter { row in
                !row.key.isEmpty || !row.value.isEmpty
            }
            .map { row in
                "\(row.key): \(row.value)"
            }
            .joined(separator: "\n")
    }
}

private struct EditableKeyValueRowView: View {
    @Binding var row: EditableKeyValueRow
    let isDisabled: Bool
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            keyValueCell("key", text: $row.key)

            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1, height: 30)

            keyValueCell("value", text: $row.value)

            Rectangle()
                .fill(APMDesign.line)
                .frame(width: 1, height: 30)

            Button(action: delete) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .foregroundStyle(APMDesign.ink4)
            .disabled(isDisabled)
            .help("Remove row")
        }
        .background(isDisabled ? APMDesign.readOnlyField : APMDesign.card)
    }

    private func keyValueCell(_ prompt: String, text: Binding<String>) -> some View {
        Group {
            if isDisabled {
                Text(text.wrappedValue.isEmpty ? prompt : text.wrappedValue)
                    .foregroundStyle(text.wrappedValue.isEmpty ? APMDesign.ink3 : APMDesign.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(prompt, text: text)
                    .textFieldStyle(.plain)
                    .foregroundStyle(APMDesign.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.horizontal, 8)
        .frame(height: 30)
    }
}

private struct CaseDetailView: View {
    let request: APIRequest
    @Binding var draft: EditableCaseDraft
    let isDraftCase: Bool
    let isDirty: Bool
    let errorMessage: String?
    let duplicateCase: () -> Void
    let saveCase: () -> Void
    let discardChanges: () -> Void
    let saveAsNewCase: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            caseToolbar
            if isDirty {
                dirtyBar
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }

            compactTextRow("Description", text: $draft.description, prompt: "What this case is for")
        }
        .background(isDirty ? APMDesign.accentBg : APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(isDirty ? APMDesign.accent : APMDesign.line, lineWidth: 1)
        }
    }

    private var caseToolbar: some View {
        HStack(spacing: 8) {
            DesignSectionLabel(isDraftCase ? "Draft" : "Case")

            Group {
                if lockedForEditing {
                    Text(draft.name.trimmed.isEmpty ? "Untitled case" : draft.name)
                        .foregroundStyle(APMDesign.ink3)
                        .frame(maxWidth: 240, alignment: .leading)
                } else {
                    TextField("Case name", text: $draft.name)
                        .textFieldStyle(.plain)
                        .foregroundStyle(APMDesign.ink)
                        .frame(maxWidth: 240)
                }
            }
            .font(.system(size: 13, weight: .semibold))

            if isDraftCase {
                Text("Unsaved")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(APMDesign.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(APMDesign.accentBg)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }

            Spacer()

            if isDraftCase {
                Button(action: saveAsNewCase) {
                    Label("Save as Case", systemImage: "tray.and.arrow.down")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.accent)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(APMDesign.accentBg.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            Button(action: duplicateCase) {
                Label("Duplicate Case", systemImage: "doc.on.doc")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(APMDesign.accent)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(APMDesign.accentBg.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 4))

            Button {
                draft.isLocked.toggle()
            } label: {
                Label(draft.isLocked ? "Unlock" : "Lock", systemImage: draft.isLocked ? "lock.open" : "lock.fill")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(APMDesign.accent)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(APMDesign.accentBg.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .help(draft.isLocked ? "Unlock case editing" : "Lock case editing")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(APMDesign.panel)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }

    private var dirtyBar: some View {
        HStack(spacing: 10) {
            Label("Unsaved changes", systemImage: "circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(APMDesign.accent)
            Spacer()
            Button("Discard", action: discardChanges)
            Button("Save as New", action: saveAsNewCase)
                .disabled(!canSubmit)
            Button("Save", action: saveCase)
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmit)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(APMDesign.accentBg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.accentLine)
                .frame(height: 1)
        }
    }

    private func compactTextRow(_ title: String, text: Binding<String>, prompt: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink4)
                .frame(width: 92, alignment: .leading)
            Group {
                if lockedForEditing {
                    Text(text.wrappedValue.trimmed.isEmpty ? prompt : text.wrappedValue)
                        .foregroundStyle(text.wrappedValue.trimmed.isEmpty ? APMDesign.ink4 : APMDesign.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField(prompt, text: text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .foregroundStyle(APMDesign.ink)
                }
            }
            .font(.system(size: 12))
            .lineLimit(1...2)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minHeight: 26, alignment: .leading)
            .background(lockedForEditing ? APMDesign.panel.opacity(0.65) : APMDesign.card)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(APMDesign.line, lineWidth: 1)
            }
        }
        .frame(minHeight: 30)
        .padding(.horizontal, 10)
    }

    private var lockedForEditing: Bool {
        draft.isLocked
    }

    private var canSubmit: Bool {
        !draft.name.trimmed.isEmpty
    }

}

private struct HistorySaveAsCaseSheet: View {
    let entry: RequestHistoryEntry
    let save: (String, String) -> Bool

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var description: String
    @State private var errorMessage: String?

    init(entry: RequestHistoryEntry, save: @escaping (String, String) -> Bool) {
        self.entry = entry
        self.save = save
        _name = State(initialValue: Self.defaultName(for: entry))
        _description = State(initialValue: Self.defaultDescription(for: entry))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Save History as Case")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(APMDesign.ink)
                    Text(summaryLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(APMDesign.ink3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Case Name")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(APMDesign.ink3)
                    TextField("Case name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .foregroundStyle(APMDesign.ink)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Description")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(APMDesign.ink3)
                    TextField("Description", text: $description, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .foregroundStyle(APMDesign.ink)
                        .lineLimit(2...4)
                }

                HStack(spacing: 8) {
                    Text("Params")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(APMDesign.ink4)
                    Text("\(entry.caseVariables.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(APMDesign.ink3)
                    Text("Headers")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(APMDesign.ink4)
                    Text("\(entry.caseHeaderOverrides.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(APMDesign.ink3)
                    Spacer()
                }
                .padding(10)
                .background(APMDesign.panel)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
            .padding(18)
            .background(APMDesign.bg)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        submit()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmed.isEmpty)
                }
            }
        }
        .frame(width: 520, height: 320)
        .preferredColorScheme(.light)
        .tint(APMDesign.accent)
    }

    private var summaryLine: String {
        "\(entry.method.rawValue) \(entry.statusCode.map(String.init) ?? "failed") · \(entry.url)"
    }

    private func submit() {
        guard !name.trimmed.isEmpty else {
            errorMessage = "Case name is required."
            return
        }

        guard save(name, description) else {
            errorMessage = "History could not be saved as a case."
            return
        }

        dismiss()
    }

    private static func defaultName(for entry: RequestHistoryEntry) -> String {
        let time = compactTime(from: entry.createdAt)
        if let caseName = entry.caseName?.trimmed, !caseName.isEmpty, caseName != "Draft" {
            return "\(caseName) \(time)"
        }

        return "History \(time)"
    }

    private static func defaultDescription(for entry: RequestHistoryEntry) -> String {
        if let description = entry.caseDescription?.trimmed, !description.isEmpty {
            return description
        }

        let status = entry.statusCode.map { "status \($0)" } ?? "failed"
        return "\(entry.method.rawValue) \(status) from \(compactTime(from: entry.createdAt)). \(entry.url)"
    }

    private static func compactTime(from isoString: String) -> String {
        if let separatorIndex = isoString.firstIndex(of: "T") {
            let time = String(isoString[isoString.index(after: separatorIndex)..<isoString.endIndex])
                .replacingOccurrences(of: "Z", with: "")
            return String(time.prefix(8))
        }

        let shortID = isoString.replacingOccurrences(of: "hist_", with: "").prefix(8)
        return String(shortID)
    }
}

private struct ResponsePaneView: View {
    let request: APIRequest?
    let requestCase: RequestCase?
    let environment: APIEnvironment?
    let state: RequestRunState
    let historyEntries: [RequestHistoryEntry]

    @State private var selectedTab: ResponseDetailTab = .body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            responseToolbar

            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)

            if request != nil, requestCase != nil, environment != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        responseContent
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Spacer()
                ContentUnavailableView("No Request", systemImage: "tray")
            }
        }
        .background(APMDesign.bg)
    }

    private var responseToolbar: some View {
        HStack(spacing: 0) {
            responseTab(.request)
            responseTab(.body)
            responseTab(.headers)
            Spacer()
            statusLabel
        }
        .frame(height: 30)
        .padding(.horizontal, 10)
        .background(APMDesign.panel)
    }

    private func responseTab(_ tab: ResponseDetailTab) -> some View {
        Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 4) {
                Text(tab.title)
                if tab == .headers, let count = headerCount, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                }
            }
            .font(.system(size: 11, weight: selectedTab == tab ? .semibold : .medium))
            .foregroundStyle(selectedTab == tab ? APMDesign.accent : APMDesign.ink3)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .overlay(alignment: .bottom) {
                if selectedTab == tab {
                    Rectangle()
                        .fill(APMDesign.accent)
                        .frame(height: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var responseContent: some View {
        switch state {
        case .idle:
            idleResponseView
        case .sending(let plan):
            planSummary(plan)
            ProgressView("Sending request")
                .frame(maxWidth: .infinity, minHeight: 110)
        case .succeeded(let result):
            resultView(result)
        case .history(let entry):
            historyResultView(entry)
        case .failed(let message):
            ContentUnavailableView(
                "Request Failed",
                systemImage: "exclamationmark.triangle",
                description: Text(message)
            )
            .frame(maxWidth: .infinity, minHeight: 110)
        }
    }

    private var idleResponseView: some View {
        VStack(spacing: 8) {
            Image(systemName: "paperplane")
                .font(.system(size: 30))
                .foregroundStyle(APMDesign.ink4)
            Text("Ready to Send")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(APMDesign.ink3)
            Text("Run this case against the selected environment.")
                .font(.system(size: 12))
                .foregroundStyle(APMDesign.ink4)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 110)
    }

    private var statusLabel: some View {
        Group {
            switch state {
            case .idle:
                Text("Not sent")
            case .sending:
                Text("Sending")
            case .succeeded(let result):
                Text("\(result.statusCode) · \(result.durationMilliseconds) ms")
            case .history(let entry):
                Text(historyStatusText(entry))
            case .failed:
                Text("Failed")
            }
        }
        .font(.caption)
        .foregroundStyle(APMDesign.ink3)
    }

    private var headerCount: Int? {
        switch state {
        case .succeeded(let result):
            return result.responseHeaders.count
        case .history(let entry):
            return entry.responseHeaders.count
        default:
            return nil
        }
    }

    private func planSummary(_ plan: ResolvedHTTPRequest) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("URL", value: plan.displayURL)
                .textSelection(.enabled)
        }
    }

    private func resultView(_ result: RequestRunResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            responseSummary(result)

            switch selectedTab {
            case .request:
                requestSnapshotView(
                    url: result.plan.displayURL,
                    headers: result.plan.displayHeaders,
                    body: result.plan.displayBody ?? ""
                )
            case .body:
                responseBodyView(result.responseBody)
            case .headers:
                responseHeadersView(result.responseHeaders)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historyResultView(_ entry: RequestHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            historySummary(entry)
            historyDetailPanel(entry)
            if let errorMessage = entry.errorMessage, !errorMessage.trimmed.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(APMDesign.card)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            switch selectedTab {
            case .request:
                requestSnapshotView(
                    url: entry.url,
                    headers: entry.requestHeaders,
                    body: entry.requestBody
                )
            case .body:
                responseBodyView(entry.responseBody)
            case .headers:
                responseHeadersView(entry.responseHeaders)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historyDetailPanel(_ entry: RequestHistoryEntry) -> some View {
        HStack(spacing: 18) {
            detailMetric("Case", entry.caseName ?? "Draft")
            detailMetric("Created", entry.createdAt)
            detailMetric("Request headers", "\(entry.requestHeaders.count)")
            detailMetric("Headers", "\(entry.responseHeaders.count)")
            detailMetric("Body", entry.responseSizeBytes.map { "\($0) B" } ?? "Unknown")
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func requestSnapshotView(url: String, headers: [String: String], body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                DesignSectionLabel("Resolved Request")
                Text(url)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(APMDesign.ink)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(APMDesign.card)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(APMDesign.line, lineWidth: 1)
            }

            responseHeadersView(
                headers,
                title: "Request Headers",
                emptyMessage: "No request headers."
            )

            VStack(alignment: .leading, spacing: 6) {
                DesignSectionLabel("Request Body")
                Text(body.trimmed.isEmpty ? "No request body." : body)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(body.trimmed.isEmpty ? APMDesign.ink4 : APMDesign.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(APMDesign.card)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(APMDesign.line, lineWidth: 1)
            }
        }
    }

    private func detailMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink4)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(APMDesign.ink2)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .frame(maxWidth: 210, alignment: .leading)
    }

    private func responseSummary(_ result: RequestRunResult) -> some View {
        HStack(spacing: 14) {
            Text("\(result.statusCode)")
                .foregroundStyle(APMDesign.statusColor(result.statusCode))
            Text("\(result.durationMilliseconds) ms")
            Text("\(result.responseSizeBytes) B")
            Divider()
                .frame(height: 16)
            Text(result.plan.displayURL)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(APMDesign.ink3)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(APMDesign.panel)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func historySummary(_ entry: RequestHistoryEntry) -> some View {
        HStack(spacing: 14) {
            Text(entry.statusCode.map(String.init) ?? "Failed")
                .foregroundStyle(APMDesign.statusColor(entry.statusCode))
            if let duration = entry.durationMilliseconds {
                Text("\(duration) ms")
            }
            if let bytes = entry.responseSizeBytes {
                Text("\(bytes) B")
            }
            Divider()
                .frame(height: 16)
            Text(entry.url)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
            Text("History")
                .foregroundStyle(APMDesign.ink4)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(APMDesign.ink3)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(APMDesign.panel)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func responseBodyView(_ body: String) -> some View {
        ScrollView {
            Text(body.isEmpty ? "[Empty response]" : body)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(APMDesign.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(maxHeight: 260)
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func responseHeadersView(
        _ headers: [String: String],
        title: String? = nil,
        emptyMessage: String = "No response headers."
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                DesignSectionLabel(title)
                    .padding(.horizontal, 10)
                    .padding(.top, 9)
                    .padding(.bottom, headers.isEmpty ? 0 : 7)
            }
            if headers.isEmpty {
                Text(emptyMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(APMDesign.ink4)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
            } else {
                ForEach(headers.sorted(by: { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }), id: \.key) { key, value in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(key)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(APMDesign.ink3)
                            .frame(width: 210, alignment: .leading)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(value)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(APMDesign.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(APMDesign.line.opacity(0.8))
                            .frame(height: 1)
                    }
                }
            }
        }
        .background(APMDesign.card)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func historyStatusText(_ entry: RequestHistoryEntry) -> String {
        if entry.errorMessage != nil {
            return "Failed"
        }

        let status = entry.statusCode.map(String.init) ?? "History"
        if let duration = entry.durationMilliseconds {
            return "\(status) · \(duration) ms"
        }
        return status
    }
}

private enum ResponseDetailTab {
    case request
    case body
    case headers

    var title: String {
        switch self {
        case .request:
            return "Request"
        case .body:
            return "Body"
        case .headers:
            return "Headers"
        }
    }
}

private struct HistorySidebarView: View {
    let historyEntries: [RequestHistoryEntry]
    let selectedHistoryID: RequestHistoryEntry.ID?
    let viewHistory: (RequestHistoryEntry) -> Void
    let restoreHistory: (RequestHistoryEntry) -> Void
    let saveHistoryAsCase: (RequestHistoryEntry) -> Void
    let deleteHistory: (RequestHistoryEntry) -> Void
    let clearHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DesignSectionLabel("History")
                Text("\(historyEntries.count)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(APMDesign.ink4)
                Spacer()
                Menu {
                    Button(role: .destructive) {
                        clearHistory()
                    } label: {
                        Label("Clear History", systemImage: "trash")
                    }
                    .disabled(historyEntries.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .foregroundStyle(APMDesign.ink3)
                .help("History actions")
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(APMDesign.panel)

            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)

            if historyEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 24))
                        .foregroundStyle(APMDesign.ink4)
                    Text("No history yet")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(APMDesign.ink3)
                    Text("Runs for this request will appear here.")
                        .font(.system(size: 11))
                        .foregroundStyle(APMDesign.ink4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(historyEntries) { entry in
                            HistorySidebarRowView(
                                entry: entry,
                                isSelected: selectedHistoryID == entry.id,
                                view: {
                                    viewHistory(entry)
                                },
                                restore: {
                                    restoreHistory(entry)
                                },
                                saveAsCase: {
                                    saveHistoryAsCase(entry)
                                },
                                delete: {
                                    deleteHistory(entry)
                                }
                            )
                        }
                    }
                }
            }
        }
        .background(APMDesign.bg)
    }
}

private struct HistorySidebarRowView: View {
    let entry: RequestHistoryEntry
    let isSelected: Bool
    let view: () -> Void
    let restore: () -> Void
    let saveAsCase: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                MethodBadge(method: entry.method)
                    .frame(width: 44, alignment: .leading)
                Text(statusText)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(compactDate)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(APMDesign.ink4)
                    .lineLimit(1)
            }

            Text(entry.url)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(APMDesign.ink2)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 6) {
                Text(entry.caseName ?? "Draft")
                    .font(.system(size: 10, weight: .medium))
                .foregroundStyle(APMDesign.ink3)
                .lineLimit(1)
                Spacer()
                Button(action: view) {
                    Label("View", systemImage: "doc.text.magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.ink3)
                .help("View full response")

                Button(action: restore) {
                    Label("Restore", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.ink3)
                .help("Restore this run into Draft")

                Button(action: saveAsCase) {
                    Label("Case", systemImage: "tray.and.arrow.down")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.accent)
                .help("Save this history as a case")

                Button(action: delete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.ink4)
                .help("Delete this history")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: view)
        .background(isSelected ? APMDesign.accentBg : APMDesign.card)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(APMDesign.accent)
                    .frame(width: 3)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }

    private var statusText: String {
        if entry.errorMessage != nil {
            return "Failed"
        }

        let status = entry.statusCode.map(String.init) ?? "No status"
        if let duration = entry.durationMilliseconds {
            return "\(status) · \(duration) ms"
        }
        return status
    }

    private var statusColor: Color {
        guard entry.errorMessage == nil else {
            return APMDesign.statusColor(500)
        }
        return APMDesign.statusColor(entry.statusCode)
    }

    private var compactDate: String {
        if let separatorIndex = entry.createdAt.firstIndex(of: "T") {
            return String(entry.createdAt[entry.createdAt.index(after: separatorIndex)..<entry.createdAt.endIndex])
                .replacingOccurrences(of: "Z", with: "")
        }
        return entry.createdAt
    }
}

private struct HistoryRowView: View {
    let entry: RequestHistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                MethodBadge(method: entry.method)
                    .frame(width: 48, alignment: .leading)
                Text(statusText)
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: 96, alignment: .leading)
                Spacer(minLength: 8)
                Text(entry.createdAt)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(APMDesign.ink4)
                    .lineLimit(1)
                    .frame(width: 118, alignment: .trailing)
            }
            Text(entry.url)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(APMDesign.ink2)
                .lineLimit(1)
                .textSelection(.enabled)

            if let errorMessage = entry.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            } else if !entry.responseBodyPreview.isEmpty {
                Text(entry.responseBodyPreview)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(APMDesign.ink3)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(APMDesign.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(APMDesign.line)
                .frame(height: 1)
        }
    }

    private var statusText: String {
        if entry.errorMessage != nil {
            return "Failed"
        }

        let status = entry.statusCode.map(String.init) ?? "No status"
        if let duration = entry.durationMilliseconds {
            return "\(status) · \(duration) ms"
        }
        return status
    }

    private var statusColor: Color {
        guard entry.errorMessage == nil else {
            return APMDesign.statusColor(500)
        }
        return APMDesign.statusColor(entry.statusCode)
    }
}

private struct MethodBadge: View {
    let method: HTTPMethod

    var body: some View {
        Text(method.rawValue)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(0.3)
            .foregroundStyle(APMDesign.methodColor(method))
            .textCase(.uppercase)
            .frame(minWidth: method == .delete ? 46 : 32, alignment: .leading)
    }
}

private struct LockBadge: View {
    var body: some View {
        Label("Locked", systemImage: "lock.fill")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(APMDesign.ink3)
            .background(Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .stroke(APMDesign.line2, lineWidth: 1)
            }
    }
}
