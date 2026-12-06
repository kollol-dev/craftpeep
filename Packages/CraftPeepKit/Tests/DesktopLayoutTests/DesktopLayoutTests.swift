import CoreGraphics
import Testing
@testable import DesktopLayout

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
private let medium = CGSize(width: 340, height: 400)
private let small = CGSize(width: 300, height: 190)

private func rect(_ x: CGFloat, _ y: CGFloat, _ size: CGSize = medium) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: size)
}

@Suite struct SettleTests {
    @Test func aWidgetFarFromAnythingStaysWhereItWasDropped() {
        let dropped = rect(500, 200)
        #expect(DesktopLayout.settle(dropped, among: [], in: screen) == dropped)
    }

    @Test func aWidgetDroppedPartlyOffScreenIsPulledBackOn() {
        let settled = DesktopLayout.settle(rect(1300, -50), among: [], in: screen)
        #expect(screen.contains(settled))
        #expect(settled.origin == CGPoint(x: 1100, y: 0))
    }

    @Test func anEdgeWithinSnapDistanceIsJoined() {
        // 8 pt from the right edge and 5 pt from the top: both pulled flush.
        let settled = DesktopLayout.settle(rect(1092, 470), among: [], in: screen)
        #expect(settled.origin == CGPoint(x: 1100, y: 475))
    }

    @Test func aWidgetDroppedBesideAnotherKeepsTheGapAndLinesUp() {
        let neighbour = rect(1076, 451)
        // Dropped 7 pt too close on the left and 6 pt lower than the neighbour's top.
        let settled = DesktopLayout.settle(rect(729, 445), among: [neighbour], in: screen)
        #expect(settled.origin == CGPoint(x: neighbour.minX - DesktopLayout.gap - medium.width, y: neighbour.minY))
        #expect(!DesktopLayout.crowds(settled, neighbour))
    }

    @Test func aWidgetDroppedOnAnotherMovesToTheNearestFreeSpot() {
        let neighbour = rect(600, 300)
        let dropped = rect(640, 320)
        let settled = DesktopLayout.settle(dropped, among: [neighbour], in: screen)
        #expect(!DesktopLayout.crowds(settled, neighbour))
        #expect(screen.contains(settled))
        // The nearest free side is the right, 352 pt along, not above or below (412 pt).
        #expect(settled.minX == neighbour.maxX + DesktopLayout.gap)
    }

    @Test func noWidgetOverlapsAnotherAfterManyDrops() {
        // Eight small widgets all dropped near the same spot, with room on screen for every one.
        var placed: [CGRect] = []
        for index in 0..<8 {
            let dropped = rect(500 + CGFloat(index * 9), 300 + CGFloat(index * 7), small)
            placed.append(DesktopLayout.settle(dropped, among: placed, in: screen))
        }
        for (i, a) in placed.enumerated() {
            #expect(screen.contains(a))
            for b in placed[(i + 1)...] { #expect(!DesktopLayout.crowds(a, b)) }
        }
    }

    @Test func aFullScreenLeavesTheWidgetWhereItWasDropped() {
        let filling = rect(0, 0, screen.size)
        let dropped = rect(200, 200)
        #expect(DesktopLayout.settle(dropped, among: [filling], in: screen) == dropped)
    }
}

@Suite struct ArrangeTests {
    @Test func widgetsFillColumnsFromTheTopRight() {
        let frames = [rect(100, 100), rect(400, 50, small), rect(900, 400)]
        let arranged = DesktopLayout.arrange(frames, in: screen).map { $0! }
        let right = screen.maxX - DesktopLayout.margin, top = screen.maxY - DesktopLayout.margin
        // The rightmost widget goes first, at the top-right corner.
        #expect(arranged[2] == CGRect(x: right - medium.width, y: top - medium.height, width: medium.width, height: medium.height))
        // The next fits below it in the same column, the gap apart.
        #expect(arranged[1].maxY == arranged[2].minY - DesktopLayout.gap)
        #expect(arranged[1].maxX == right)
        // The third would run off the bottom, so it starts a new column to the left.
        #expect(arranged[0].maxX == right - medium.width - DesktopLayout.gap)
        #expect(arranged[0].maxY == top)
    }

    @Test func arrangedWidgetsNeverCrowdAndStayOnScreen() {
        let frames = (0..<9).map { rect(CGFloat($0 * 37), CGFloat($0 * 53), $0.isMultiple(of: 3) ? small : medium) }
        let arranged = DesktopLayout.arrange(frames, in: screen).compactMap { $0 }
        #expect(arranged.count == frames.count)
        for (i, a) in arranged.enumerated() {
            #expect(screen.contains(a))
            for b in arranged[(i + 1)...] { #expect(!DesktopLayout.crowds(a, b)) }
        }
    }

    @Test func arrangingTwiceChangesNothing() {
        let frames = (0..<5).map { rect(CGFloat($0 * 210), CGFloat(500 - $0 * 90)) }
        let once = DesktopLayout.arrange(frames, in: screen).compactMap { $0 }
        #expect(once.count == frames.count)
        #expect(DesktopLayout.arrange(once, in: screen) == once)
    }

    @Test func aSecondDisplayUsesItsOwnCorner() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1055)
        let arranged = DesktopLayout.arrange([rect(1600, 0)], in: second)
        #expect(arranged[0]?.maxX == second.maxX - DesktopLayout.margin)
        #expect(arranged[0]?.maxY == second.maxY - DesktopLayout.margin)
    }

