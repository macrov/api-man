import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2, let pid = Int(CommandLine.arguments[1]) else {
    fputs("usage: check-macos-window.swift <pid>\n", stderr)
    exit(2)
}

let deadline = Date().addingTimeInterval(8)

while Date() < deadline {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, CGWindowID(0)) as? [[String: Any]] ?? []

    if let window = windows.first(where: { info in
        guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int else {
            return false
        }
        return ownerPID == pid && (info[kCGWindowIsOnscreen as String] as? Int ?? 0) == 1
    }) {
        let bounds = window[kCGWindowBounds as String] ?? [:]
        print("ApiMan window is on screen for pid \(pid): \(bounds)")
        exit(0)
    }

    Thread.sleep(forTimeInterval: 0.25)
}

fputs("No on-screen ApiMan window found for pid \(pid)\n", stderr)
exit(1)
