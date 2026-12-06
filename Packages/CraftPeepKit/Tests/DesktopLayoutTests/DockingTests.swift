import CoreGraphics
import Testing
@testable import DesktopLayout

private let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
private let size = CGSize(width: 340, height: 400)

private func at(_ x: CGFloat, _ y: CGFloat = 300) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

@Suite struct DockingTests {
    @Test func moreThanHalfPastAnEdgeDocks() {
        #expect(DesktopLayout.dockSide(for: at(-200), velocityX: 0, in: screen) == .left)
        #expect(DesktopLayout.dockSide(for: at(1400), velocityX: 0, in: screen) == .right)
    }

    @Test func lessThanHalfPastAnEdgeDoesNotDock() {
        #expect(DesktopLayout.dockSide(for: at(-100), velocityX: 0, in: screen) == nil)
        #expect(DesktopLayout.dockSide(for: at(1250), velocityX: 0, in: screen) == nil)
    }

    @Test func aFlickTowardsANearEdgeDocks() {
        #expect(DesktopLayout.dockSide(for: at(100), velocityX: -2_000, in: screen) == .left)
        #expect(DesktopLayout.dockSide(for: at(1100), velocityX: 2_000, in: screen) == .right)
    }

    @Test func aSlowMoveOrAFlickFromTheMiddleDoesNotDock() {
        #expect(DesktopLayout.dockSide(for: at(100), velocityX: -900, in: screen) == nil)
        #expect(DesktopLayout.dockSide(for: at(600), velocityX: -2_500, in: screen) == nil)
        // Flicked the other way from the edge it is near.
        #expect(DesktopLayout.dockSide(for: at(100), velocityX: 2_000, in: screen) == nil)
    }

    @Test func anEdgeThatBordersAnotherDisplayNeverDocks() {
        #expect(DesktopLayout.dockSide(for: at(1400), velocityX: 2_000, in: screen, openSides: [.left]) == nil)
        #expect(DesktopLayout.dockSide(for: at(-200), velocityX: 0, in: screen, openSides: [.left]) == .left)
    }

    @Test func theTabSitsOnTheEdgeLevelWithTheWidget() {
        let left = DesktopLayout.tabFrame(for: at(-200, 300), side: .left, in: screen)
        #expect(left.minX == 0 && left.midY == 500)
        let right = DesktopLayout.tabFrame(for: at(1400, 300), side: .right, in: screen)
        #expect(right.maxX == screen.maxX && right.midY == 500)
    }

    @Test func theTabStaysOnScreenForAWidgetNearTheTopOrBottom() {
        let high = DesktopLayout.tabFrame(for: at(-200, 800), side: .left, in: screen)
        #expect(screen.contains(high))
        let low = DesktopLayout.tabFrame(for: at(-200, -390), side: .left, in: screen)
        #expect(screen.contains(low))
    }

    @Test func aWidgetSlidesFullyOffAndComesBackFullyOn() {
        let off = DesktopLayout.offscreenFrame(for: at(-200), side: .left, in: screen)
        #expect(off.maxX < screen.minX)
        let home = DesktopLayout.homeFrame(for: at(-200, 300), in: screen)
        #expect(screen.contains(home) && home.minX == 0 && home.minY == 300)
    }
}
