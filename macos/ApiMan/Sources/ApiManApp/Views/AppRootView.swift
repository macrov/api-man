import AppKit
import SwiftUI

struct AppRootView: View {
    @ObservedObject var viewModel: WorkspaceViewModel

    var body: some View {
        if let workspace = viewModel.workspace {
            ShellView(
                workspace: workspace,
                createRequest: { draft in
                    viewModel.createRequest(draft)
                },
                createFolder: { collectionID, parentFolderID, name in
                    viewModel.createFolder(collectionID: collectionID, parentFolderID: parentFolderID, name: name)
                },
                updateCollectionName: { collectionID, name in
                    viewModel.updateCollectionName(id: collectionID, name: name)
                },
                deleteCollection: { collectionID in
                    viewModel.deleteCollection(id: collectionID)
                },
                updateFolderName: { folderID, name in
                    viewModel.updateFolderName(id: folderID, name: name)
                },
                deleteFolder: { folderID in
                    viewModel.deleteFolder(id: folderID)
                },
                createCase: { draft, requestID in
                    viewModel.createCase(draft, requestID: requestID)
                },
                updateRequest: { requestID, draft in
                    viewModel.updateRequest(id: requestID, draft: draft)
                },
                updateCase: { caseID, draft in
                    viewModel.updateCase(id: caseID, draft: draft)
                },
                deleteCase: { caseID in
                    viewModel.deleteCase(id: caseID)
                },
                updateEnvironment: { environmentID, variables in
                    viewModel.updateEnvironment(id: environmentID, variables: variables)
                },
                createEnvironment: { name in
                    viewModel.createEnvironment(name: name)
                },
                updateEnvironmentDetails: { environmentID, draft in
                    viewModel.updateEnvironment(id: environmentID, draft: draft)
                },
                deleteEnvironment: { environmentID in
                    viewModel.deleteEnvironment(id: environmentID)
                },
                setDefaultEnvironment: { environmentID in
                    viewModel.setDefaultEnvironment(id: environmentID)
                },
                recordHistory: { draft in
                    viewModel.recordHistory(draft)
                },
                loadHistory: { requestID, caseID in
                    viewModel.loadHistory(requestID: requestID, caseID: caseID)
                },
                deleteHistory: { historyID in
                    viewModel.deleteHistory(id: historyID)
                },
                clearHistory: { requestID, caseID in
                    viewModel.clearHistory(requestID: requestID, caseID: caseID)
                }
            )
                .background(WindowChromeConfigurator())
                .ignoresSafeArea(.container, edges: .top)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let errorMessage = viewModel.errorMessage {
                        storageFallbackBanner(errorMessage)
                    }
                }
                .onAppear {
                    WindowSnapshotter.scheduleIfRequested()
                }
        } else {
            ProgressView("Loading workspace")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WindowChromeConfigurator())
                .ignoresSafeArea(.container, edges: .top)
                .onAppear {
                    WindowSnapshotter.scheduleIfRequested()
                }
        }
    }

    private func storageFallbackBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("Using sample data because local storage could not be opened.")
            Spacer()
            Text(message)
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.thinMaterial)
    }
}

private struct WindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            configure(window: view.window)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: view.window)
        }
    }

    private func configure(window: NSWindow?) {
        guard let window else {
            return
        }

        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
    }
}
