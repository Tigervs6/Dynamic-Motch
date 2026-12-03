// Prints everything macOS exposes about a running Clock timer, so the countdown can be
// read from the right place. Start a timer in the Clock app, then run:
//
//     swift Tools/ClockProbe.swift
//
// Needs Accessibility permission for whatever runs it (Terminal).

import AppKit
import ApplicationServices

func string(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    if let text = value as? String { return text }
    if let number = value as? NSNumber { return number.stringValue }
    return nil
}

func children(_ element: AXUIElement, _ attribute: String = kAXChildrenAttribute) -> [AXUIElement] {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
          let list = value as? [AXUIElement] else { return [] }
    return list
}

func attributeNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyAttributeNames(element, &names) == .success,
          let list = names as? [String] else { return [] }
    return list
}

guard AXIsProcessTrusted() else {
    print("Accessibility is off for this program. System Settings → Privacy & Security → Accessibility, add Terminal, then run again.")
    exit(1)
}

let clockApps = ["com.apple.clock", "com.apple.Clock"]
    .flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
print("Clock app running: \(!clockApps.isEmpty)")
for app in clockApps {
    print("  pid \(app.processIdentifier), name \(app.localizedName ?? "?"), bundle \(app.bundleIdentifier ?? "?")")
}

print("\n=== Dock items ===")
if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
    let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
    var queue = children(dockElement)
    var index = 0
    while index < queue.count && index < 400 {
        let element = queue[index]
        index += 1
        let title = string(element, kAXTitleAttribute) ?? ""
        if title.lowercased().contains("clock") {
            print("Dock item: \(title)")
            for name in attributeNames(element) {
                if name == kAXChildrenAttribute { continue }
                if let value = string(element, name) {
                    print("   \(name) = \(value)")
                } else {
                    print("   \(name) = <not a string>")
                }
            }
        }
        queue.append(contentsOf: children(element))
    }
} else {
    print("Dock not found")
}

print("\n=== Clock app windows ===")
for app in clockApps {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    var queue = children(element, kAXWindowsAttribute)
    if queue.isEmpty { print("(no windows — the Clock window is closed)") }
    var index = 0
    while index < queue.count && index < 300 {
        let item = queue[index]
        index += 1
        let role = string(item, kAXRoleAttribute) ?? "?"
        let value = string(item, kAXValueAttribute) ?? ""
        let title = string(item, kAXTitleAttribute) ?? ""
        let description = string(item, kAXDescriptionAttribute) ?? ""
        if !value.isEmpty || !title.isEmpty || !description.isEmpty {
            print("\(role): value=\"\(value)\" title=\"\(title)\" desc=\"\(description)\"")
        }
        queue.append(contentsOf: children(item))
    }
}

print("\n=== Clock preferences files (may be blocked without Full Disk Access) ===")
let container = ("~/Library/Containers/com.apple.clock/Data/Library/Preferences" as NSString).expandingTildeInPath
if let items = try? FileManager.default.contentsOfDirectory(atPath: container) {
    print(items.joined(separator: "\n"))
} else {
    print("(couldn't read \(container))")
}
