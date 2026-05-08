import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 3, let pid = pid_t(CommandLine.arguments[1]) else {
    fputs("usage: capture-macos-window.swift <pid> <output.png>\n", stderr)
    exit(2)
}

let output = URL(fileURLWithPath: CommandLine.arguments[2])
let semaphore = DispatchSemaphore(value: 0)
var captureResult: Result<CGImage, Error>?

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.owningApplication?.processID == pid }) else {
            throw NSError(
                domain: "ApiManCapture",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ApiMan window not found for pid \(pid)."]
            )
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width)
        configuration.height = Int(window.frame.height)
        configuration.showsCursor = false

        SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, error in
            if let error {
                captureResult = .failure(error)
            } else if let image {
                captureResult = .success(image)
            } else {
                captureResult = .failure(
                    NSError(
                        domain: "ApiManCapture",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "ScreenCaptureKit returned no image."]
                    )
                )
            }
            semaphore.signal()
        }
    } catch {
        captureResult = .failure(error)
        semaphore.signal()
    }
}

_ = semaphore.wait(timeout: .now() + 10)

switch captureResult {
case .success(let image):
    guard let destination = CGImageDestinationCreateWithURL(
        output as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        fputs("Could not create PNG destination.\n", stderr)
        exit(1)
    }

    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fputs("Could not write PNG.\n", stderr)
        exit(1)
    }
    print(output.path)
case .failure(let error):
    fputs("Capture failed: \(error.localizedDescription)\n", stderr)
    exit(1)
case .none:
    fputs("Capture timed out.\n", stderr)
    exit(1)
}
