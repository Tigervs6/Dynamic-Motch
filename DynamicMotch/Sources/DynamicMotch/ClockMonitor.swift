import AppKit
import ApplicationServices

/// Mirrors a running timer from Apple's Clock app into the notch.
///
/// The Clock app is sandboxed and has no API, so the countdown is read from what's on screen
/// (Accessibility permission): its Dock icon, which counts down live, and its window when open.
/// Rather than guessing which accessibility attribute holds the countdown, this sweeps every
/// attribute of the Clock's Dock item and takes the first one shaped like a countdown.
final class ClockMonitor {
    /// Seconds remaining, or nil when no Clock timer is running.
    var onChange: ((TimeInterval?) -> Void)?

    private var timer: Timer?
    private var last: TimeInterval?
    private var loggedSources = Set<String>()
    private var misses = 0

    private static let clockBundleIDs = ["com.apple.clock", "com.apple.Clock"]

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.scan()
        }
    }

    private func scan() {
        guard AppSettings.shared.clockTimers else {
            publish(nil)
            return
        }
        guard AXIsProcessTrusted() else { return }
        guard let clock = Self.clockBundleIDs
            .compactMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first })
            .first
        else {
            publish(nil)
            return
        }

        // 1. The Dock icon counts down while a timer runs, even with the window closed.
        var seconds = dockCountdown(for: clock)
        var source = "dock"

        // 2. Otherwise read the Clock window, if it's open.
        if seconds == nil {
            seconds = windowCountdown(pid: clock.processIdentifier)
            source = "window"
        }

        if seconds != nil {
            if !loggedSources.contains(source) {
                loggedSources.insert(source)
                notchLog("Clock: reading the countdown from the \(source)")
            }
            misses = 0
        } else if last != nil {
            // Let one empty reading pass before hiding, so a redraw doesn't flicker the notch.
            misses += 1
            if misses < 3 { return }
        }
        publish(seconds)
    }

    private func publish(_ seconds: TimeInterval?) {
        if let s = seconds, let l = last, abs(s - l) < 0.5 { return }
        if seconds == nil && last == nil { return }
        last = seconds
        notchLog(seconds.map { "Clock: timer running, \(Int($0))s left" } ?? "Clock: no timer")
        onChange?(seconds)
    }

    // MARK: - Sources

    /// Sweeps every attribute of the Clock's Dock item for something shaped like a countdown.
    private func dockCountdown(for clock: NSRunningApplication) -> TimeInterval? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)

        let clockName = clock.localizedName ?? "Clock"
        var queue = children(app, kAXChildrenAttribute)
        var index = 0
        while index < queue.count && index < 400 {
            let element = queue[index]
            index += 1

            let title = string(element, kAXTitleAttribute) ?? ""
            if title == clockName || title.hasPrefix("Clock") {
                for name in attributeNames(element) where name != kAXChildrenAttribute {
                    if let text = string(element, name), let seconds = Self.parseCountdown(text) {
                        return seconds
                    }
                }
                if AppSettings.shared.debugLogging {
                    let dump = attributeNames(element)
                        .compactMap { name -> String? in
                            guard let value = string(element, name), !value.isEmpty else { return nil }
                            return "\(name)=\(value)"
                        }
                        .joined(separator: ", ")
                    notchLog("Clock: Dock item \"\(title)\" → \(dump)", sensitive: true)
                }
            }
            queue.append(contentsOf: children(element, kAXChildrenAttribute))
        }
        return nil
    }

    /// Sweeps the Clock app's own windows (open Clock app, timer tab).
    private func windowCountdown(pid: pid_t) -> TimeInterval? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var queue = children(app, kAXWindowsAttribute)
        var index = 0
        var best: TimeInterval?
        while index < queue.count && index < 400 {
            let element = queue[index]
            index += 1
            for name in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                if let text = string(element, name), let seconds = Self.parseCountdown(text) {
                    if best == nil || seconds > best! { best = seconds }   // the timer tab's big number
                }
            }
            queue.append(contentsOf: children(element, kAXChildrenAttribute))
        }
        return best
    }

    /// "4:59" or "1:04:59" → seconds. Anything else (dates, percentages, plain numbers) → nil.
    static func parseCountdown(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 9, trimmed.contains(":") else { return nil }
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total: TimeInterval = 0
        for (position, part) in parts.enumerated() {
            guard let value = Int(part), value >= 0 else { return nil }
            // Minutes and seconds never exceed 59; the leading field can be larger.
            if position > 0 && (value > 59 || part.count != 2) { return nil }
            total = total * 60 + TimeInterval(value)
        }
        return total > 0 ? total : nil
    }

    // MARK: - AX helpers

    private func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private func children(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private func attributeNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success,
              let list = names as? [String] else { return [] }
        return list
    }
}
