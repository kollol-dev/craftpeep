import CoreGraphics

/// Flicking a widget off the side of a display docks it: the widget slides away and a thin tab on that
/// edge brings it back.
public enum DockSide: String, Sendable, CaseIterable {
    case left, right
}

extension DesktopLayout {
    /// The size of the tab left on the edge.
    public static let tabSize = CGSize(width: 14, height: 72)
    /// How fast, in points per second, a release must be moving sideways to count as a flick.
    public static let flickSpeed: CGFloat = 1_500

    /// The edge a widget let go at `frame`, moving sideways at `velocityX` points per second, docks to,
    /// if any. It docks when more than half of it is past an edge, or when it is flicked towards an edge
    /// from the outer third of the display on that side. `openSides` leaves out edges that border another
    /// display, where dragging across is ordinary movement.
    public static func dockSide(for frame: CGRect, velocityX: CGFloat, in visible: CGRect,
                                openSides: Set<DockSide> = Set(DockSide.allCases)) -> DockSide? {
        let side: DockSide?
        if frame.midX < visible.minX {
            side = .left
        } else if frame.midX > visible.maxX {
            side = .right
        } else if velocityX <= -flickSpeed, frame.midX < visible.minX + visible.width / 3 {
            side = .left
        } else if velocityX >= flickSpeed, frame.midX > visible.maxX - visible.width / 3 {
            side = .right
        } else {
            side = nil
        }
        return side.flatMap { openSides.contains($0) ? $0 : nil }
    }

    /// Where the tab of a widget docked at `side` sits: on that edge, level with the middle of the widget.
    public static func tabFrame(for frame: CGRect, side: DockSide, in visible: CGRect) -> CGRect {
        let y = min(max(frame.midY - tabSize.height / 2, visible.minY), visible.maxY - tabSize.height)
        let x = side == .left ? visible.minX : visible.maxX - tabSize.width
        return CGRect(x: x, y: y, width: tabSize.width, height: tabSize.height)
    }

    /// Just past the edge, where a docking widget slides to before it is hidden.
    public static func offscreenFrame(for frame: CGRect, side: DockSide, in visible: CGRect) -> CGRect {
        var result = frame
        result.origin.x = side == .left ? visible.minX - frame.width - 2 : visible.maxX + 2
        return result
    }

    /// Where a docked widget comes back to: where it was let go, pulled fully onto the display.
    public static func homeFrame(for frame: CGRect, in visible: CGRect) -> CGRect {
        clamp(frame, in: visible)
    }
}
