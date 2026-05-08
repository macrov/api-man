import ApplicationServices
import Foundation

guard CommandLine.arguments.count == 2,
      let rawPID = Int32(CommandLine.arguments[1]) else {
    fputs("usage: check-request-tabs-ui.swift <pid>\n", stderr)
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

func walk(_ element: AXUIElement, maxDepth: Int = 18, visit: (AXUIElement) -> Void) {
    visit(element)
    guard maxDepth > 0 else {
        return
    }

    for child in children(of: element) {
        walk(child, maxDepth: maxDepth - 1, visit: visit)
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

func buttons(named title: String) -> [AXUIElement] {
    var matches: [AXUIElement] = []
    walk(app) { element in
        guard stringAttribute(element, kAXRoleAttribute) == kAXButtonRole else {
            return
        }

        let axTitle = stringAttribute(element, kAXTitleAttribute)
        let description = stringAttribute(element, kAXDescriptionAttribute)
        if axTitle.contains(title) || description.contains(title) {
            matches.append(element)
        }
    }
    return matches
}

func waitForButtons(named title: String, timeout: TimeInterval = 8) -> [AXUIElement] {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        let matches = buttons(named: title)
        if !matches.isEmpty {
            return matches
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return []
}

func pressFirstWorkingButton(named title: String, revealCheck: () -> Bool) -> Bool {
    for candidate in waitForButtons(named: title) {
        _ = AXUIElementPerformAction(candidate, kAXPressAction as CFString)
        if revealCheck() {
            return true
        }
    }
    return false
}

func hasText(_ expected: String) -> Bool {
    var found = false
    walk(app) { element in
        let title = stringAttribute(element, kAXTitleAttribute)
        let value = stringAttribute(element, kAXValueAttribute)
        let description = stringAttribute(element, kAXDescriptionAttribute)
        if title.contains(expected) || value.contains(expected) || description.contains(expected) {
            found = true
        }
    }
    return found
}

func waitForText(_ expected: String, timeout: TimeInterval = 8) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if hasText(expected) {
            return true
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return false
}

guard waitForText("RESOLVED REQUEST", timeout: 4),
      waitForText("Copy cURL", timeout: 4) else {
    fputs("Resolved request preview did not appear.\n", stderr)
    exit(1)
}

guard pressFirstWorkingButton(named: "Params", revealCheck: {
    waitForText("REQUEST QUERY", timeout: 4) && waitForText("CASE VARIABLES", timeout: 4)
}) else {
    fputs("Params tab did not reveal the editable case variables panel.\n", stderr)
    exit(1)
}

guard pressFirstWorkingButton(named: "Headers", revealCheck: {
    waitForText("REQUEST HEADERS", timeout: 4)
}) else {
    fputs("Headers tab did not reveal the request headers editor.\n", stderr)
    exit(1)
}

guard pressFirstWorkingButton(named: "Body", revealCheck: {
    waitForText("REQUEST TEMPLATE", timeout: 4)
        && waitForText("CASE OVERRIDE", timeout: 4)
        && waitForText("SEND BODY PREVIEW", timeout: 4)
}) else {
    fputs("Body tab did not reveal the request/case body editor.\n", stderr)
    exit(1)
}

print("Request tabs UI check passed.")
