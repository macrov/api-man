import AppKit
import Foundation

@MainActor
enum WindowSnapshotter {
    private static var hasScheduledCapture = false

    static func scheduleIfRequested() {
        guard !hasScheduledCapture else {
            return
        }

        guard let outputPath = ProcessInfo.processInfo.environment["API_MAN_CAPTURE_PATH"], !outputPath.isEmpty else {
            return
        }

        hasScheduledCapture = true

        Task { @MainActor in
            do {
                try await captureVisibleWindow(to: outputPath)
                if shouldExitAfterCapture {
                    NSApp.terminate(nil)
                }
            } catch {
                fputs("ApiMan self-capture failed: \(error.localizedDescription)\n", stderr)
                if shouldExitAfterCapture {
                    Darwin.exit(1)
                }
            }
        }
    }

    private static var shouldExitAfterCapture: Bool {
        ProcessInfo.processInfo.environment["API_MAN_EXIT_AFTER_CAPTURE"] == "1"
    }

    private static func captureVisibleWindow(to outputPath: String) async throws {
        guard let window = await waitForVisibleWindow() else {
            throw CaptureError.windowMissing
        }

        guard let view = window.contentView else {
            throw CaptureError.contentViewMissing
        }

        view.layoutSubtreeIfNeeded()

        guard let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CaptureError.bitmapMissing
        }

        view.cacheDisplay(in: view.bounds, to: representation)

        guard let data = representation.representation(using: .png, properties: [:]) else {
            throw CaptureError.pngEncodingFailed
        }

        let outputURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: outputURL, options: .atomic)
        print("ApiMan self-captured window to \(outputURL.path)")
    }

    private static func waitForVisibleWindow() async -> NSWindow? {
        for _ in 0..<30 {
            if let window = NSApp.windows.first(where: { window in
                window.isVisible && !window.isMiniaturized && window.contentView != nil
            }) {
                return window
            }

            try? await Task.sleep(nanoseconds: 200_000_000)
        }

        return nil
    }

    private enum CaptureError: LocalizedError {
        case windowMissing
        case contentViewMissing
        case bitmapMissing
        case pngEncodingFailed

        var errorDescription: String? {
            switch self {
            case .windowMissing:
                return "No visible ApiMan window was available to capture."
            case .contentViewMissing:
                return "The ApiMan window has no content view."
            case .bitmapMissing:
                return "Could not create a bitmap representation of the window."
            case .pngEncodingFailed:
                return "Could not encode the window bitmap as PNG."
            }
        }
    }
}
