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

    /// The part of a display widgets may use: `visible` less a strip `width` points wide on its right,
    /// kept clear for desktop icons. Finder fills sorted and stacked desktops in columns from the
    /// top-right corner, so a strip on the right is where the icons are. Never narrower than nothing.
    public static func usable(_ visible: CGRect, clearingRight width: CGFloat) -> CGRect {
        let clear = min(max(0, width), visible.width)
        return CGRect(x: visible.minX, y: visible.minY, width: visible.width - clear, height: visible.height)
    }

    /// Lays widgets out in columns from the top-right corner of `area`, each column filled downwards
    /// and the next one to its left. Widgets keep the order they already sit in, reading right to left
    /// and top to bottom. Returns one frame per input frame, in the same order, or nil for a widget that
    /// does not fit; nothing is ever pushed off the area or onto another widget.
    public static func arrange(_ frames: [CGRect], in area: CGRect) -> [CGRect?] {
        let order = readingOrder(frames)
        let placed = fill(order.map { frames[$0].size }, in: area)
        var result = [CGRect?](repeating: nil, count: frames.count)
        for (slot, index) in order.enumerated() { result[index] = placed[slot] }
        return result
    }

    /// One display's share of a tidy-up: the area widgets may use and the widgets now on it.
    public struct TidyDisplay: Equatable, Sendable {
        public var area: CGRect
        public var widgets: [TidyWidget]

        public init(area: CGRect, widgets: [TidyWidget]) {
            self.area = area
            self.widgets = widgets
        }
    }

    public struct TidyWidget: Equatable, Sendable {
        public var frame: CGRect
        /// False for a copy that belongs to its display (a widget shown on every display).
        public var canChangeDisplay: Bool

        public init(frame: CGRect, canChangeDisplay: Bool = true) {
            self.frame = frame
            self.canChangeDisplay = canChangeDisplay
        }
    }

    /// Tidies every display: each one's widgets are arranged in its own area, and widgets that do not fit
    /// move to the free space of the other displays, in display order. Returns, for each display and
    /// widget in the order given, the widget's new frame (possibly on another display) or nil when it
    /// fits nowhere and should stay where it is.
    public static func tidy(_ displays: [TidyDisplay]) -> [[CGRect?]] {
        var result = displays.map { [CGRect?](repeating: nil, count: $0.widgets.count) }
        // What each display holds, in the order it was filled, so more can be added after.
        var queues: [[CGSize]] = []
        var overflow: [(display: Int, widget: Int)] = []
        for (d, display) in displays.enumerated() {
            let frames = display.widgets.map(\.frame)
            let order = readingOrder(frames)
            let placed = fill(order.map { frames[$0].size }, in: display.area)
            var queue: [CGSize] = []
            for (slot, index) in order.enumerated() {
                if let frame = placed[slot] {
                    result[d][index] = frame
                    queue.append(frames[index].size)
                } else {
                    overflow.append((d, index))
                }
            }
            queues.append(queue)
        }
        for (d, index) in overflow {
            let widget = displays[d].widgets[index]
            guard widget.canChangeDisplay else { continue }
            for target in displays.indices where target != d {
                let attempt = fill(queues[target] + [widget.frame.size], in: displays[target].area)
                // The queue was placed in full before, so only the newcomer can fail.
                if let frame = attempt.last ?? nil {
                    result[d][index] = frame
                    queues[target].append(widget.frame.size)
                    break
                }
            }
        }
        return result
    }

    /// Indices of `frames` read right to left by column, then top to bottom. Columns are read by their
    /// right edge, rounded so slightly ragged widgets count as one column.
    private static func readingOrder(_ frames: [CGRect]) -> [Int] {
        frames.indices.sorted { a, b in
            let columnA = (frames[a].maxX / 40).rounded(), columnB = (frames[b].maxX / 40).rounded()
            if columnA != columnB { return columnA > columnB }
            if frames[a].maxY != frames[b].maxY { return frames[a].maxY > frames[b].maxY }
            return a < b
        }
    }

    /// Places sizes in order into columns from the top-right corner of `area`. A size that fits neither
    /// below the last one nor in a new column to the left gets nil and takes no space, so a smaller one
    /// after it can still use the room left.
    private static func fill(_ sizes: [CGSize], in area: CGRect) -> [CGRect?] {
        var right = area.maxX - margin
        var top = area.maxY - margin
        var columnWidth: CGFloat = 0
        // The margin applies at the top, right and bottom; the last column may reach the left edge.
        let bottom = area.minY + margin, left = area.minX
        return sizes.map { size in
            var x = right, y = top, width = columnWidth
            if width > 0, y - size.height < bottom {
                x = right - width - gap
                y = area.maxY - margin
                width = 0
            }
            guard y - size.height >= bottom - 0.5, x - size.width >= left - 0.5 else { return nil }
            right = x
            top = y - size.height - gap
            columnWidth = max(width, size.width)
            return CGRect(x: x - size.width, y: y - size.height, width: size.width, height: size.height)
        }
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
