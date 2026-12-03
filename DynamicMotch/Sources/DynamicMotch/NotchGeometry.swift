import AppKit

/// Where the island lives, in screen coordinates (origin bottom-left, like all AppKit screen math).
///
/// On a MacBook with a notch this *is* the notch. On a desktop Mac — or when you ask for it —
/// it becomes a floating pill under the menu bar, the size of the real Dynamic Island.
struct NotchGeometry: Equatable {
    var screenFrame: CGRect
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var centerX: CGFloat
    var hasNotch: Bool
    /// True when drawn as a free-floating capsule instead of growing out of the bezel.
    var isPill: Bool = false
    /// Distance from the top of the screen down to the island's top edge.
    var topGap: CGFloat = 0

    /// The island's top edge.
    var top: CGFloat { screenFrame.maxY - topGap }

    /// How much empty space the layout leaves in the middle. On a notch that's the notch
    /// itself (camera and sensors); on a pill it's the small gap the Dynamic Island keeps.
    var contentGap: CGFloat { isPill ? 34 : notchWidth }

    /// Idle pill size, in points. Smaller than the iPhone's island, since a Mac menu bar
    /// is shallower than a phone's status bar.
    static let pillSize = CGSize(width: 104, height: 28)
    /// How far below the *menu bar* the pill floats.
    static let pillMenuBarGap: CGFloat = 4

    /// Keeps the pill fully on screen, whatever it was dragged to.
    static func clampedCenterX(_ x: CGFloat, in frame: CGRect) -> CGFloat {
        let half = pillSize.width / 2 + 8
        return min(max(x, frame.minX + half), frame.maxX - half)
    }

    static func clampedTopGap(_ gap: CGFloat, in frame: CGRect) -> CGFloat {
        min(max(gap, 0), frame.height - pillSize.height - 8)
    }

    static func detect() -> NotchGeometry {
        let mode = AppSettings.shared.pillMode
        let screens = NSScreen.screens
        let notched = screens.first { $0.safeAreaInsets.top > 0 }

        if mode != "always", let s = notched,
           let left = s.auxiliaryTopLeftArea, let right = s.auxiliaryTopRightArea {
            let f = s.frame
            let width = f.width - left.width - right.width
            return NotchGeometry(
                screenFrame: f,
                notchWidth: width,
                notchHeight: s.safeAreaInsets.top,
                centerX: f.minX + left.width + width / 2,
                hasNotch: true
            )
        }

        let screen = NSScreen.main ?? screens.first
        let f = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let menuBar = screen.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 24

        if mode == "never" {
            return NotchGeometry(screenFrame: f, notchWidth: 185, notchHeight: max(menuBar, 24),
                                 centerX: f.midX, hasNotch: false)
        }

        // Desktop Mac: a pill that floats below the menu bar, wherever you dragged it to.
        let settings = AppSettings.shared
        let restX = f.midX + settings.pillOffsetX
        let restY = max(menuBar, 24) + pillMenuBarGap + settings.pillOffsetY
        return NotchGeometry(
            screenFrame: f,
            notchWidth: pillSize.width,
            notchHeight: pillSize.height,
            centerX: clampedCenterX(restX, in: f),
            hasNotch: false,
            isPill: true,
            topGap: clampedTopGap(restY, in: f)
        )
    }
}
