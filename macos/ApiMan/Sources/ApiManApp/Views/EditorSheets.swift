import SwiftUI

private enum InternalAliasGenerator {
    static func requestAlias(
        name: String,
        method: HTTPMethod,
        urlTemplate: String,
        existing: Set<String>
    ) -> String {
        let base = [
            slug(name),
            slug(urlTemplate),
            method.rawValue.lowercased()
        ].first { !$0.isEmpty } ?? "request"

        return unique(base: base, existing: existing)
    }

    static func caseAlias(name: String, existing: Set<String>) -> String {
        unique(base: slug(name).isEmpty ? "case" : slug(name), existing: existing)
    }

    private static func unique(base: String, existing: Set<String>) -> String {
        if !existing.contains(base) {
            return base
        }

        var index = 2
        while existing.contains("\(base)-\(index)") {
            index += 1
        }
        return "\(base)-\(index)"
    }

    private static func slug(_ rawValue: String) -> String {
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
}

struct FolderPickerOption: Identifiable {
    let id: RequestFolder.ID
    let title: String
}

private extension APICollection {
    var folderPickerOptions: [FolderPickerOption] {
        folders.flatMap { $0.pickerOptions(depth: 0) }
    }
}

private extension RequestFolder {
    func pickerOptions(depth: Int) -> [FolderPickerOption] {
        let prefix = String(repeating: "  ", count: depth)
        return [FolderPickerOption(id: id, title: "\(prefix)\(name)")]
            + folders.flatMap { $0.pickerOptions(depth: depth + 1) }
    }
}

struct NewRequestSheet: View {
    let collections: [APICollection]
    let createRequest: (RequestDraft) -> String?
    let onCreated: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var collectionID: String
    @State private var folderID: String
    @State private var method: HTTPMethod = .get
    @State private var alias = ""
    @State private var name = ""
    @State private var urlTemplate = ""
    @State private var description = ""
    @State private var tags = ""
    @State private var headers = "accept: application/json"
    @State private var aiSummary = ""
    @State private var caseAlias = "default"
    @State private var caseName = "Default"
    @State private var caseDescription = ""
    @State private var caseVariables = ""
    @State private var caseIsLocked = true
    @State private var errorMessage: String?

    init(
        collections: [APICollection],
        defaultCollectionID: APICollection.ID? = nil,
        defaultFolderID: RequestFolder.ID? = nil,
        suggestedTags: [String] = [],
        createRequest: @escaping (RequestDraft) -> String?,
        onCreated: @escaping (String) -> Void
    ) {
        self.collections = collections
        self.createRequest = createRequest
        self.onCreated = onCreated
        _collectionID = State(initialValue: defaultCollectionID ?? collections.first?.id ?? "")
        _folderID = State(initialValue: defaultFolderID ?? "")
        _tags = State(initialValue: suggestedTags.joined(separator: ", "))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Request") {
                    Picker("Collection", selection: $collectionID) {
                        ForEach(collections) { collection in
                            Text(collection.name).tag(collection.id)
                        }
                    }
                    .onChange(of: collectionID) {
                        if !folderOptions(for: collectionID).contains(where: { $0.id == folderID }) {
                            folderID = ""
                        }
                    }

                    Picker("Folder", selection: $folderID) {
                        Text("Collection root").tag("")
                        ForEach(folderOptions(for: collectionID)) { option in
                            Text(option.title).tag(option.id)
                        }
                    }

                    Picker("Method", selection: $method) {
                        ForEach(HTTPMethod.allCases, id: \.self) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }

                    TextField("Name", text: $name)
                    TextField("URL", text: $urlTemplate, prompt: Text("{{host}}/api/users/:userId"))
                    TextField("Description", text: $description, axis: .vertical)
                }

                Section("AI") {
                    TextField("AI Notes", text: $aiSummary, axis: .vertical)
                }

                Section("Headers") {
                    CodeTextEditor(
                        text: $headers,
                        accessibilityLabel: "Request headers editor"
                    )
                        .frame(minHeight: 70)
                }

                Section("Default Case") {
                    TextField("Case name", text: $caseName)
                    TextField("Case description", text: $caseDescription, axis: .vertical)
                    Toggle("Lock case after create", isOn: $caseIsLocked)
                    CodeTextEditor(
                        text: $caseVariables,
                        accessibilityLabel: "Default case variables editor"
                    )
                        .frame(minHeight: 70)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Request")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .frame(width: 580, height: 680)
    }

    private var canSubmit: Bool {
        !collectionID.isEmpty
            && !name.trimmed.isEmpty
            && !urlTemplate.trimmed.isEmpty
            && !caseName.trimmed.isEmpty
    }

