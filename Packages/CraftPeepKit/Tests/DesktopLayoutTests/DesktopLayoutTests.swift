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
        let arranged = DesktopLayout.arrange(frames, in: screen)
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
        let arranged = DesktopLayout.arrange(frames, in: screen)
        for (i, a) in arranged.enumerated() {
            #expect(screen.contains(a))
            for b in arranged[(i + 1)...] { #expect(!DesktopLayout.crowds(a, b)) }
        }
    }

    @Test func arrangingTwiceChangesNothing() {
        let frames = (0..<5).map { rect(CGFloat($0 * 210), CGFloat(500 - $0 * 90)) }
        let once = DesktopLayout.arrange(frames, in: screen)
        #expect(DesktopLayout.arrange(once, in: screen) == once)
    }

    @Test func aSecondDisplayUsesItsOwnCorner() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1055)
        let arranged = DesktopLayout.arrange([rect(1600, 0)], in: second)
        #expect(arranged[0].maxX == second.maxX - DesktopLayout.margin)
        #expect(arranged[0].maxY == second.maxY - DesktopLayout.margin)
    }
}
