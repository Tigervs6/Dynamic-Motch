import AppKit
import EventKit

struct CalendarEvent: Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var joinURL: URL?
    var location: String?

    var isRunning: Bool { Date() >= start && Date() < end }

    /// "in 12m", "now", "in 2h 5m"
    func countdown(at now: Date) -> String {
        if now >= start { return "now" }
        let seconds = Int(start.timeIntervalSince(now))
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "in \(minutes)m" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "in \(hours)h" : "in \(hours)h \(rest)m"
    }
}

/// Puts your next meeting in the notch, with a one-click Join for Zoom / Meet / Teams links.
final class CalendarMonitor: NSObject {
    var onChange: ((CalendarEvent?) -> Void)?

    private let store = EKEventStore()
    private var timer: Timer?
    private var last: CalendarEvent?
    private var hasAccess = false

    /// Services whose links we recognise as "join this meeting".
    private static let meetingHosts = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
        "whereby.com", "bluejeans.com", "gotomeeting.com", "chime.aws", "around.co", "discord.gg",
    ]

    var accessGranted: Bool { hasAccess }

    func start() {
        requestAccess { [weak self] granted in
            guard let self = self else { return }
            self.hasAccess = granted
            notchLog("Calendar: access \(granted ? "granted" : "denied")")
            guard granted else { return }
            self.timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                self?.refresh()
            }
            NotificationCenter.default.addObserver(self, selector: #selector(self.storeChanged),
                                                   name: .EKEventStoreChanged, object: self.store)
            self.refresh()
        }
    }

    /// Opens System Settings at the calendar permission, for when access was denied earlier.
    static func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    private func requestAccess(_ completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }

    @objc private func storeChanged() {
        refresh()
    }

    func refresh() {
        guard hasAccess, AppSettings.shared.calendar else {
            publish(nil)
            return
        }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-60 * 60),
                                                 end: now.addingTimeInterval(12 * 60 * 60),
                                                 calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .filter { $0.endDate > now }
            .filter { $0.status != .canceled }
            .filter { !declined($0) }
            .sorted { $0.startDate < $1.startDate }

        guard let next = events.first else {
            publish(nil)
            return
        }
        publish(CalendarEvent(
            id: next.eventIdentifier ?? next.title ?? UUID().uuidString,
            title: next.title ?? "Meeting",
            start: next.startDate,
            end: next.endDate,
            joinURL: Self.meetingLink(in: next),
            location: next.location))
    }

    private func declined(_ event: EKEvent) -> Bool {
        guard let attendees = event.attendees else { return false }
        return attendees.contains { $0.isCurrentUser && $0.participantStatus == .declined }
    }

    private func publish(_ event: CalendarEvent?) {
        guard event != last else { return }
        last = event
        if let e = event {
            notchLog("Calendar: next meeting in \(Int(e.start.timeIntervalSinceNow / 60))m, join link: \(e.joinURL != nil)")
        }
        onChange?(event)
    }

    // MARK: - Meeting links

    static func meetingLink(in event: EKEvent) -> URL? {
        if let url = event.url, isMeetingLink(url) { return url }
        for text in [event.location, event.notes].compactMap({ $0 }) {
            if let url = firstMeetingLink(in: text) { return url }
        }
        // Fall back to any link attached to the event.
        if let url = event.url { return url }
        return nil
    }

    private static func isMeetingLink(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return meetingHosts.contains { host == $0 || host.hasSuffix("." + $0) || host.contains($0) }
    }

    private static func firstMeetingLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        var firstLink: URL?
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url else { continue }
            if isMeetingLink(url) { return url }
            if firstLink == nil { firstLink = url }
        }
        return firstLink
    }
}
