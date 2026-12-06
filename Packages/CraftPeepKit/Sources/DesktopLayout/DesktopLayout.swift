import CoreGraphics

/// Where desktop widgets go: snapping a dropped widget into place, keeping widgets apart, and laying a
/// display out in a grid. Plain rectangle arithmetic in screen coordinates (origin bottom-left, y up),
/// so it can be tested without windows.
public enum DesktopLayout {
    /// Space kept between widgets, and between a widget and the screen edge when snapped to it.
    public static let gap: CGFloat = 12
    /// How close an edge must be to pull a widget onto it.
    public static let snapDistance: CGFloat = 12
    /// Distance from the screen edge where Arrange starts.
    public static let margin: CGFloat = 24

    /// Moves a frame so it lies within `visible`, as far as its size allows.
    public static func clamp(_ frame: CGRect, in visible: CGRect) -> CGRect {
        var result = frame
        result.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width))
        result.origin.y = min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
        return result
    }

    /// True when two frames are closer than the gap.
    public static func crowds(_ a: CGRect, _ b: CGRect) -> Bool {
        a.insetBy(dx: -gap / 2 + 0.5, dy: -gap / 2 + 0.5).intersects(b.insetBy(dx: -gap / 2 + 0.5, dy: -gap / 2 + 0.5))
    }

    /// Where a widget dropped at `frame` settles: kept on screen, pulled onto nearby edges, and moved to
    /// the nearest free spot if it landed on another widget. If the display has no free spot big enough,
    /// the widget stays where it was dropped (kept on screen) rather than jumping somewhere surprising.
    public static func settle(_ frame: CGRect, among others: [CGRect], in visible: CGRect) -> CGRect {
        let snapped = snap(clamp(frame, in: visible), among: others, in: visible)
        guard others.contains(where: { crowds($0, snapped) }) else { return snapped }
        let free = candidates(for: snapped.size, around: others, in: visible, near: snapped)
            .filter { spot in !others.contains { crowds($0, spot) } }
        guard let nearest = free.min(by: { distance($0, snapped) < distance($1, snapped) }) else { return snapped }
        return nearest
    }

    /// Pulls each axis onto the nearest screen edge or neighbouring widget edge within `snapDistance`.
    public static func snap(_ frame: CGRect, among others: [CGRect], in visible: CGRect) -> CGRect {
        var xs: [CGFloat] = [visible.minX, visible.maxX - frame.width]
        var ys: [CGFloat] = [visible.minY, visible.maxY - frame.height]
        for other in others {
            // Lined up with the neighbour's edges, or beside it with the gap between.
            xs += [other.minX, other.maxX - frame.width, other.maxX + gap, other.minX - gap - frame.width]
            ys += [other.minY, other.maxY - frame.height, other.maxY + gap, other.minY - gap - frame.height]
        }
        var result = frame
        if let x = nearest(to: frame.minX, in: xs) { result.origin.x = x }
        if let y = nearest(to: frame.minY, in: ys) { result.origin.y = y }
        return clamp(result, in: visible)
    }

    /// Lays widgets out in columns from the top-right corner of `visible`, each column filled downwards
    /// and the next one to its left. Widgets keep the order they already sit in, reading right to left
    /// and top to bottom. Returns one frame per input frame, in the same order.
    public static func arrange(_ frames: [CGRect], in visible: CGRect) -> [CGRect] {
        // Columns are read by their right edge, rounded so slightly ragged widgets count as one column.
        let order = frames.indices.sorted { a, b in
            let columnA = (frames[a].maxX / 40).rounded(), columnB = (frames[b].maxX / 40).rounded()
            if columnA != columnB { return columnA > columnB }
            if frames[a].maxY != frames[b].maxY { return frames[a].maxY > frames[b].maxY }
            return a < b
        }
        var result = frames
        var right = visible.maxX - margin
        var top = visible.maxY - margin
        var columnWidth: CGFloat = 0
        for index in order {
            let size = frames[index].size
            // Start a new column when this one would run off the bottom, unless the column is empty.
            if columnWidth > 0, top - size.height < visible.minY + margin {
                right -= columnWidth + gap
                top = visible.maxY - margin
                columnWidth = 0
            }
            result[index] = clamp(CGRect(x: right - size.width, y: top - size.height, width: size.width, height: size.height), in: visible)
            top -= size.height + gap
            columnWidth = max(columnWidth, size.width)
        }
        return result
    }

    // MARK: - Helpers

    private static func nearest(to value: CGFloat, in options: [CGFloat]) -> CGFloat? {
        options
            .filter { abs($0 - value) <= snapDistance }
            .min { abs($0 - value) < abs($1 - value) }
    }

    /// Every spot whose left edge and bottom edge each line up with something: the screen's edges, the
    /// dropped position, or a neighbour's edges with or without the gap. Combining edges from different
    /// neighbours finds the gaps between them, not only the sides of one. Kept on screen.
    private static func candidates(for size: CGSize, around others: [CGRect], in visible: CGRect, near frame: CGRect) -> [CGRect] {
        var xs: Set<CGFloat> = [visible.minX, visible.maxX - size.width, frame.minX]
        var ys: Set<CGFloat> = [visible.minY, visible.maxY - size.height, frame.minY]
        for other in others {
            xs.formUnion([other.maxX + gap, other.minX - gap - size.width, other.minX, other.maxX - size.width])
            ys.formUnion([other.maxY + gap, other.minY - gap - size.height, other.minY, other.maxY - size.height])
        }
        var spots: [CGRect] = []
        spots.reserveCapacity(xs.count * ys.count)
        for x in xs where x >= visible.minX && x + size.width <= visible.maxX {
            for y in ys where y >= visible.minY && y + size.height <= visible.maxY {
                spots.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            }
        }
        return spots
    }

    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(a.minX - b.minX, a.minY - b.minY)
    }
}