    private func submit() {
        do {
            let existingAliases = Set(collections.flatMap { $0.allRequests.map(\.alias) })
            let resolvedAlias = alias.trimmed.isEmpty
                ? InternalAliasGenerator.requestAlias(
                    name: name.trimmed,
                    method: method,
                    urlTemplate: urlTemplate.trimmed,
                    existing: existingAliases
                )
                : alias.trimmed
            let resolvedCaseAlias = caseAlias.trimmed.isEmpty
                ? InternalAliasGenerator.caseAlias(name: caseName.trimmed, existing: [])
                : caseAlias.trimmed

            let requestDraft = RequestDraft(
                collectionID: collectionID,
                folderID: folderID.isEmpty ? nil : folderID,
                alias: resolvedAlias,
                name: name.trimmed,
                description: description.trimmed,
                method: method,
                urlTemplate: urlTemplate.trimmed,
                auth: .none,
                headers: try KeyValueParser.parse(headers),
                bodyMode: .none,
                bodyTemplate: "",
                tags: tags.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty },
                safetyLevel: .safeRead,
                aiSummary: aiSummary.trimmed,
                initialCase: RequestCaseDraft(
                    alias: resolvedCaseAlias,
                    name: caseName.trimmed,
                    description: caseDescription.trimmed,
                    variables: try KeyValueParser.parse(caseVariables),
                    headerOverrides: [:],
                    expectedNotes: "",
                    safetyOverride: nil,
                    isFavorite: false,
                    isLocked: caseIsLocked
                )
            )

            guard let requestID = createRequest(requestDraft) else {
                errorMessage = "Could not create request."
                return
            }

            onCreated(requestID)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func folderOptions(for collectionID: String) -> [FolderPickerOption] {
        collections.first { $0.id == collectionID }?.folderPickerOptions ?? []
    }
}

struct ImportCurlSheet: View {
    let collections: [APICollection]
    let defaultCollectionID: APICollection.ID?
    let defaultFolderID: RequestFolder.ID?
    let suggestedTags: [String]
    let createRequest: (RequestDraft) -> String?
    let createCase: (RequestCaseDraft, APIRequest.ID) -> String?
    let onCreated: (String, String?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var collectionID: String
    @State private var folderID: String
    @State private var curlCommand = ""
    @State private var alias = ""
    @State private var name = ""
    @State private var caseName = ""
    @State private var duplicateAction: CurlDuplicateImportAction = .addCase
    @State private var errorMessage: String?

    init(
        collections: [APICollection],
        defaultCollectionID: APICollection.ID? = nil,
        defaultFolderID: RequestFolder.ID? = nil,
        suggestedTags: [String] = [],
        createRequest: @escaping (RequestDraft) -> String?,
        createCase: @escaping (RequestCaseDraft, APIRequest.ID) -> String?,
        onCreated: @escaping (String, String?) -> Void
    ) {
        self.collections = collections
        self.defaultCollectionID = defaultCollectionID
        self.defaultFolderID = defaultFolderID
        self.suggestedTags = suggestedTags
        self.createRequest = createRequest
        self.createCase = createCase
        self.onCreated = onCreated
        _collectionID = State(initialValue: defaultCollectionID ?? collections.first?.id ?? "")
        _folderID = State(initialValue: defaultFolderID ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Import") {
                    Picker("Collection", selection: $collectionID) {
                        ForEach(collections) { collection in
                            Text(collection.name).tag(collection.id)
                        }
                    }
                    .onChange(of: collectionID) {
                        if !folderOptions(for: collectionID).contains(where: { $0.id == folderID }) {
                            folderID = ""
                        }
                    }

                    Picker("Folder", selection: $folderID) {
                        Text("Collection root").tag("")
                        ForEach(folderOptions(for: collectionID)) { option in
                            Text(option.title).tag(option.id)
                        }
                    }

                    CodeTextEditor(
                        text: $curlCommand,
                        accessibilityLabel: "cURL command editor"
                    )
                        .frame(minHeight: 150)
                }

                Section("Request") {
                    TextField("Request name", text: $name, prompt: Text(previewName))
                        .disabled(duplicateRequest != nil && duplicateAction == .addCase)
                    TextField("Case name", text: $caseName, prompt: Text(previewCaseName))
                }

                if let preview = previewResult {
                    Section("Preview") {
                        LabeledContent("Method", value: preview.method.rawValue)
                        LabeledContent("Original URL", value: preview.url)
                        LabeledContent("URL template", value: preview.urlTemplate)
                        LabeledContent("Auth", value: preview.auth.type.title)
                        LabeledContent("Body", value: preview.bodyMode.title)
                        LabeledContent("Headers", value: "\(preview.headers.count)")
                        if !preview.variables.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Auto Variables")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(preview.variableSources) { source in
                                    HStack {
                                        Text(source.key)
                                            .font(.system(.body, design: .monospaced))
                                        Text(source.value)
                                            .font(.system(.body, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(source.source)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if let duplicateRequest {
                            Picker("Duplicate", selection: $duplicateAction) {
                                ForEach(CurlDuplicateImportAction.allCases) { action in
                                    Text(action.title).tag(action)
                                }
                            }
                            LabeledContent("Existing request", value: duplicateRequest.name)
                        }
                        if !preview.warnings.isEmpty {
                            ForEach(preview.warnings, id: \.self) { warning in
                                Label(warning, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Import cURL")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .frame(width: 640, height: 620)
    }

    private var canSubmit: Bool {
        !collectionID.isEmpty && !curlCommand.trimmed.isEmpty
    }

    private var previewResult: CurlImportResult? {
        try? CurlImportParser.parse(curlCommand)
    }

    private var previewName: String {
        previewResult.map { CurlImportParser.suggestedName(for: $0) } ?? "Imported cURL"
    }

    private var previewCaseName: String {
        previewResult.map { CurlImportParser.suggestedCaseName(for: $0) } ?? "Imported"
    }

    private var duplicateRequest: APIRequest? {
        guard let preview = previewResult,
              let collection = collections.first(where: { $0.id == collectionID }) else {
            return nil
        }

        return collection.allRequests.first { request in
            request.method == preview.method
                && normalizeURLTemplate(request.urlTemplate) == normalizeURLTemplate(preview.urlTemplate)
        }
    }

    private func submit() {
        do {
            var draft = try CurlImportParser.requestDraft(
                from: curlCommand,
                collectionID: collectionID,
                folderID: folderID.isEmpty ? nil : folderID,
                alias: alias,
                name: name,
                suggestedTags: suggestedTags
            )
            if !caseName.trimmed.isEmpty {
                draft.initialCase.name = caseName.trimmed
            }

            if let duplicateRequest, duplicateAction == .addCase {
                guard let caseID = createCase(draft.initialCase, duplicateRequest.id) else {
                    errorMessage = "Could not add imported cURL as a case."
                    return
                }

                onCreated(duplicateRequest.id, caseID)
                dismiss()
                return
            }

            guard let requestID = createRequest(draft) else {
                errorMessage = "Could not import cURL."
                return
            }

            onCreated(requestID, nil)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func folderOptions(for collectionID: String) -> [FolderPickerOption] {
        collections.first { $0.id == collectionID }?.folderPickerOptions ?? []
    }

    private func normalizeURLTemplate(_ value: String) -> String {
        value.trimmed
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .trimmingCharacters(in: CharacterSet(charactersIn: "?&"))
    }
}

enum CurlDuplicateImportAction: String, CaseIterable, Identifiable {
    case addCase
    case createRequest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .addCase:
            return "Add as Case"
        case .createRequest:
            return "Create New Request"
        }
    }
}

struct EditRequestSheet: View {
    let request: APIRequest
    let updateRequest: (RequestUpdateDraft) -> Bool
    let onUpdated: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var method: HTTPMethod
    @State private var alias: String
    @State private var name: String
    @State private var urlTemplate: String
    @State private var description: String
    @State private var tags: String
    @State private var headers: String
    @State private var aiSummary: String
    @State private var errorMessage: String?

    init(
        request: APIRequest,
        updateRequest: @escaping (RequestUpdateDraft) -> Bool,
        onUpdated: @escaping () -> Void
    ) {
        self.request = request
        self.updateRequest = updateRequest
        self.onUpdated = onUpdated
        _method = State(initialValue: request.method)
        _alias = State(initialValue: request.alias)
        _name = State(initialValue: request.name)
        _urlTemplate = State(initialValue: request.urlTemplate)
        _description = State(initialValue: request.description)
        _tags = State(initialValue: request.tags.joined(separator: ", "))
        _headers = State(initialValue: KeyValueParser.format(request.headers))
        _aiSummary = State(initialValue: request.aiSummary)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Request") {
                    Picker("Method", selection: $method) {
                        ForEach(HTTPMethod.allCases, id: \.self) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }

                    TextField("Name", text: $name)
                    TextField("URL", text: $urlTemplate)
                    TextField("Description", text: $description, axis: .vertical)
                }

                Section("AI") {
                    TextField("AI Notes", text: $aiSummary, axis: .vertical)
                }

                Section("Headers") {
                    CodeTextEditor(
                        text: $headers,
                        accessibilityLabel: "Request headers editor"
                    )
                        .frame(minHeight: 90)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Request")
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
                    .disabled(!canSubmit)
                }
            }
        }
        .frame(width: 560, height: 620)
    }

    private var canSubmit: Bool {
        !name.trimmed.isEmpty
            && !urlTemplate.trimmed.isEmpty
    }

    private func submit() {
        do {
            let draft = RequestUpdateDraft(
                alias: alias.trimmed,
                name: name.trimmed,
                description: description.trimmed,
                method: method,
                urlTemplate: urlTemplate.trimmed,
                auth: request.auth,
                headers: try KeyValueParser.parse(headers),
                bodyMode: request.bodyMode,
                bodyTemplate: request.bodyTemplate,
                tags: tags.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty },
                safetyLevel: .safeRead,
                aiSummary: aiSummary.trimmed
            )

            guard updateRequest(draft) else {
                errorMessage = "Could not update request."
                return
            }

            onUpdated()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct NewCaseSheet: View {
    let request: APIRequest
    let sourceCase: RequestCase?
    let createCase: (RequestCaseDraft) -> String?
    let onCreated: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var alias = ""
    @State private var name = ""
    @State private var description = ""
    @State private var variables = ""
    @State private var headerOverrides = ""
    @State private var bodyModeChoice = "inherit"
    @State private var bodyOverride = ""
    @State private var isLocked = true
    @State private var errorMessage: String?

    init(
        request: APIRequest,
        sourceCase: RequestCase? = nil,
        createCase: @escaping (RequestCaseDraft) -> String?,
        onCreated: @escaping (String) -> Void
    ) {
        self.request = request
        self.sourceCase = sourceCase
        self.createCase = createCase
        self.onCreated = onCreated

        if let sourceCase {
            _alias = State(initialValue: Self.copyAlias(for: sourceCase, in: request))
            _name = State(initialValue: Self.copyName(for: sourceCase, in: request))
            _description = State(initialValue: sourceCase.description)
            _variables = State(initialValue: KeyValueParser.format(sourceCase.variables))
            _headerOverrides = State(initialValue: KeyValueParser.format(sourceCase.headerOverrides))
            _bodyModeChoice = State(initialValue: sourceCase.bodyModeOverride?.rawValue ?? "inherit")
            _bodyOverride = State(initialValue: sourceCase.bodyOverride)
            _isLocked = State(initialValue: true)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(request.name) {
                    TextField("Case name", text: $name)
                    TextField("Description", text: $description, axis: .vertical)
                    Toggle("Lock case after create", isOn: $isLocked)
                }

                Section("Variables") {
                    CodeTextEditor(
                        text: $variables,
                        accessibilityLabel: "Case variables editor"
                    )
                        .frame(minHeight: 90)
                }

                Section("Header Overrides") {
                    CodeTextEditor(
                        text: $headerOverrides,
                        accessibilityLabel: "Case header overrides editor"
                    )
                        .frame(minHeight: 70)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(sourceCase == nil ? "New Case" : "Duplicate Case")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sourceCase == nil ? "Create" : "Create Copy") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .frame(width: 520, height: 560)
    }

    private var canSubmit: Bool {
        !name.trimmed.isEmpty
    }

    private func submit() {
        do {
            let resolvedAlias = alias.trimmed.isEmpty
                ? InternalAliasGenerator.caseAlias(
                    name: name.trimmed,
                    existing: Set(request.cases.map(\.alias))
                )
                : alias.trimmed

            let draft = RequestCaseDraft(
                alias: resolvedAlias,
                name: name.trimmed,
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

            guard let caseID = createCase(draft) else {
                errorMessage = "Could not create case."
                return
            }

            onCreated(caseID)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var bodyModeOverride: RequestBodyMode? {
        guard bodyModeChoice != "inherit" else {
            return nil
        }
        return RequestBodyMode(rawValue: bodyModeChoice)
    }

    static func copyAlias(for sourceCase: RequestCase, in request: APIRequest) -> String {
        uniqueCaseValue(
            base: "\(sourceCase.alias)-copy",
            existing: Set(request.cases.map(\.alias))
        )
    }

    static func copyName(for sourceCase: RequestCase, in request: APIRequest) -> String {
        uniqueCaseValue(
            base: "\(sourceCase.name) Copy",
            existing: Set(request.cases.map(\.name))
        )
    }

    private static func uniqueCaseValue(base: String, existing: Set<String>) -> String {
        if !existing.contains(base) {
            return base
        }

        var index = 2
        while existing.contains("\(base) \(index)") {
            index += 1
        }
        return "\(base) \(index)"
    }
}

struct EditCaseSheet: View {
    let request: APIRequest
    let requestCase: RequestCase
    let createCase: (RequestCaseDraft) -> String?
    let updateCase: (RequestCaseDraft) -> Bool
    let onCreated: (String) -> Void
    let onUpdated: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var alias: String
    @State private var name: String
    @State private var description: String
    @State private var variables: String
    @State private var headerOverrides: String
    @State private var bodyModeChoice: String
    @State private var bodyOverride: String
    @State private var isLocked: Bool
    @State private var errorMessage: String?

    init(
        request: APIRequest,
        requestCase: RequestCase,
        createCase: @escaping (RequestCaseDraft) -> String?,
        updateCase: @escaping (RequestCaseDraft) -> Bool,
        onCreated: @escaping (String) -> Void,
        onUpdated: @escaping () -> Void
    ) {
        self.request = request
        self.requestCase = requestCase
        self.createCase = createCase
        self.updateCase = updateCase
        self.onCreated = onCreated
        self.onUpdated = onUpdated
        _alias = State(initialValue: requestCase.alias)
        _name = State(initialValue: requestCase.name)
        _description = State(initialValue: requestCase.description)
        _variables = State(initialValue: KeyValueParser.format(requestCase.variables))
        _headerOverrides = State(initialValue: KeyValueParser.format(requestCase.headerOverrides))
        _bodyModeChoice = State(initialValue: requestCase.bodyModeOverride?.rawValue ?? "inherit")
        _bodyOverride = State(initialValue: requestCase.bodyOverride)
        _isLocked = State(initialValue: requestCase.isLocked)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(request.name) {
                    HStack {
                        Label(isLocked ? "Locked" : "Unlocked", systemImage: isLocked ? "lock.fill" : "lock.open")
                            .foregroundStyle(isLocked ? .secondary : .primary)
                        Spacer()
                        Toggle("Locked", isOn: $isLocked)
                            .labelsHidden()
                    }

                    TextField("Case name", text: $name)
                        .disabled(lockedForEditing)
                    TextField("Description", text: $description, axis: .vertical)
                        .disabled(lockedForEditing)
                }

                Section("Variables") {
                    CodeTextEditor(
                        text: $variables,
                        isEditable: !lockedForEditing,
                        accessibilityLabel: "Case variables editor"
                    )
                        .frame(minHeight: 90)
                        .disabled(lockedForEditing)
                }

                Section("Header Overrides") {
                    CodeTextEditor(
                        text: $headerOverrides,
                        isEditable: !lockedForEditing,
                        accessibilityLabel: "Case header overrides editor"
                    )
                        .frame(minHeight: 70)
                        .disabled(lockedForEditing)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Case")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save as New") {
                        submitAsNew()
                    }
                    .disabled(lockedForEditing || !canSubmit)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .frame(width: 520, height: 560)
    }

    private var canSubmit: Bool {
        !name.trimmed.isEmpty
    }

    private var lockedForEditing: Bool {
        isLocked
    }

    private func submit() {
        do {
            let draft = try draftForSave(asCopy: false)

            guard updateCase(draft) else {
                errorMessage = "Could not update case."
                return
            }

            onUpdated()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitAsNew() {
        do {
            let draft = try draftForSave(asCopy: true)

            guard let caseID = createCase(draft) else {
                errorMessage = "Could not create case."
                return
            }

            onCreated(caseID)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func draftForSave(asCopy: Bool) throws -> RequestCaseDraft {
        let resolvedAlias = asCopy && alias.trimmed == requestCase.alias
            ? NewCaseSheet.copyAlias(for: requestCase, in: request)
            : alias.trimmed
        let resolvedName = asCopy && name.trimmed == requestCase.name
            ? NewCaseSheet.copyName(for: requestCase, in: request)
            : name.trimmed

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

    private var bodyModeOverride: RequestBodyMode? {
        guard bodyModeChoice != "inherit" else {
            return nil
        }
        return RequestBodyMode(rawValue: bodyModeChoice)
    }
}

struct EnvironmentVariablesSheet: View {
    let environments: [APIEnvironment]
    @Binding var selectedEnvironmentID: APIEnvironment.ID?
    let createEnvironment: (String) -> APIEnvironment.ID?
    let updateEnvironment: (APIEnvironment.ID, EnvironmentUpdateDraft) -> Bool
    let deleteEnvironment: (APIEnvironment.ID) -> Bool
    let setDefaultEnvironment: (APIEnvironment.ID) -> Bool
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var selectedID: APIEnvironment.ID?
    @State private var name: String
    @State private var slug: String
    @State private var isDefault: Bool
    @State private var rows: [EnvironmentVariableRow]
    @State private var savedSnapshot: EnvironmentEditorSnapshot
    @State private var errorMessage: String?
    @State private var environmentPendingDeletion: APIEnvironment?
    @State private var pendingEnvironmentAction: EnvironmentPendingAction?
    @State private var isShowingUnsavedEnvironmentAlert = false

    init(
        environments: [APIEnvironment],
        selectedEnvironmentID: Binding<APIEnvironment.ID?>,
        createEnvironment: @escaping (String) -> APIEnvironment.ID?,
        updateEnvironment: @escaping (APIEnvironment.ID, EnvironmentUpdateDraft) -> Bool,
        deleteEnvironment: @escaping (APIEnvironment.ID) -> Bool,
        setDefaultEnvironment: @escaping (APIEnvironment.ID) -> Bool,
        onChanged: @escaping () -> Void = {}
    ) {
        self.environments = environments
        self._selectedEnvironmentID = selectedEnvironmentID
        self.createEnvironment = createEnvironment
        self.updateEnvironment = updateEnvironment
        self.deleteEnvironment = deleteEnvironment
        self.setDefaultEnvironment = setDefaultEnvironment
        self.onChanged = onChanged

        let initialID = selectedEnvironmentID.wrappedValue
            ?? environments.first(where: \.isDefault)?.id
            ?? environments.first?.id
        let initialEnvironment = environments.first { $0.id == initialID } ?? environments.first
        _selectedID = State(initialValue: initialEnvironment?.id)
        _name = State(initialValue: initialEnvironment?.name ?? "")
        _slug = State(initialValue: initialEnvironment?.slug ?? "")
        _isDefault = State(initialValue: initialEnvironment?.isDefault ?? false)
        let initialRows = initialEnvironment.map(Self.rows(from:)) ?? [EnvironmentVariableRow()]
        _rows = State(initialValue: initialRows)
        _savedSnapshot = State(initialValue: EnvironmentEditorSnapshot(
            name: initialEnvironment?.name ?? "",
            slug: initialEnvironment?.slug ?? "",
            isDefault: initialEnvironment?.isDefault ?? false,
            rows: initialRows
        ))
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                environmentList
                    .frame(width: 220)

                Divider()
                    .overlay(APMDesign.line)

                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(APMDesign.bg)
            .navigationTitle("Environments")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        requestDone()
                    }
                }
            }
        }
        .frame(width: 820, height: 560)
        .preferredColorScheme(.light)
        .tint(APMDesign.accent)
        .onChange(of: selectedID) {
            selectedEnvironmentID = selectedID
            loadSelectedEnvironment()
            onChanged()
        }
        .onChange(of: environments) {
            reconcileEnvironmentSelection()
        }
        .onChange(of: rows) {
            errorMessage = nil
        }
        .alert("Delete Environment", isPresented: deleteAlertBinding) {
            Button("Cancel", role: .cancel) {
                environmentPendingDeletion = nil
            }
            Button("Delete", role: .destructive) {
                confirmEnvironmentDeletion()
            }
        } message: {
            if let environmentPendingDeletion {
                Text("Delete \(environmentPendingDeletion.name)? Request history will keep its records, but this environment and its Keychain secrets will be removed.")
            }
        }
        .alert("Unsaved Environment Changes", isPresented: $isShowingUnsavedEnvironmentAlert) {
            Button("Cancel", role: .cancel) {
                pendingEnvironmentAction = nil
            }
            Button("Discard", role: .destructive) {
                discardEnvironmentChanges()
                performPendingEnvironmentAction()
            }
            Button("Save") {
                if saveEnvironmentChanges() {
                    performPendingEnvironmentAction()
                }
            }
        } message: {
            Text("Save changes to \(name.trimmed.isEmpty ? "this environment" : name) before continuing?")
        }
    }

    private var environmentList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Environments")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(APMDesign.ink3)
                Spacer()
                Button(action: requestCreateEnvironment) {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(APMDesign.accent)
                .help("New environment")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(environments) { environment in
                        EnvironmentListRow(
                            environment: environment,
                            isSelected: selectedID == environment.id
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectEnvironment(environment.id)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }

            Divider()
                .overlay(APMDesign.line)

            Button(action: requestCreateEnvironment) {
                Label("New Environment", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(APMDesign.accent)
            .padding(12)
        }
        .background(APMDesign.panel)
    }

    @ViewBuilder
    private var editorPane: some View {
        if let selectedEnvironment {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        environmentField(label: "Name", text: $name)
                        environmentField(label: "Key", text: $slug)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Default environment", isOn: $isDefault)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(APMDesign.ink2)
                        Text("Used when CLI/AI calls do not pass an explicit environment.")
                            .font(.caption)
                            .foregroundStyle(APMDesign.ink4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 240, alignment: .leading)

                    Spacer()

                    VStack(alignment: .trailing, spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                makeDefault(selectedEnvironment)
                            } label: {
                                Label("Set Default", systemImage: "checkmark.circle")
                            }
                            .disabled(selectedEnvironment.isDefault)

                            Button(role: .destructive) {
                                environmentPendingDeletion = selectedEnvironment
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .disabled(environments.count <= 1)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(APMDesign.ink3)

                        Button("Save Environment") {
                            save()
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!isEnvironmentDirty)
                    }
                }

                if isEnvironmentDirty {
                    environmentDirtyBar
                }

                Label("Secret values are stored in macOS Keychain. SQLite keeps references only.", systemImage: "lock")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(APMDesign.ink3)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(APMDesign.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                HStack {
                    Text("Variables")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .textCase(.uppercase)
                        .foregroundStyle(APMDesign.ink3)
                    Spacer()
                    Button(action: appendRow) {
                        Label("Add Variable", systemImage: "plus")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(APMDesign.accent)
                }

                variableTable

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
            .padding(18)
        } else {
            ContentUnavailableView {
                Label("No Environment", systemImage: "slider.horizontal.3")
            } description: {
                Text("Create an environment to resolve request variables.")
            } actions: {
                Button("New Environment", action: requestCreateEnvironment)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedEnvironment: APIEnvironment? {
        environments.first { $0.id == selectedID }
    }

    private var currentSnapshot: EnvironmentEditorSnapshot {
        EnvironmentEditorSnapshot(name: name, slug: slug, isDefault: isDefault, rows: rows)
    }

    private var isEnvironmentDirty: Bool {
        selectedID != nil && currentSnapshot != savedSnapshot
    }

    private var environmentDirtyBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(APMDesign.accent)
                .frame(width: 8, height: 8)
            Text("Unsaved environment changes")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(APMDesign.accent)
            Spacer()
            Button("Discard") {
                discardEnvironmentChanges()
            }
            .buttonStyle(.plain)
            .foregroundStyle(APMDesign.accent)
            Button("Save") {
                save()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(APMDesign.accentBg)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { environmentPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    environmentPendingDeletion = nil
                }
            }
        )
    }

    private var variableTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tableHeader("Key")
                Divider()
                tableHeader("Value")
                Divider()
                    .frame(height: 28)
                tableHeader("Secret")
                    .frame(width: 86)
                Divider()
                    .frame(height: 28)
                Text("")
                    .frame(width: 34)
            }
            .frame(height: 28)
            .background(APMDesign.panel)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach($rows) { $row in
                        EnvironmentVariableRowView(
                            row: $row,
                            canDelete: true,
                            delete: {
                                removeRow(id: row.id)
                            }
                        )
                        Divider()
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(APMDesign.line, lineWidth: 1)
        }
    }

    private func environmentField(label: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(APMDesign.ink3)
                .frame(width: 44, alignment: .leading)
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(APMDesign.ink)
                .font(.system(size: 13))
        }
    }

    private func tableHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .textCase(.uppercase)
            .foregroundStyle(APMDesign.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
    }

    private func requestDone() {
        guard isEnvironmentDirty else {
            dismiss()
            return
        }

        pendingEnvironmentAction = .done
        isShowingUnsavedEnvironmentAlert = true
    }

    private func selectEnvironment(_ environmentID: APIEnvironment.ID) {
        guard environmentID != selectedID else {
            return
        }

        guard isEnvironmentDirty else {
            selectedID = environmentID
            return
        }

        pendingEnvironmentAction = .select(environmentID)
        isShowingUnsavedEnvironmentAlert = true
    }

    private func requestCreateEnvironment() {
        guard isEnvironmentDirty else {
            createNewEnvironment()
            return
        }

        pendingEnvironmentAction = .create
        isShowingUnsavedEnvironmentAlert = true
    }

    private func performPendingEnvironmentAction() {
        guard let action = pendingEnvironmentAction else {
            return
        }

        pendingEnvironmentAction = nil
        switch action {
        case .select(let environmentID):
            selectedID = environmentID
        case .done:
            dismiss()
        case .create:
            createNewEnvironment()
        }
    }

    private func createNewEnvironment() {
        guard let environmentID = createEnvironment("New Environment") else {
            errorMessage = "Environment could not be created."
            return
        }

        selectedID = environmentID
        selectedEnvironmentID = environmentID
        onChanged()
    }

    private func makeDefault(_ environment: APIEnvironment) {
        guard setDefaultEnvironment(environment.id) else {
            errorMessage = "Default environment could not be changed."
            return
        }

        isDefault = true
        onChanged()
    }

    private func confirmEnvironmentDeletion() {
        guard let environment = environmentPendingDeletion else {
            return
        }

        let fallbackID = environments.first { $0.id != environment.id && $0.isDefault }?.id
            ?? environments.first { $0.id != environment.id }?.id

        guard deleteEnvironment(environment.id) else {
            errorMessage = "Environment could not be deleted."
            environmentPendingDeletion = nil
            return
        }

        environmentPendingDeletion = nil
        selectedID = fallbackID
        selectedEnvironmentID = fallbackID
        onChanged()
    }

    private func appendRow() {
        rows.append(EnvironmentVariableRow())
    }

    private func removeRow(id: UUID) {
        guard rows.count > 1 else {
            rows = [EnvironmentVariableRow()]
            return
        }
        rows.removeAll { $0.id == id }
    }

    private func save() {
        _ = saveEnvironmentChanges()
    }

    @discardableResult
    private func saveEnvironmentChanges() -> Bool {
        guard let environmentID = selectedID else {
            errorMessage = "Select an environment first."
            return false
        }

        do {
            let variables = try parsedVariables()
            let draft = EnvironmentUpdateDraft(
                name: name,
                slug: slug,
                variables: variables,
                isDefault: isDefault || environments.count == 1
            )
            guard updateEnvironment(environmentID, draft) else {
                errorMessage = "Environment could not be saved."
                return false
            }
            errorMessage = nil
            savedSnapshot = currentSnapshot
            onChanged()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func discardEnvironmentChanges() {
        loadSelectedEnvironment()
    }

    private func parsedVariables() throws -> [EnvironmentVariableDraft] {
        var output: [EnvironmentVariableDraft] = []
        var seenKeys = Set<String>()

        for (index, row) in rows.enumerated() {
            let key = row.key.trimmed
            let value = row.value

            if key.isEmpty && value.trimmed.isEmpty {
                continue
            }

            guard !key.isEmpty else {
                throw EnvironmentVariableError.emptyKey(index + 1)
            }

            guard !seenKeys.contains(key) else {
                throw EnvironmentVariableError.duplicateKey(key)
            }

            seenKeys.insert(key)
            output.append(EnvironmentVariableDraft(key: key, value: value, isSecret: row.isSecret))
        }

        return output
    }

    private func reconcileEnvironmentSelection() {
        guard let selectedID,
              let selectedEnvironment = environments.first(where: { $0.id == selectedID }) else {
            let nextID = selectedEnvironmentID
                ?? environments.first(where: \.isDefault)?.id
                ?? environments.first?.id
            self.selectedID = nextID
            selectedEnvironmentID = nextID
            loadSelectedEnvironment()
            return
        }

        name = selectedEnvironment.name
        slug = selectedEnvironment.slug
        isDefault = selectedEnvironment.isDefault
        let nextRows = Self.rows(from: selectedEnvironment)
        rows = nextRows
        savedSnapshot = EnvironmentEditorSnapshot(
            name: selectedEnvironment.name,
            slug: selectedEnvironment.slug,
            isDefault: selectedEnvironment.isDefault,
            rows: nextRows
        )
    }

    private func loadSelectedEnvironment() {
        guard let selectedEnvironment else {
            name = ""
            slug = ""
            isDefault = false
            let emptyRows = [EnvironmentVariableRow()]
            rows = emptyRows
            savedSnapshot = EnvironmentEditorSnapshot(name: "", slug: "", isDefault: false, rows: emptyRows)
            return
        }

        name = selectedEnvironment.name
        slug = selectedEnvironment.slug
        isDefault = selectedEnvironment.isDefault
        let nextRows = Self.rows(from: selectedEnvironment)
        rows = nextRows
        savedSnapshot = EnvironmentEditorSnapshot(
            name: selectedEnvironment.name,
            slug: selectedEnvironment.slug,
            isDefault: selectedEnvironment.isDefault,
            rows: nextRows
        )
        errorMessage = nil
    }

    private static func rows(from environment: APIEnvironment) -> [EnvironmentVariableRow] {
        let rows = environment.variables
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { key, value in
                EnvironmentVariableRow(
                    key: key,
                    value: environment.secretVariableKeys.contains(key) ? EnvironmentSecretStore.placeholder : value,
                    isSecret: environment.secretVariableKeys.contains(key)
                )
            }
        return rows.isEmpty ? [EnvironmentVariableRow()] : rows
    }
}

struct NameEditSheet: View {
    let title: String
    let label: String
    let initialName: String
    let save: (String) -> Bool

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var errorMessage: String?

    init(
        title: String,
        label: String,
        initialName: String,
        save: @escaping (String) -> Bool
    ) {
        self.title = title
        self.label = label
        self.initialName = initialName
        self.save = save
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(label, text: $name)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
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
        .frame(width: 420, height: 180)
        .preferredColorScheme(.light)
        .tint(APMDesign.accent)
    }

    private func submit() {
        let trimmedName = name.trimmed
        guard !trimmedName.isEmpty else {
            errorMessage = "\(label) is required."
            return
        }

        guard save(trimmedName) else {
            errorMessage = "Could not save."
            return
        }

        dismiss()
    }
}

private struct EnvironmentVariableRow: Identifiable, Equatable {
    let id: UUID
    var key: String
    var value: String
    var isSecret: Bool

    init(id: UUID = UUID(), key: String = "", value: String = "", isSecret: Bool = false) {
        self.id = id
        self.key = key
        self.value = value
        self.isSecret = isSecret
    }
}

private enum EnvironmentPendingAction: Equatable {
    case select(APIEnvironment.ID)
    case done
    case create
}

private struct EnvironmentEditorSnapshot: Equatable {
    var name: String
    var slug: String
    var isDefault: Bool
    var variables: [EnvironmentVariableSnapshot]

    init(name: String, slug: String, isDefault: Bool, rows: [EnvironmentVariableRow]) {
        self.name = name.trimmed
        self.slug = slug.trimmed
        self.isDefault = isDefault
        self.variables = rows.compactMap { row in
            let key = row.key.trimmed
            let value = row.value
            if key.isEmpty && value.trimmed.isEmpty {
                return nil
            }
            return EnvironmentVariableSnapshot(key: key, value: value, isSecret: row.isSecret)
        }
    }
}

private struct EnvironmentVariableSnapshot: Equatable {
    var key: String
    var value: String
    var isSecret: Bool
}

private struct EnvironmentListRow: View {
    let environment: APIEnvironment
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isSelected ? APMDesign.accent : Color.clear)
                .frame(width: 4)
                .padding(.vertical, 7)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(environment.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? APMDesign.ink : APMDesign.ink2)
                        .lineLimit(1)
                    if environment.isDefault {
                        Text("Default")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(APMDesign.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(isSelected ? APMDesign.card : APMDesign.accentBg)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }

                Text(environment.slug)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(isSelected ? APMDesign.ink2 : APMDesign.ink3)
                    .lineLimit(1)
            }
            .padding(.leading, 9)
            .padding(.vertical, 8)

            Spacer(minLength: 8)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(APMDesign.accent)
                    .padding(.trailing, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? APMDesign.card : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? APMDesign.accent : Color.clear, lineWidth: 1)
        }
        .shadow(color: isSelected ? Color.black.opacity(0.04) : Color.clear, radius: 4, x: 0, y: 1)
    }
}

private struct EnvironmentVariableRowView: View {
    @Binding var row: EnvironmentVariableRow
    let canDelete: Bool
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            TextField("key", text: $row.key)
                .textFieldStyle(.plain)
                .foregroundStyle(APMDesign.ink)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 32)

            secretAwareValueField
                .padding(.horizontal, 10)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 32)

            Toggle("", isOn: secretBinding)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .frame(width: 86, height: 32)

            Divider()
                .frame(height: 32)

            Button(action: delete) {
                Image(systemName: "minus")
                    .frame(width: 34, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(canDelete ? APMDesign.ink3 : APMDesign.ink4)
            .disabled(!canDelete)
        }
        .background(APMDesign.card)
    }

    @ViewBuilder
    private var secretAwareValueField: some View {
        if row.isSecret && row.value == EnvironmentSecretStore.placeholder {
            HStack(spacing: 8) {
                Label("Secret unchanged", systemImage: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(APMDesign.ink3)
                Spacer(minLength: 8)
                Button("Replace") {
                    row.value = ""
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(APMDesign.accent)
            }
        } else if row.isSecret {
            SecureField("secret value", text: $row.value)
                .textFieldStyle(.plain)
                .foregroundStyle(APMDesign.ink)
                .font(.system(size: 12, design: .monospaced))
        } else {
            TextField("value", text: $row.value)
                .textFieldStyle(.plain)
                .foregroundStyle(APMDesign.ink)
                .font(.system(size: 12, design: .monospaced))
        }
    }

    private var secretBinding: Binding<Bool> {
        Binding(
            get: { row.isSecret },
            set: { isSecret in
                if row.isSecret && !isSecret && row.value == EnvironmentSecretStore.placeholder {
                    row.value = ""
                }
                row.isSecret = isSecret
            }
        )
    }
}

private enum EnvironmentVariableError: LocalizedError {
    case emptyKey(Int)
    case duplicateKey(String)

    var errorDescription: String? {
        switch self {
        case .emptyKey(let row):
            return "Variable row \(row) needs a key."
        case .duplicateKey(let key):
            return "Duplicate variable key: \(key)."
        }
    }
}

enum KeyValueParser {
    static func parse(_ source: String) throws -> [String: String] {
        var values: [String: String] = [:]

        for (index, rawLine) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = String(rawLine).trimmed
            if line.isEmpty {
                continue
            }

            let separator = line.firstIndex(of: ":") ?? line.firstIndex(of: "=")
            guard let separator else {
                throw ParseError.invalidLine(index + 1)
            }

            let key = String(line[..<separator]).trimmed
            let value = String(line[line.index(after: separator)...]).trimmed

            guard !key.isEmpty else {
                throw ParseError.invalidLine(index + 1)
            }

            values[key] = value
        }

        return values
    }

    static func format(_ values: [String: String]) -> String {
        values
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
    }

    enum ParseError: LocalizedError {
        case invalidLine(Int)

        var errorDescription: String? {
            switch self {
            case .invalidLine(let line):
                return "Invalid key/value line \(line). Use key: value."
            }
        }
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
