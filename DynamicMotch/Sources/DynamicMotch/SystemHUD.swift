import AppKit
import CoreAudio
import AudioToolbox

/// Watches the system volume so the notch can show a slim bar when you change it.
/// (macOS still shows its own big square; this one appears in the notch alongside it.)
final class VolumeMonitor {
    /// level 0…1, muted
    var onChange: ((Float, Bool) -> Void)?

    private var timer: Timer?
    private var lastLevel: Float?
    private var lastMuted: Bool?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    private func poll() {
        guard let device = defaultOutputDevice() else { return }
        guard let level = volume(of: device) else { return }
        let muted = isMuted(device)

        defer {
            lastLevel = level
            lastMuted = muted
        }
        // The first reading just establishes a baseline — don't flash the notch at launch.
        guard let previous = lastLevel, let previousMuted = lastMuted else { return }
        if abs(level - previous) < 0.001 && muted == previousMuted { return }
        onChange?(level, muted)
    }

    private func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                         &size, &device) == noErr, device != 0 else { return nil }
        return device
    }

    /// The slider's value. 'vmvc' is what the menu-bar volume slider maps to; when a device
    /// doesn't expose it, fall back to the standard per-channel scalar volume.
    private func volume(of device: AudioDeviceID) -> Float? {
        let virtualMainVolume = AudioObjectPropertySelector(0x766d7663)   // 'vmvc'
        if let value = scalar(device, selector: virtualMainVolume, channel: 0) { return value }
        if let value = scalar(device, selector: kAudioDevicePropertyVolumeScalar, channel: 0) { return value }
        let channels = [scalar(device, selector: kAudioDevicePropertyVolumeScalar, channel: 1),
                        scalar(device, selector: kAudioDevicePropertyVolumeScalar, channel: 2)].compactMap { $0 }
        guard !channels.isEmpty else { return nil }
        return channels.reduce(0, +) / Float(channels.count)
    }

    private func scalar(_ device: AudioDeviceID, selector: AudioObjectPropertySelector,
                        channel: UInt32) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: channel)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
        else { return nil }
        return max(0, min(value, 1))
    }

    private func isMuted(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
        else { return false }
        return value != 0
    }
}

/// Watches the built-in display's brightness.
///
/// macOS has no public API for reading brightness, so this loads DisplayServices at runtime.
/// If a future macOS drops it, the brightness bar simply never appears (everything else is fine).
final class BrightnessMonitor {
    var onChange: ((Float) -> Void)?

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var getBrightness: GetBrightness?
    private var timer: Timer?
    private var last: Float?

    private(set) var isAvailable = false

    func start() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        if let h = dlopen(path, RTLD_LAZY) {
            if let sym = dlsym(h, "DisplayServicesGetBrightness") {
                handle = h
                getBrightness = unsafeBitCast(sym, to: GetBrightness.self)
                isAvailable = true
                notchLog("Brightness: using DisplayServicesGetBrightness")
            } else {
                dlclose(h)
            }
        }

        guard isAvailable else {
            notchLog("Brightness: no API available on this macOS — brightness bar disabled")
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    private func poll() {
        guard let read = getBrightness else { return }
        var value: Float = 0
        guard read(CGMainDisplayID(), &value) == 0 else { return }
        value = max(0, min(value, 1))

        defer { last = value }
        guard let previous = last else { return }      // first reading is just a baseline
        if abs(value - previous) < 0.004 { return }
        onChange?(value)
    }
}