    @Test func widgetsThatDoNotFitAreReportedNotPushedOff() {
        // Two medium widgets fit in a column, and the area has room for only one column.
        let area = CGRect(x: 0, y: 0, width: 400, height: 900)
        let frames = (0..<6).map { rect(CGFloat($0 * 10), 0) }
        let arranged = DesktopLayout.arrange(frames, in: area)
        let placed = arranged.compactMap { $0 }
        #expect(placed.count == 2)
        #expect(arranged.filter { $0 == nil }.count == 4)
        for (i, a) in placed.enumerated() {
            #expect(area.contains(a))
            for b in placed[(i + 1)...] { #expect(!DesktopLayout.crowds(a, b)) }
        }
    }

    @Test func aSmallerWidgetStillUsesRoomLeftByOneThatDidNotFit() {
        // A medium widget fills the only column's top; another medium cannot fit below or beside it,
        // but a small one fits below.
        let area = CGRect(x: 0, y: 0, width: 400, height: 700)
        let arranged = DesktopLayout.arrange([rect(0, 600), rect(0, 300), rect(0, 0, small)], in: area)
        #expect(arranged[0] != nil)
        #expect(arranged[1] == nil)
        #expect(arranged[2] != nil)
    }
}

@Suite struct IconClearanceTests {
    @Test func theUsableAreaLeavesTheRightStripClear() {
        let usable = DesktopLayout.usable(screen, clearingRight: 120)
        #expect(usable == CGRect(x: 0, y: 0, width: 1320, height: 875))
        let arranged = DesktopLayout.arrange([rect(1000, 400)], in: usable)
        #expect(arranged[0]?.maxX == screen.maxX - 120 - DesktopLayout.margin)
    }

    @Test func clearanceIsBoundedByTheDisplay() {
        #expect(DesktopLayout.usable(screen, clearingRight: -40) == screen)
        #expect(DesktopLayout.usable(screen, clearingRight: 5000).width == 0)
        #expect(DesktopLayout.arrange([rect(0, 0)], in: DesktopLayout.usable(screen, clearingRight: 5000)) == [nil])
    }
}

@Suite struct TidyTests {
    /// One column of two medium widgets.
    private let main = CGRect(x: 0, y: 0, width: 400, height: 900)
    private let second = CGRect(x: 400, y: 0, width: 1920, height: 1055)

    @Test func widgetsThatDoNotFitMoveToAnotherDisplay() {
        let widgets = (0..<4).map { DesktopLayout.TidyWidget(frame: rect(CGFloat($0 * 10), 0)) }
        let result = DesktopLayout.tidy([.init(area: main, widgets: widgets), .init(area: second, widgets: [])])
        let frames = result[0].compactMap { $0 }
        #expect(frames.count == 4)
        #expect(frames.filter { main.contains($0) }.count == 2)
        #expect(frames.filter { second.contains($0) }.count == 2)
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] { #expect(!DesktopLayout.crowds(a, b)) }
        }
    }

    @Test func movedWidgetsGoAfterTheOtherDisplaysOwnWidgets() throws {
        let resident = DesktopLayout.TidyWidget(frame: rect(2400, 500))
        let widgets = (0..<3).map { DesktopLayout.TidyWidget(frame: rect(CGFloat($0 * 10), 0)) }
        let result = DesktopLayout.tidy([.init(area: main, widgets: widgets), .init(area: second, widgets: [resident])])
        // The second display's own widget keeps the top-right corner.
        #expect(result[1][0]?.maxX == second.maxX - DesktopLayout.margin)
        #expect(result[1][0]?.maxY == second.maxY - DesktopLayout.margin)
        let moved = result[0].compactMap { $0 }.filter { second.contains($0) }
        try #require(moved.count == 1)
        let residentFrame = try #require(result[1][0])
        #expect(!DesktopLayout.crowds(moved[0], residentFrame))
    }

    @Test func copiesThatBelongToTheirDisplayStayAndFittingNowhereIsNil() {
        let widgets = (0..<3).map { DesktopLayout.TidyWidget(frame: rect(CGFloat($0 * 10), 0), canChangeDisplay: $0 != 2) }
        // Only one display: what does not fit is nil.
        let alone = DesktopLayout.tidy([.init(area: main, widgets: widgets)])
        #expect(alone[0].filter { $0 == nil }.count == 1)
        // A copy for this display does not move even when another display has room.
        let copies = (0..<3).map { DesktopLayout.TidyWidget(frame: rect(CGFloat($0 * 10), 0), canChangeDisplay: false) }
        let both = DesktopLayout.tidy([.init(area: main, widgets: copies), .init(area: second, widgets: [])])
        #expect(both[0].filter { $0 == nil }.count == 1)
    }
}
