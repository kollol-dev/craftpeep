import CoreGraphics

/// The shelf that opens from the notch: where the notch is, and how large the shelf under it is.
public enum NotchShelf {
    /// Space around the widgets inside the shelf, and between them.
    public static let padding: CGFloat = 14
    public static let gap: CGFloat = 12

    /// The notch on a display, from the menu bar areas macOS reports either side of it
    /// (`NSScreen.auxiliaryTopLeftArea` and `auxiliaryTopRightArea`). Nil when the display has no notch:
    /// either area is missing, or they leave no gap between them.
    public static func notch(left: CGRect?, right: CGRect?) -> CGRect? {
        guard let left, let right, right.minX > left.maxX, left.height > 0 else { return nil }
        let top = max(left.maxY, right.maxY)
        let height = min(left.height, right.height)
        return CGRect(x: left.maxX, y: top - height, width: right.minX - left.maxX, height: height)
    }

    /// The shelf holding widgets of `sizes`, side by side: it hangs from the top of the screen, centred on
    /// the notch and at least as wide, kept inside `screen` (the display's whole frame).
    public static func frame(notch: CGRect, sizes: [CGSize], in screen: CGRect) -> CGRect {
        let contentWidth = sizes.map(\.width).reduce(0, +) + gap * CGFloat(max(sizes.count - 1, 0))
        let contentHeight = sizes.map(\.height).max() ?? 0
        let width = min(max(contentWidth + padding * 2, notch.width), screen.width)
        let height = min(notch.height + contentHeight + padding * 2, screen.height)
        let x = min(max(notch.midX - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: notch.maxY - height, width: width, height: height)
    }

    /// How long the pointer may be away before the shelf closes.
    public static let leaveDelay: Double = 0.25
    /// How long a shelf opened without the pointer on it (a click elsewhere, the debug command) stays open
    /// waiting for the pointer to arrive.
    public static let unvisitedGrace: Double = 4

    /// Whether an open shelf should close, judged from where the pointer is rather than from enter and exit
    /// events, which AppKit does not send for a window that appears under a pointer already there.
    /// `visited` is whether the pointer has been over the shelf or notch since it opened; `outsideFor` is
    /// how long it has been away, zero while it is over them.
    public static func shouldClose(openFor: Double, visited: Bool, outsideFor: Double) -> Bool {
        guard outsideFor > 0 else { return false }
        return visited ? outsideFor >= leaveDelay : openFor >= unvisitedGrace
    }

    /// Where each widget sits inside a shelf of `frame`, left to right, below the notch.
    public static func slots(for sizes: [CGSize], in frame: CGRect, notchHeight: CGFloat) -> [CGRect] {
        let contentWidth = sizes.map(\.width).reduce(0, +) + gap * CGFloat(max(sizes.count - 1, 0))
        var x = frame.midX - contentWidth / 2
        let top = frame.maxY - notchHeight - padding
        return sizes.map { size in
            defer { x += size.width + gap }
            return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
        }
    }
}
