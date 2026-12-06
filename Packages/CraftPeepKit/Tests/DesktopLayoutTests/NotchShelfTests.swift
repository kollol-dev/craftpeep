import CoreGraphics
import DesktopLayout
import Testing

@Suite struct NotchShelfTests {
    // A 14-inch MacBook Pro at its default resolution, as macOS reports it.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let left = CGRect(x: 0, y: 950, width: 663, height: 32)
    let right = CGRect(x: 848, y: 950, width: 664, height: 32)

    @Test func theNotchIsTheGapBetweenTheTwoMenuBarAreas() {
        #expect(NotchShelf.notch(left: left, right: right) == CGRect(x: 663, y: 950, width: 185, height: 32))
    }

    @Test func aDisplayWithoutBothAreasHasNoNotch() {
        #expect(NotchShelf.notch(left: nil, right: right) == nil)
        #expect(NotchShelf.notch(left: left, right: nil) == nil)
        #expect(NotchShelf.notch(left: left, right: CGRect(x: 600, y: 950, width: 912, height: 32)) == nil)
    }

    @Test func theShelfHangsFromTheTopCentredOnTheNotch() throws {
        let notch = try #require(NotchShelf.notch(left: left, right: right))
        let sizes = [CGSize(width: 300, height: 190), CGSize(width: 340, height: 400)]
        let shelf = NotchShelf.frame(notch: notch, sizes: sizes, in: screen)
        #expect(shelf.maxY == screen.maxY)
        #expect(abs(shelf.midX - notch.midX) < 0.001)
        #expect(shelf.width == 300 + 340 + NotchShelf.gap + NotchShelf.padding * 2)
        #expect(shelf.height == 32 + 400 + NotchShelf.padding * 2)

        let slots = NotchShelf.slots(for: sizes, in: shelf, notchHeight: notch.height)
        #expect(slots.count == 2)
        #expect(slots.allSatisfy { shelf.contains($0) })
        #expect(slots.allSatisfy { $0.maxY == shelf.maxY - notch.height - NotchShelf.padding })   // all below the notch
        #expect(!slots[0].intersects(slots[1]))
    }

    @Test func anEmptyShelfIsAtLeastAsWideAsTheNotch() throws {
        let notch = try #require(NotchShelf.notch(left: left, right: right))
        #expect(NotchShelf.frame(notch: notch, sizes: [], in: screen).width == notch.width)
    }

    @Test func aShelfTooWideForTheDisplayStaysOnIt() throws {
        let narrow = CGRect(x: 0, y: 0, width: 800, height: 600)
        let notch = CGRect(x: 300, y: 568, width: 200, height: 32)
        let shelf = NotchShelf.frame(notch: notch, sizes: Array(repeating: CGSize(width: 340, height: 400), count: 3), in: narrow)
        #expect(narrow.contains(shelf))
    }

    /// Regression: the shelf closed only on a pointer-exit event, which AppKit does not send for a window
    /// that opens under the pointer, so it could stay open for good.
    @Test func theShelfClosesFromWhereThePointerIsNotFromExitEvents() {
        // Pointer over the shelf or notch: stays open however long.
        #expect(!NotchShelf.shouldClose(openFor: 60, visited: true, outsideFor: 0))
        // Visited, then away: closes after the short delay, not before.
        #expect(!NotchShelf.shouldClose(openFor: 2, visited: true, outsideFor: 0.1))
        #expect(NotchShelf.shouldClose(openFor: 2, visited: true, outsideFor: NotchShelf.leaveDelay))
        // Opened with the pointer elsewhere: waits for it, then gives up.
        #expect(!NotchShelf.shouldClose(openFor: 1, visited: false, outsideFor: 1))
        #expect(NotchShelf.shouldClose(openFor: NotchShelf.unvisitedGrace, visited: false, outsideFor: NotchShelf.unvisitedGrace))
    }
}
