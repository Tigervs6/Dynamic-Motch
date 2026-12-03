import AppKit
import SwiftUI
import Combine
import ApplicationServices

/// The settings window. The app has no Dock icon, so this is opened from the notch's
/// right-click menu and brought to the front manually.
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show(model: IslandModel) {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Dynamic Motch"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        window.delegate = WindowCloser.shared
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }

    fileprivate final class WindowCloser: NSObject, NSWindowDelegate {
        static let shared = WindowCloser()
        func windowWillClose(_ notification: Notification) {
            SettingsWindowController.shared.window = nil
        }
    }
}

/// Live status for the settings window: things macOS can change behind our back.
final class SettingsStatus: ObservableObject {
    static let shared = SettingsStatus()

    @Published var launchAtLogin = LoginItem.isEnabled
    @Published var accessibilityOn = AXIsProcessTrusted()

    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        let login = LoginItem.isEnabled
        let accessibility = AXIsProcessTrusted()
        if login != launchAtLogin { launchAtLogin = login }
        if accessibility != accessibilityOn { accessibilityOn = accessibility }
    }

    func setLaunchAtLogin(_ wanted: Bool) {
        if LoginItem.set(wanted) {
            launchAtLogin = wanted
        } else {
            refresh()
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var status = SettingsStatus.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("General") {
                    Toggle("Start at login", isOn: Binding(
                        get: { status.launchAtLogin },
                        set: { status.setLaunchAtLogin($0) }))
                    if LoginItem.needsApproval {
                        hint("macOS needs you to allow this in System Settings → General → Login Items.")
                    }
                    Toggle("Welcome screen when your Mac wakes", isOn: binding(\.welcomeScreen))
                    HStack(spacing: 8) {
                        Text("Call me")
                        TextField("your name", text: Binding(
                            get: { settings.userName },
                            set: { settings.userName = $0 }))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                    }
                    .font(.system(size: 13))
                    .padding(.leading, 18)
                    .disabled(!settings.welcomeScreen)
                }

                section("Shape") {
                    Picker("", selection: Binding(
                        get: { settings.pillMode },
                        set: { settings.pillMode = $0 })) {
                            Text("Match this Mac").tag("auto")
                            Text("Always a floating pill").tag("always")
                            Text("Never a pill").tag("never")
                        }
                        .labelsHidden()
                        .pickerStyle(.radioGroup)
                    Text(model.geometry.isPill
                         ? "Showing a floating pill under the menu bar."
                         : model.geometry.hasNotch
                           ? "Using this Mac's real notch."
                           : "No notch on this display.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }

                section("Position") {
                    Toggle("Lock in place", isOn: Binding(
                        get: { settings.positionLocked },
                        set: { settings.positionLocked = $0 }))
                    Text(settings.positionLocked
                         ? "Unlock to drag the island anywhere on screen, then lock it again."
                         : "Drag the island to move it. Lock it when you're happy.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Centre it again") { settings.resetPosition() }
                        .font(.system(size: 12))
                }

                section("In the notch") {
                    Toggle("Notifications", isOn: binding(\.notifications))
                    Toggle("Hide the macOS banner (notch only)", isOn: binding(\.hideMacBanners))
                        .disabled(!settings.notifications)
                    Toggle("Volume bar", isOn: binding(\.volumeHUD))
                    Toggle("Brightness bar", isOn: binding(\.brightnessHUD))
                    Toggle("Clock app timers", isOn: binding(\.clockTimers))
                    Toggle("Next meeting", isOn: binding(\.calendar))
                    if settings.calendar {
                        HStack(spacing: 8) {
                            Text("Show it")
                            Picker("", selection: Binding(
                                get: { settings.calendarLeadMinutes },
                                set: { settings.calendarLeadMinutes = $0 })) {
                                    Text("5 min before").tag(5)
                                    Text("15 min before").tag(15)
                                    Text("30 min before").tag(30)
                                    Text("1 hour before").tag(60)
                                }
                                .labelsHidden()
                                .frame(width: 150)
                        }
                        .font(.system(size: 12))
                        .padding(.leading, 18)
                    }
                }

                section("Lid Guard") {
                    Toggle("Blur the screen when the lid tilts down", isOn: binding(\.lidGuard))
                        .disabled(!LidGuard.shared.hasSensor)
                    if !LidGuard.shared.hasSensor {
                        hint("This Mac doesn't report its lid angle, so Lid Guard can't run here.")
                    } else {
                        hint("Unlock with Touch ID or your Lid Guard password.")
                        if settings.lidGuard {
                            HStack(spacing: 8) {
                                Text("Blur below")
                                Picker("", selection: Binding(
                                    get: { settings.lidGuardAngle },
                                    set: { settings.lidGuardAngle = $0 })) {
                                        ForEach([60, 70, 80, 90, 100, 110], id: \.self) { Text("\($0)°").tag($0) }
                                    }
                                    .labelsHidden()
                                    .frame(width: 80)
                                LidAngleReadout()
                            }
                            .font(.system(size: 12))
                            .padding(.leading, 18)
                            LidGuardPasswordRow()
                                .padding(.leading, 18)
                            Button("Test it now") { LidGuard.shared.testNow() }
                                .font(.system(size: 12))
                                .padding(.leading, 18)
                        }
                    }
                }

                section("Permissions") {
                    permissionRow(
                        title: "Accessibility",
                        detail: "Notifications, calls and AirDrop in the notch",
                        granted: status.accessibilityOn) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    permissionRow(
                        title: "Calendar",
                        detail: "Your next meeting",
                        granted: model.calendarAccess) {
                            CalendarMonitor.openPermissionSettings()
                        }
                }

                section("Troubleshooting") {
                    Text(model.mediaService?.statusText ?? "Media: starting…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Toggle("Debug logging (records message text)", isOn: binding(\.debugLogging))
                    HStack(spacing: 10) {
                        Button("Open log") { NSWorkspace.shared.open(notchLogURL) }
                        Button("Quit Dynamic Motch") { NSApp.terminate(nil) }
                    }
                    .font(.system(size: 12))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { status.refresh() }
        .frame(minWidth: 420, minHeight: 520)
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: keyPath] }, set: { settings[keyPath: keyPath] = $0 })
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(.secondary)
            content()
                .toggleStyle(.switch)
                .font(.system(size: 13))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .padding(.leading, 18)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func permissionRow(title: String, detail: String, granted: Bool,
                               action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundColor(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                Text(detail).font(.system(size: 11)).foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            if !granted {
                Button("Open Settings", action: action).font(.system(size: 12))
            }
        }
    }
}

/// State for the Lid Guard settings rows. Kept in an ObservableObject (like the rest of
/// this app) rather than @State, which needs a SwiftUI macro plugin some toolchains lack.
final class LidGuardSettingsState: ObservableObject {
    static let shared = LidGuardSettingsState()

    @Published var angle: Int? = nil
    @Published var newPassword = ""
    @Published var again = ""
    @Published var message = ""
    @Published var isError = false
    @Published var isCustom = LidGuardPassword.isCustom

    private var timer: Timer?

    /// Live lid angle while the settings window shows it.
    func startReadout() {
        angle = LidGuard.shared.currentAngle
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            let a = LidGuard.shared.currentAngle
            if self?.angle != a { self?.angle = a }
        }
    }

    func stopReadout() {
        timer?.invalidate()
        timer = nil
    }

    func save() {
        guard newPassword.count >= 4 else { return show("Use at least 4 characters", error: true) }
        guard newPassword == again else { return show("The two passwords don't match", error: true) }
        let pw = newPassword
        LidGuardPassword.confirmOwner("change your Lid Guard password") { [weak self] ok in
            guard let self else { return }
            guard ok else { return self.show("Not changed", error: true) }
            if LidGuardPassword.set(pw) {
                self.newPassword = ""
                self.again = ""
                self.isCustom = true
                self.show("Saved", error: false)
            } else {
                self.show("Couldn't save it to your Keychain", error: true)
            }
        }
    }

    func reset() {
        LidGuardPassword.confirmOwner("reset your Lid Guard password") { [weak self] ok in
            guard let self else { return }
            guard ok else { return self.show("Not changed", error: true) }
            LidGuardPassword.reset()
            self.isCustom = false
            self.show("Reset to \(LidGuardPassword.defaultPassword)", error: false)
        }
    }

    private func show(_ text: String, error: Bool) {
        message = text
        isError = error
    }
}

/// Live "now 112°" next to the angle picker, so you can see where the line is.
private struct LidAngleReadout: View {
    @ObservedObject private var state = LidGuardSettingsState.shared

    var body: some View {
        Text(state.angle.map { "now \($0)°" } ?? "")
            .font(.system(size: 11).monospacedDigit())
            .foregroundColor(.secondary)
            .onAppear { state.startReadout() }
            .onDisappear { state.stopReadout() }
    }
}

/// Change the Lid Guard password. Asks for Touch ID or your Mac password first,
/// so someone at your unlocked Mac can't quietly change it.
private struct LidGuardPasswordRow: View {
    @ObservedObject private var state = LidGuardSettingsState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(state.isCustom ? "Password: your own" : "Password: \(LidGuardPassword.defaultPassword) (default — change it)")
                .font(.system(size: 11))
                .foregroundColor(state.isCustom ? .secondary : .orange)
            HStack(spacing: 6) {
                SecureField("New password", text: $state.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                SecureField("Again", text: $state.again)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .onSubmit { state.save() }
                Button("Save") { state.save() }
                    .disabled(state.newPassword.isEmpty)
            }
            .font(.system(size: 12))
            if !state.message.isEmpty {
                Text(state.message)
                    .font(.system(size: 11))
                    .foregroundColor(state.isError ? .red : .green)
            }
            if state.isCustom {
                Button("Reset to \(LidGuardPassword.defaultPassword)") { state.reset() }
                    .font(.system(size: 11))
                    .buttonStyle(.link)
            }
        }
    }
}
