import ApplicationServices
import Foundation

guard CommandLine.arguments.count == 2,
      let rawPID = Int32(CommandLine.arguments[1]) else {
    fputs("usage: check-duplicate-case-ui.swift <pid>\n", stderr)
    exit(2)
}

let app = AXUIElementCreateApplication(pid_t(rawPID))

func attribute(_ element: AXUIElement, _ name: String) -> Any? {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return error == .success ? value : nil
}

func stringAttribute(_ element: AXUIElement, _ name: String) -> String {
    attribute(element, name) as? String ?? ""
}

func children(of element: AXUIElement) -> [AXUIElement] {
    attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func containsElement(
    in element: AXUIElement,
    maxDepth: Int = 18,
    matching predicate: (AXUIElement) -> Bool
) -> Bool {
    if predicate(element) {
        return true
    }
    guard maxDepth > 0 else {
        return false
    }
    return children(of: element).contains { child in
        containsElement(in: child, maxDepth: maxDepth - 1, matching: predicate)
    }
}

func firstElement(
    in element: AXUIElement,
    maxDepth: Int = 18,
    matching predicate: (AXUIElement) -> Bool
) -> AXUIElement? {
    if predicate(element) {
        return element
    }
    guard maxDepth > 0 else {
        return nil
    }
    for child in children(of: element) {
        if let match = firstElement(in: child, maxDepth: maxDepth - 1, matching: predicate) {
            return match
        }
    }
    return nil
}

func waitForElement(
    timeout: TimeInterval = 8,
    matching predicate: (AXUIElement) -> Bool
) -> AXUIElement? {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if let element = firstElement(in: app, matching: predicate) {
            return element
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return nil
}

let savedCaseButton = waitForElement { element in
    guard stringAttribute(element, kAXRoleAttribute) == kAXButtonRole else {
        return false
    }

    let description = stringAttribute(element, kAXDescriptionAttribute)
    return description.contains("Leanne Graham") && !description.contains("Copy")
}

guard let savedCaseButton else {
    fputs("Could not find saved Leanne Graham case row in ApiMan UI.\n", stderr)
    exit(1)
}

let selectCaseError = AXUIElementPerformAction(savedCaseButton, kAXPressAction as CFString)
guard selectCaseError == .success else {
    fputs("Could not select Leanne Graham case row: \(selectCaseError.rawValue)\n", stderr)
    exit(1)
}

Thread.sleep(forTimeInterval: 0.3)

let duplicateButton = waitForElement { element in
    guard stringAttribute(element, kAXRoleAttribute) == kAXButtonRole else {
        return false
    }

    let title = stringAttribute(element, kAXTitleAttribute)
    let description = stringAttribute(element, kAXDescriptionAttribute)
    return title == "Duplicate Case" || description == "Duplicate Case"
}

guard let duplicateButton else {
    fputs("Could not find Duplicate Case button in ApiMan UI.\n", stderr)
    exit(1)
}

let pressError = AXUIElementPerformAction(duplicateButton, kAXPressAction as CFString)
guard pressError == .success else {
    fputs("Could not press Duplicate Case button: \(pressError.rawValue)\n", stderr)
    exit(1)
}

Thread.sleep(forTimeInterval: 0.6)

let hasModalSurface = containsElement(in: app) { element in
    let role = stringAttribute(element, kAXRoleAttribute)
    return role == "AXSheet" || role == "AXDialog"
}

if hasModalSurface {
    fputs("Duplicate Case should not open a sheet or dialog.\n", stderr)
    exit(1)
}

let copiedCaseExists = containsElement(in: app) { element in
    guard stringAttribute(element, kAXRoleAttribute) == kAXButtonRole else {
        return false
    }
    return stringAttribute(element, kAXDescriptionAttribute).contains("Leanne Graham Copy")
}

if !copiedCaseExists {
    fputs("Duplicate Case did not add a visible copied case row.\n", stderr)
    exit(1)
}

print("Duplicate Case UI check passed.")
