import AppKit
import SwiftUI
import Combine

/// The screen you get when your Mac comes back: the desktop frosts over, "hello" writes itself
/// out, and a "Let's go" button hands the desktop back when you're ready.
final class WelcomeScreen {
    var enabled: Bool {
        get { AppSettings.shared.welcomeScreen }
        set { AppSettings.shared.welcomeScreen = newValue }
    }

    private var window: NSWindow?
    private var state: WelcomeState?
    private var keyMonitor: Any?
    private var lastShown = Date.distantPast

    /// Shown on wake and unlock. Repeat calls within a few seconds are ignored, because
    /// macOS fires several wake notifications in a row.
    func show() {
        guard enabled, window == nil else { return }
        guard Date().timeIntervalSince(lastShown) > 4 else { return }
        lastShown = Date()
        guard let screen = NSScreen.main else { return }

        let state = WelcomeState(name: AppSettings.shared.userName)
        self.state = state

        let panel = WelcomePanel(contentRect: screen.frame,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let host = FirstMouseHostingView(rootView: WelcomeView(state: state, dismiss: { [weak self] in
            self?.dismiss()
        }))
        host.frame = CGRect(origin: .zero, size: screen.frame.size)
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        window = panel

        // Esc or Return get you out too, in case the pointer is somewhere awkward.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 || event.keyCode == 36 {
                self?.dismiss()
                return nil
            }
            return event
        }

        // Never trap the screen: it lets go on its own after half a minute.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            if self?.window === panel { self?.dismiss() }
        }

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            state.writing = 1
            state.phase = .ready
        } else {
            withAnimation(.easeOut(duration: 0.5)) { state.phase = .greeting }
            let duration = 2.6
            withAnimation(.easeInOut(duration: duration)) { state.writing = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.35) {
                withAnimation(.easeOut(duration: 0.5)) { state.phase = .ready }
            }
        }
    }

    func dismiss() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        guard let panel = window else { return }
        window = nil
        state = nil

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.45
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }
}

/// Borderless panels can't take the keyboard unless they say so, and Esc needs to reach us.
final class WelcomePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class WelcomeState: ObservableObject {
    enum Phase { case blank, greeting, ready }

    @Published var phase: Phase = .blank
    /// 0 — nothing written yet · 1 — the whole greeting is on screen.
    @Published var writing: CGFloat = 0
    let name: String
    let shownAt = Date()

    init(name: String) {
        self.name = name
    }
}

struct WelcomeView: View {
    @ObservedObject var state: WelcomeState
    let dismiss: () -> Void

    private var subtitle: String {
        state.name.isEmpty ? "Welcome back" : "Welcome back, \(state.name)"
    }

    /// "hello", written out in one unbroken stroke like Apple's setup screen. The trim walks
    /// the pen along the line at an even pace, so it looks written rather than faded in.
    private var handwriting: some View {
        HelloShape()
            .trim(from: 0, to: state.writing)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            // Two glows: a tight one for the neon edge, a wide one so it lights the glass.
            .shadow(color: .white.opacity(0.55), radius: 4)
            .shadow(color: .white.opacity(0.30), radius: 18)
            .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
            .frame(width: 400, height: 190)
            .opacity(state.phase == .blank ? 0 : 1)
    }

    var body: some View {
        ZStack {
            // Frosted glass: your desktop is still there, just out of focus.
            GlassBackground()
                .ignoresSafeArea()

            // A soft sheen across the glass, brighter at the top, like light catching it.
            LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.02),
                                    Color.black.opacity(0.18)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .blendMode(.plusLighter)
                .opacity(0.9)

            VStack {
                Spacer()

                VStack(spacing: 10) {
                    handwriting
                    VStack(spacing: 6) {
                        Text(subtitle)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .foregroundColor(.white.opacity(0.9))
                        Text(state.shownAt, format: .dateTime.weekday(.wide).hour().minute())
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                    .opacity(state.phase == .ready ? 1 : 0)
                    .offset(y: state.phase == .ready ? 0 : 6)
                }

                Spacer()

                Button(action: dismiss) {
                    Text("Let's go")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .frame(width: 190, height: 46)
                        .background(
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                        )
                }
                .buttonStyle(.plain)
                .opacity(state.phase == .ready ? 1 : 0)
                .offset(y: state.phase == .ready ? 0 : 10)
                .padding(.bottom, 80)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if state.phase == .ready { dismiss() } }
    }
}

/// The macOS blur behind the welcome screen.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// The word "hello" as a single pen stroke. Plotted in a 534 × 243 design box (y grows downward)
/// and scaled to fit whatever frame it's given, keeping its proportions.
struct HelloShape: Shape {
    private static let box = CGRect(x: 70, y: 70, width: 534, height: 243)
    private static let start = CGPoint(x: 70, y: 300)

    /// Each row is one cubic curve: control 1, control 2, end point.
    private static let curves: [[CGFloat]] = [
        // h — up into the tall loop, down the stem, over the hump
        [112, 284, 170, 180, 172, 112],
        [174, 62, 138, 56, 132, 100],
        [126, 150, 112, 240, 104, 300],
        [114, 250, 142, 206, 172, 208],
        [200, 210, 200, 262, 192, 296],
        [198, 316, 222, 314, 240, 298],
        // e
        [262, 280, 298, 266, 302, 238],
        [306, 210, 266, 204, 256, 238],
        [246, 274, 270, 306, 312, 300],
        // l
        [350, 290, 398, 184, 400, 112],
        [402, 62, 366, 56, 360, 100],
        [354, 150, 342, 240, 346, 298],
        [352, 318, 376, 316, 392, 300],
        // l
        [424, 270, 468, 180, 470, 112],
        [472, 62, 436, 56, 430, 100],
        [424, 150, 412, 240, 416, 298],
        [422, 318, 446, 316, 462, 296],
        // o, and the little flick off the end
        [476, 262, 500, 226, 534, 224],
        [574, 222, 584, 272, 556, 296],
        [528, 318, 488, 304, 492, 264],
        [494, 236, 522, 222, 548, 230],
        [566, 236, 580, 248, 604, 248],
    ]

    func path(in rect: CGRect) -> Path {
        // Leave room for the round pen tip so it isn't clipped at the edges.
        let area = rect.insetBy(dx: 8, dy: 8)
        let box = Self.box
        let scale = min(area.width / box.width, area.height / box.height)
        let dx = area.midX - box.midX * scale
        let dy = area.midY - box.midY * scale
        func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * scale + dx, y: y * scale + dy)
        }

        var path = Path()
        path.move(to: place(Self.start.x, Self.start.y))
        for c in Self.curves {
            path.addCurve(to: place(c[4], c[5]),
                          control1: place(c[0], c[1]),
                          control2: place(c[2], c[3]))
        }
        return path
    }
}
