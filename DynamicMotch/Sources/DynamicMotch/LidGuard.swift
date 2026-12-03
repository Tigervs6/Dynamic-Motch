import AppKit
import IOKit
import IOKit.hid
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import Security

/// Lid Guard: blurs every screen when the lid tilts below an angle (default 80°),
/// then asks for Touch ID or the Lid Guard password.
/// Turn it on in Settings → Lid Guard or from the notch's right-click menu.
///
/// It's a privacy screen for shoulder-surfers, not a system lock (that's Ctrl+Cmd+Q).
final class LidGuard {
    static let shared = LidGuard()

    private var sensor: LidAngleSensor?
    private var triedSensor = false
    private var timer: Timer?
    private var armed = false
    private let hysteresis = 3
    private let lock = LidGuardLockController()

    private init() {}

    /// Called once at launch. Follows the setting from then on.
    func start() {
        NotificationCenter.default.addObserver(forName: AppSettings.lidGuardChanged, object: nil,
                                               queue: .main) { [weak self] _ in self?.apply() }
        apply()
    }

    /// Whether this Mac reports its lid angle at all.
    var hasSensor: Bool {
        if sensor == nil && !triedSensor {
            triedSensor = true
            sensor = LidAngleSensor()
        }
        return sensor != nil
    }

    var currentAngle: Int? { hasSensor ? sensor?.angle() : nil }

    /// Show the lock screen right away, to try it out.
    func testNow() {
        lock.lock(angle: currentAngle, test: true)
    }

    /// The Mac itself was just unlocked (password / Touch ID at the login screen):
    /// no need to ask a second time.
    func macUnlocked() {
        lock.dismiss(reason: "Mac unlocked")
    }

    private func apply() {
        if AppSettings.shared.lidGuard {
            guard hasSensor else {
                notchLog("Lid Guard: this Mac doesn't report a lid angle")
                return
            }
            guard timer == nil else { return }
            armed = false
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            notchLog("Lid Guard: on (below \(AppSettings.shared.lidGuardAngle)°)")
        } else if let t = timer {
            t.invalidate()
            timer = nil
            notchLog("Lid Guard: off")
        }
    }

    private func tick() {
        guard let angle = sensor?.angle() else { return }
        let threshold = AppSettings.shared.lidGuardAngle
        if angle >= threshold + hysteresis { armed = true }
        if armed, angle < threshold, !lock.isLocked {
            armed = false              // re-arms once the lid goes back up past the angle
            lock.lock(angle: angle, test: false)
        }
    }
}

// MARK: - Password (kept in your login Keychain)

enum LidGuardPassword {
    static let defaultPassword = "1234"
    private static let service = "com.dynamicmotch.lidguard"
    private static let account = "password"

    /// The password to unlock with: yours if you set one, otherwise the testing default.
    static var current: String { stored ?? defaultPassword }

    static var isCustom: Bool { stored != nil }

    private static var stored: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func set(_ password: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(password.utf8)
        add[kSecAttrLabel as String] = "Dynamic Motch Lid Guard"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Back to the default (1234).
    static func reset() {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
    }

    /// Asks for Touch ID or your Mac password before the Lid Guard password can change.
    static func confirmOwner(_ reason: String, _ done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            done(true)          // no way to check on this Mac: don't lock you out of your own setting
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }
}

// MARK: - Lid angle sensor

/// Apple's sensor hub exposes the hinge angle as a HID device
/// (vendor 0x05AC, product 0x8104, usage page 0x20, usage 0x8A). Feature report 1 = degrees.
final class LidAngleSensor {
    private let manager: IOHIDManager
    private let device: IOHIDDevice

    init?() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDProductIDKey: 0x8104,
            kIOHIDPrimaryUsagePageKey: 0x0020,
            kIOHIDPrimaryUsageKey: 0x008A,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard let set = IOHIDManagerCopyDevices(manager) as NSSet? else { return nil }
        var found: IOHIDDevice?
        for obj in set.allObjects {
            let dev = obj as! IOHIDDevice
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
            if LidAngleSensor.read(dev) != nil { found = dev; break }
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        guard let dev = found else { return nil }
        device = dev
    }

