# Dynamic Motch

**A Dynamic Island for your Mac.** The notch grows into a live, animated island for music, calls,
notifications, meetings, timers, charging and more. Hover to expand it, swipe up to tuck it away.
On a Mac without a notch it becomes a floating pill under the menu bar.

> macOS 13 or later. Best on a MacBook with a notch (MacBook Pro 14"/16" 2021+, MacBook Air M2+).
> Not affiliated with Apple.

## Features

| | |
|---|---|
| 🎵 **Now Playing** | Anything Control Center shows: Spotify, Apple Music, Podcasts, and YouTube or other video in any browser. Artwork, a waveform tinted to match it, a progress bar, and play/pause/skip. |
| 📞 **Incoming calls** | FaceTime, iPhone calls on your Mac, WhatsApp, Zoom, Teams and more, with **Accept / Decline**. A call timer once you answer. |
| 💬 **Notifications** | Banners drop out of the notch; click one to open it. Optionally hide the regular macOS banners. |
| 📅 **Next meeting** | Your next calendar event 5, 15, 30 or 60 minutes ahead, with a button to join it. |
| 📤 **AirDrop** | Incoming AirDrop with **Accept / Decline**. Drag files onto the notch to park them, ready to AirDrop. |
| ⏱ **Timers** | Quick timers in the notch, and a live countdown of any timer running in the Clock app. |
| 🔊 **Volume & brightness** | A slim bar in the notch instead of the big macOS overlay. |
| 🔋 **Battery** | Charging animation when you plug in; warnings at 20% and 10%. |
| 🎧 **AirPods & Bluetooth** | A banner when devices connect or disconnect. |
| 🟢 **Privacy dots** | Shows when the camera or microphone is in use. |
| 👋 **Welcome screen** | A short "welcome back" greeting when your Mac wakes, using your name. |
| 🔒 **Lid Guard** | Blurs every screen when you tilt the lid down, and asks for Touch ID or a password. [More below.](#lid-guard) |

**Gestures**

- **Hover** over the notch to expand it.
- **Click** to jump to the app that's playing.
- **Two-finger swipe up** (or drag the island up) to tuck it into the notch; **swipe down** on the notch to bring it back.
- **Swipe sideways** to switch between two activities.
- **Drag files** onto the notch to park them for AirDrop.
- **Right-click** for Settings, Lid Guard on/off, and Quit.

## Install

### Option A: download

1. Download **DynamicMotch.zip** from the [Releases](../../releases) page and unzip it.
2. Drag **DynamicMotch.app** into Applications.
3. The app isn't notarized by Apple, so macOS blocks it the first time. Either open it once and click
   **Open Anyway** in **System Settings → Privacy & Security**, or run:
   ```
   xattr -dr com.apple.quarantine /Applications/DynamicMotch.app
   ```
4. Open it. There's no Dock icon — hover over your notch. Settings opens on first launch.

### Option B: build it yourself

You need Apple's command line tools (`xcode-select --install`). Then:

```
./build.sh
```

This builds the app, signs it with a local certificate it creates in your keychain (so macOS remembers its
permissions across rebuilds), installs the Now Playing helper and launches the app. If a keychain window asks
about `codesign`, click **Always Allow**.

`./build.sh --release` makes a shareable `dist/DynamicMotch.zip` instead.

## Settings

Right-click the notch → **Settings…**

- **General** — start at login, welcome screen, the name it calls you
- **Shape** — use the real notch, always a floating pill, or never a pill
- **Position** — unlock to drag the island anywhere, lock it again, or re-centre it
- **In the notch** — turn each feature on or off; how early meetings appear
- **Lid Guard** — on/off, trigger angle, password, test
- **Permissions** — status and shortcuts to System Settings
- **Troubleshooting** — media status, debug logging, open the log, quit

## Lid Guard

When the lid tilts below a set angle (80° by default), every screen fades to a dark blur with a lock panel.
Unlock with **Touch ID** (the fingerprint prompt is built into the panel) or the **Lid Guard password**.
Handy when someone walks up behind you and you push the screen down.

- **Turn on:** right-click the notch → **Lid Guard**, or Settings → Lid Guard.
- **Angle:** 60°–110°. Settings shows the live lid angle so you can pick a good line.
- **Password:** `1234` until you change it. Changing or resetting it asks for Touch ID or your Mac password
  first. It's stored in your login Keychain, not in a settings file.
- **Test it now** shows the lock screen straight away.
- After an unlock it waits until the lid goes back above the angle before it can trigger again.
- If you close the lid fully and unlock the Mac at the normal login screen, Lid Guard steps aside instead
  of asking twice. After unlocking, it returns you to the app you were using.

Lid Guard reads the hinge sensor that Apple's sensor hub exposes (2019 16" MacBook Pro and newer MacBooks;
some M1-era models don't report it — Settings tells you if yours doesn't). It's a **privacy screen, not a
system lock**: for real security use **Ctrl+Cmd+Q**.

