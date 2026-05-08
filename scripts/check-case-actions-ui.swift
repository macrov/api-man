import ApplicationServices
import Foundation

guard CommandLine.arguments.count == 2,
      let rawPID = Int32(CommandLine.arguments[1]) else {
    fputs("usage: check-case-actions-ui.swift <pid>\n", stderr)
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

let deadline = Date().addingTimeInterval(8)
var caseActionButtons = 0

while Date() < deadline {
    caseActionButtons = 0
    walk(app) { element in
        let role = stringAttribute(element, kAXRoleAttribute)
        let help = stringAttribute(element, kAXHelpAttribute)
        let title = stringAttribute(element, kAXTitleAttribute)
        let description = stringAttribute(element, kAXDescriptionAttribute)
        let namesCaseActions = title == "Case actions"
            || description == "Case actions"
            || help == "Case actions"
        if (role == kAXMenuButtonRole || role == kAXButtonRole) && namesCaseActions {
            caseActionButtons += 1
        }
    }

    if caseActionButtons >= 4 {
        print("Case actions UI check passed.")
        exit(0)
    }

    Thread.sleep(forTimeInterval: 0.1)
}

fputs("Expected at least 4 sidebar case action menus, found \(caseActionButtons).\n", stderr)
exit(1)
