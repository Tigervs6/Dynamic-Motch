import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panelSize = CGSize(width: 680, height: 300)

    private var model: IslandModel!
    private var panel: NotchPanel!
    private var tracker: MouseTracker!

    private let media = MediaService()
    private let privacy = PrivacyMonitor()
    private let batteryMonitor = BatteryMonitor()
    private let bluetooth = BluetoothMonitor()
    private let calls = CallMonitor()
    private let notifications = NotificationMonitor()
    private let clock = ClockMonitor()
    private let welcome = WelcomeScreen()
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private let calendar = CalendarMonitor()

    private var ticker: Timer?
    private var tickCount = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let geometry = NotchGeometry.detect()
        model = IslandModel(geometry: geometry)
        model.windowWidth = panelSize.width

        let frame = panelFrame(for: geometry)
        model.windowWidth = frame.width
        panel = NotchPanel(contentRect: frame)
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model))
        host.frame = CGRect(origin: .zero, size: frame.size)
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()

        tracker = MouseTracker(model: model, panel: panel)
        tracker.start()

        media.model = model
        model.mediaService = media
        media.start()

        model.battery = batteryMonitor.read()

        bluetooth.onEvent = { [weak self] name, connected, audio in
            self?.model.show(.bluetooth(name: name, connected: connected, audio: audio), duration: 2.8)
        }
        bluetooth.start()

        model.callMonitor = calls
        calls.onChange = { [weak self] call in
            self?.model.setIncomingCall(call)
        }
        calls.start()

        model.notificationMonitor = notifications
        notifications.onNew = { [weak self] n in
            self?.model.showNotification(n)
        }
        notifications.onAirDrop = { [weak self] request in
            self?.model.setAirDrop(request)
        }
        notifications.start()

        clock.onChange = { [weak self] seconds in
            self?.model.setSystemTimer(seconds)
        }
        clock.start()

        volume.onChange = { [weak self] level, muted in
            self?.model.showVolume(level, muted: muted)
        }
        volume.start()

        brightness.onChange = { [weak self] level in
            self?.model.showBrightness(level)
        }
        brightness.start()

        calendar.onChange = { [weak self] event in
            self?.model.setNextEvent(event)
            self?.model.calendarAccess = self?.calendar.accessGranted ?? false
        }
        calendar.start()

        model.welcome = welcome
        LidGuard.shared.start()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(self, selector: #selector(screensWoke),
                                    name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspaceCenter.addObserver(self, selector: #selector(screensWoke),
                                    name: NSWorkspace.didWakeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenUnlocked),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenLocked),
            name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)

        ticker = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(tick),
                                      userInfo: nil, repeats: true)

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)

        // First launch: open Settings so you can say what the welcome screen should call you.
        if !AppSettings.shared.hasBeenSetUp {
            AppSettings.shared.hasBeenSetUp = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self = self else { return }
                SettingsWindowController.shared.show(model: self.model)
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: AppSettings.geometryChanged, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        media.stop()
        welcome.dismiss()
    }

    // MARK: - Lid / lock

    /// Lid opened or display woke. If the Mac is still locked, the greeting waits for the unlock.
    @objc private func screensWoke() {
        guard !Self.screenIsLocked() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.welcome.show()
        }
        calendar.refresh()
    }

    @objc private func screenUnlocked() {
        LidGuard.shared.macUnlocked()      // you just unlocked the Mac: don't ask twice
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.welcome.show()
        }
        calendar.refresh()
    }

    @objc private func screenLocked() {
        welcome.dismiss()
    }

    private static func screenIsLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Int) == 1
    }

    /// A pill can be dragged anywhere, so its window covers the whole screen and the
    /// island positions itself inside. A notch island only needs a strip under the notch.
    private func panelFrame(for g: NotchGeometry) -> CGRect {
        if g.isPill { return g.screenFrame }
        return CGRect(x: g.centerX - panelSize.width / 2, y: g.top - panelSize.height,
                      width: panelSize.width, height: panelSize.height)
    }

    @objc private func tick() {
        tickCount += 1
        model.tick()

        let p = privacy.read()
        if model.cameraOn != p.camera { model.cameraOn = p.camera }
        if model.micOn != p.mic { model.micOn = p.mic }

        if tickCount % 3 == 0 {
            model.updateBattery(batteryMonitor.read())
        }
        if tickCount % 60 == 0 {
            calendar.refresh()
        }
    }

    @objc private func screensChanged() {
        let g = NotchGeometry.detect()
        model.geometry = g
        let frame = panelFrame(for: g)
        model.windowWidth = frame.width
        panel.setFrame(frame, display: true)
        if let host = panel.contentView {
            host.frame = CGRect(origin: .zero, size: frame.size)
        }
    }
}