## Permissions

| Permission | What it's for | Where |
|---|---|---|
| **Accessibility** | Notifications, calls and AirDrop in the notch, and Accept / Decline | System Settings → Privacy & Security → Accessibility |
| Calendar | Your next meeting | Asked automatically |
| Bluetooth | AirPods and other devices connecting | Asked automatically |
| Automation (optional) | Backup media reading for Music, Spotify and browser tabs | Asked automatically |

Touch ID for Lid Guard needs no permission: macOS checks the fingerprint and only tells the app whether it matched.

## Privacy

Dynamic Motch runs entirely on your Mac: **no analytics, no accounts, no servers**. The only network requests are
for album or video artwork that a media app points it to.

Notification and call text is read through Accessibility and only kept in memory while shown. The log
(`~/Library/Logs/DynamicMotch.log`) records technical events only; message text, caller names and song titles
are logged only with **Debug logging** turned on in Settings.

## Troubleshooting

- **Nothing happens when I hover:** check the app is running; right-click where the notch is. If nothing appears, open it again.
- **Notifications or calls don't show:** turn on Accessibility, then quit and reopen the app.
- **Media doesn't show:** Settings → Troubleshooting shows the media status; **Open log** and look for lines starting with `Media:`.
- **Lid Guard toggle is greyed out:** this Mac doesn't report its lid angle.
- **Touch ID keeps failing on the lock panel:** check the finger is added in System Settings → Touch ID & Password, or use the password.
- **Build fails with "plugin for module 'SwiftUIMacros' not found":** your command line tools lack SwiftUI's macro plugin. Avoid `@State` in new views (the app keeps view state in `ObservableObject`s), or install full Xcode.
- **Quit:** right-click the notch → **Quit Dynamic Motch**.

## How it works

| File | What it does |
|---|---|
| `DynamicMotchApp.swift`, `AppDelegate.swift` | Startup; wires every monitor to the island |
| `AppSettings.swift` | Every setting, saved between launches |
| `SettingsWindow.swift` | The Settings window |
| `NotchGeometry.swift` | Reads the notch size, or places the pill |
| `NotchShape.swift`, `NotchPanel.swift` | The black shape that grows out of the notch, and its window |
| `IslandModel.swift` | States (idle / compact / alert / expanded), sizes, priorities |
| `IslandViews.swift` | Everything you see, plus the right-click menu |
| `MouseTracker.swift` | Hover, click-through, trackpad swipes |
| `NowPlayingAdapter.swift`, `MediaService.swift` | Now Playing via the bundled helper, with an AppleScript fallback |
| `CallMonitor.swift` | Incoming call detection and Accept / Decline |
| `NotificationMonitor.swift` | Notification banners and incoming AirDrop |
| `CalendarMonitor.swift` | Next meeting |
| `ClockMonitor.swift` | Mirrors a running Clock app timer |
| `SystemHUD.swift` | Volume and brightness bars |
| `SystemMonitors.swift` | Camera/mic, battery, Bluetooth |
| `WelcomeScreen.swift` | The welcome-back greeting |
| `LidGuard.swift` | Lid angle sensor, blur lock screen, Touch ID, Keychain password |
| `LoginItem.swift` | Start at login |
| `Log.swift` | Privacy-aware logging |
| `Tools/ClockProbe.swift` | Debug script: prints what macOS exposes about a Clock timer |

Since macOS 15.4 only Apple-signed programs can read Now Playing, so the app uses the open-source
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (see `THIRD_PARTY_NOTICES.md`).
A future macOS update may break it; the app then falls back to reading Music, Spotify and browser tabs directly.

## Releasing

Push a version tag and GitHub Actions builds `DynamicMotch.zip` and attaches it to a release:

```
git tag v1.0 && git push origin v1.0
```

## License

MIT — see `LICENSE`. Third-party code is listed in `THIRD_PARTY_NOTICES.md`.
