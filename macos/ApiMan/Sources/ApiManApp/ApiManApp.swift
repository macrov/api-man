import SwiftUI

@main
struct ApiManApp: App {
    @StateObject private var workspaceViewModel = WorkspaceViewModel()

    init() {
        PlainTextInputDefaults.configure()
    }

    var body: some Scene {
        WindowGroup {
            AppRootView(viewModel: workspaceViewModel)
                .frame(minWidth: 1120, minHeight: 720)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Request") {}
                    .keyboardShortcut("n", modifiers: [.command])
            }
        }
    }
}
