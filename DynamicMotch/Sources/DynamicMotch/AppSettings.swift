import Foundation
import Combine

/// Every on/off switch in one place, saved between launches.
/// Keys match the ones used elsewhere, so existing toggles stay in sync.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private func bool(_ key: String, default defaultValue: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
    }

    private func set(_ value: Bool, _ key: String) {
        objectWillChange.send()
        UserDefaults.standard.set(value, forKey: key)
    }

    /// The black "welcome back" screen when your Mac comes back.
    var welcomeScreen: Bool {
        get { bool("welcomeScreen", default: true) }
        set { set(newValue, "welcomeScreen") }
    }

    /// What the welcome screen calls you. Asked for on first launch.
    var userName: String {
        get { UserDefaults.standard.string(forKey: "userName") ?? "" }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "userName")
        }
    }

    /// Set once the first-launch greeting has been dealt with.
    var hasBeenSetUp: Bool {
        get { bool("hasBeenSetUp", default: false) }
        set { set(newValue, "hasBeenSetUp") }
    }

    var hideMacBanners: Bool {
        get { bool("hideMacBanners", default: false) }
        set { set(newValue, "hideMacBanners") }
    }

    var volumeHUD: Bool {
        get { bool("volumeHUD", default: true) }
        set { set(newValue, "volumeHUD") }
    }

    var brightnessHUD: Bool {
        get { bool("brightnessHUD", default: true) }
        set { set(newValue, "brightnessHUD") }
    }

    var calendar: Bool {
        get { bool("calendarEnabled", default: true) }
        set { set(newValue, "calendarEnabled") }
    }

    var clockTimers: Bool {
        get { bool("clockTimers", default: true) }
        set { set(newValue, "clockTimers") }
    }

    var notifications: Bool {
        get { bool("notificationsEnabled", default: true) }
        set { set(newValue, "notificationsEnabled") }
    }

    var debugLogging: Bool {
        get { bool("debugLogging", default: false) }
        set { set(newValue, "debugLogging") }
    }

    /// "auto" — pill only on Macs without a notch · "always" · "never".
    var pillMode: String {
        get { UserDefaults.standard.string(forKey: "pillMode") ?? "auto" }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "pillMode")
            NotificationCenter.default.post(name: AppSettings.geometryChanged, object: nil)
        }
    }

    /// While locked the island stays put and drags hide it; unlocked, you drag it around.
    var positionLocked: Bool {
        get { bool("positionLocked", default: true) }
        set { set(newValue, "positionLocked") }
    }

    /// Where you dragged it to, measured from the top centre of the screen.
    var pillOffsetX: CGFloat {
        get { CGFloat(UserDefaults.standard.double(forKey: "pillOffsetX")) }
        set { UserDefaults.standard.set(Double(newValue), forKey: "pillOffsetX") }
    }

    var pillOffsetY: CGFloat {
        get { CGFloat(UserDefaults.standard.double(forKey: "pillOffsetY")) }
        set { UserDefaults.standard.set(Double(newValue), forKey: "pillOffsetY") }
    }

    func resetPosition() {
        objectWillChange.send()
        pillOffsetX = 0
        pillOffsetY = 0
        NotificationCenter.default.post(name: AppSettings.geometryChanged, object: nil)
    }

    /// Posted when a setting changes where the island should be drawn.
    static let geometryChanged = Notification.Name("DynamicMotchGeometryChanged")

    /// Lid Guard: blur the screen when the lid tilts below `lidGuardAngle`.
    var lidGuard: Bool {
        get { bool("lidGuard", default: false) }
        set {
            set(newValue, "lidGuard")
            NotificationCenter.default.post(name: AppSettings.lidGuardChanged, object: nil)
        }
    }

    /// Degrees. Below this the screen blurs.
    var lidGuardAngle: Int {
        get { UserDefaults.standard.object(forKey: "lidGuardAngle") as? Int ?? 80 }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "lidGuardAngle")
        }
    }

    static let lidGuardChanged = Notification.Name("DynamicMotchLidGuardChanged")

    /// How early a meeting shows up in the notch.
    var calendarLeadMinutes: Int {
        get { UserDefaults.standard.object(forKey: "calendarLeadMinutes") as? Int ?? 15 }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: "calendarLeadMinutes")
        }
    }
}
