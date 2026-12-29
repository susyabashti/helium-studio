// What the buttons of a program are called for people who can't see them: swift names.swift <process>
// System Events doesn't pass on the names that SwiftUI gives, so this asks the program itself.
import ApplicationServices

func value(_ part: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(part, name as CFString, &value) == .success ? value : nil
}

func text(_ part: AXUIElement, _ name: String) -> String? {
    guard let value = value(part, name) else { return nil }
    let text = (value as? NSAttributedString)?.string ?? value as? String
    return text?.isEmpty == false ? text : nil
}

var nameless = 0, named: [String] = []
func look(at part: AXUIElement, depth: Int) {
    if ["AXButton", "AXMenuButton", "AXSlider", "AXPopUpButton"].contains(text(part, kAXRoleAttribute) ?? "") {
        let role = text(part, kAXRoleAttribute)!
        if let name = text(part, kAXDescriptionAttribute) ?? text(part, kAXTitleAttribute) ?? text(part, "AXAttributedDescription") { named.append("\(role): \(name)") } else {
            nameless += 1
            named.append("\(role) without a name, help: \(text(part, kAXHelpAttribute) ?? "none")")
        }
    }
    guard depth < 40 else { return }
    for child in value(part, kAXChildrenAttribute) as? [AXUIElement] ?? [] { look(at: child, depth: depth + 1) }
}

let app = AXUIElementCreateApplication(pid_t(CommandLine.arguments[1])!)
for window in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { look(at: window, depth: 0) }
print("trusted: \(AXIsProcessTrusted()), \(named.count) buttons and sliders, \(nameless) without a name")
print(named.joined(separator: "\n"))