    func angle() -> Int? { LidAngleSensor.read(device) }

    private static func read(_ dev: IOHIDDevice) -> Int? {
        var report = [UInt8](repeating: 0, count: 8)
        var length = CFIndex(report.count)
        guard IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 1, &report, &length) == kIOReturnSuccess,
              length >= 3 else { return nil }
        return Int(UInt16(report[1]) | (UInt16(report[2]) << 8))
    }
}

// MARK: - Lock screen

private final class LidGuardWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class LidGuardLockController: NSObject {
    private(set) var isLocked = false
    private var windows: [NSWindow] = []
    private var passwordField = NSSecureTextField()
    private let status = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private var touchIDButton: NSButton!
    private let touchIDContainer = NSView()
    private var authContext: LAContext?
    private var previousApp: NSRunningApplication?

    // MARK: lock / unlock

    func lock(angle: Int?, test: Bool) {
        guard !isLocked else { return }
        isLocked = true
        notchLog("Lid Guard: locked\(angle.map { " at \($0)°" } ?? "")\(test ? " (test)" : "")")

        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front

        for (i, screen) in NSScreen.screens.enumerated() {
            let w = LidGuardWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            w.setFrame(screen.frame, display: false)

            let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.autoresizingMask = [.width, .height]

            let tint = NSView(frame: blur.bounds)
            tint.wantsLayer = true
            tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
            tint.autoresizingMask = [.width, .height]
            blur.addSubview(tint)
            w.contentView = blur

            if i == 0 {
                let text: String
                if test { text = "Test — unlock to continue" }
                else if let angle { text = "Lid dropped to \(angle)° — verify it's you" }
                else { text = "Verify it's you" }
                addPanel(to: blur, subtitleText: text)
            }

            w.alphaValue = 0
            w.orderFrontRegardless()
            windows.append(w)
        }

        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            windows.forEach { $0.animator().alphaValue = 1 }
        }, completionHandler: { [weak self] in
            guard let self, self.isLocked else { return }
            self.windows.first?.makeFirstResponder(self.passwordField)
        })

        tryTouchID()
    }

    func dismiss(reason: String) {
        guard isLocked else { return }
        isLocked = false
        authContext?.invalidate()
        authContext = nil
        passwordField.stringValue = ""
        windows.first?.makeFirstResponder(nil)
        notchLog("Lid Guard: unlocked (\(reason))")
        setStatus(reason, .systemGreen)

        let closing = windows
        windows = []
        let back = previousApp
        previousApp = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            closing.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: {
            closing.forEach { $0.orderOut(nil) }
            back?.activate(options: [])
        })
    }

    // MARK: panel

    private func addPanel(to parent: NSView, subtitleText: String) {
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.92).cgColor
        panel.layer?.cornerRadius = 18
        panel.layer?.borderWidth = 1
        panel.layer?.borderColor = NSColor(white: 1, alpha: 0.08).cgColor
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(panel)

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked")
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        icon.contentTintColor = .white

        let title = NSTextField(labelWithString: "Screen hidden")
        title.font = .systemFont(ofSize: 22, weight: .semibold)
        title.textColor = .white

        subtitle.stringValue = subtitleText
        subtitle.textColor = NSColor.white.withAlphaComponent(0.75)

        // Holds macOS's own Touch ID prompt, embedded in this panel.
        touchIDContainer.subviews.forEach { $0.removeFromSuperview() }
        touchIDContainer.translatesAutoresizingMaskIntoConstraints = false
        touchIDContainer.wantsLayer = true
        touchIDContainer.widthAnchor.constraint(equalToConstant: 72).isActive = true
        touchIDContainer.heightAnchor.constraint(equalToConstant: 72).isActive = true

        status.stringValue = ""
        status.textColor = .white
        status.alignment = .center

        touchIDButton = NSButton(title: "Try Touch ID Again", target: self, action: #selector(tryTouchID))
        touchIDButton.bezelStyle = .rounded
        touchIDButton.isHidden = true

        passwordField = NSSecureTextField()
        passwordField.placeholderString = nil
        passwordField.isBezeled = true
        passwordField.bezelStyle = .roundedBezel
        passwordField.drawsBackground = true
        passwordField.backgroundColor = .textBackgroundColor
        passwordField.target = self
        passwordField.action = #selector(submitPassword)
        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.widthAnchor.constraint(equalToConstant: 170).isActive = true

        let unlockButton = NSButton(title: "Unlock", target: self, action: #selector(submitPassword))
        unlockButton.bezelStyle = .rounded
        unlockButton.keyEquivalent = "\r"

        let pwLabel = NSTextField(labelWithString: "Password")
        pwLabel.textColor = NSColor.white.withAlphaComponent(0.75)
        let pwRow = NSStackView(views: [pwLabel, passwordField, unlockButton])
        pwRow.orientation = .horizontal
        pwRow.spacing = 8

        let stack = NSStackView(views: [icon, title, subtitle, touchIDContainer, status, touchIDButton, pwRow])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(6, after: title)
        stack.setCustomSpacing(18, after: subtitle)
        stack.edgeInsets = NSEdgeInsets(top: 28, left: 36, bottom: 28, right: 36)
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: panel.topAnchor),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            panel.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: parent.centerYAnchor),
            panel.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
        ])
    }

    private func setStatus(_ text: String, _ color: NSColor = .white) {
        status.stringValue = text
        status.textColor = color
    }

    // MARK: password

    @objc private func submitPassword() {
        guard isLocked else { return }
        if passwordField.stringValue == LidGuardPassword.current {
            dismiss(reason: "Unlocked with password")
        } else {
            passwordField.stringValue = ""
            setStatus("Wrong password", .systemRed)
            NSSound.beep()
        }
    }

    // MARK: Touch ID

    @objc private func tryTouchID() {
        guard isLocked else { return }
        authContext?.invalidate()

        let ctx = LAContext()
        ctx.localizedFallbackTitle = ""          // the password field is the fallback
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            touchIDContainer.isHidden = true
            touchIDButton.isHidden = true
            setStatus(unavailableMessage(error), .systemOrange)
            return
        }
        authContext = ctx

        touchIDContainer.subviews.forEach { $0.removeFromSuperview() }
        touchIDContainer.isHidden = false
        let authView = LAAuthenticationView(context: ctx, controlSize: .regular)
        authView.translatesAutoresizingMaskIntoConstraints = false
        touchIDContainer.addSubview(authView)
        NSLayoutConstraint.activate([
            authView.centerXAnchor.constraint(equalTo: touchIDContainer.centerXAnchor),
            authView.centerYAnchor.constraint(equalTo: touchIDContainer.centerYAnchor),
            authView.widthAnchor.constraint(lessThanOrEqualTo: touchIDContainer.widthAnchor),
            authView.heightAnchor.constraint(lessThanOrEqualTo: touchIDContainer.heightAnchor),
        ])
        touchIDContainer.layer?.masksToBounds = true

        touchIDButton.isHidden = true
        setStatus("Touch the Touch ID key, or enter your password")

        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                           localizedReason: "unlock your screen") { [weak self] success, err in
            DispatchQueue.main.async {
                guard let self, self.isLocked, self.authContext === ctx else { return }
                if success {
                    self.dismiss(reason: "Welcome back")
                } else {
                    self.touchIDButton.isHidden = false
                    self.setStatus(self.failureMessage(err), .systemRed)
                }
            }
        }
    }

    private func unavailableMessage(_ error: NSError?) -> String {
        switch LAError.Code(rawValue: error?.code ?? 0) {
        case .biometryNotEnrolled:  return "No fingerprints set up — use your password"
        case .biometryLockout:      return "Touch ID locked — use your password"
        case .biometryNotAvailable: return "Touch ID not available — use your password"
        default:                    return "Touch ID unavailable — use your password"
        }
    }

    private func failureMessage(_ error: Error?) -> String {
        switch (error as? LAError)?.code {
        case .authenticationFailed: return "Fingerprint not recognized — try again or use your password"
        case .biometryLockout:      return "Too many tries — Touch ID locked, use your password"
        case .userCancel, .appCancel, .systemCancel:
            return "Touch ID cancelled — try again or use your password"
        default:                    return "Touch ID failed — try again or use your password"
        }
    }
}
