import DesktopLayout
import Domain
import Foundation
import Testing

@Suite struct WidgetSurfacesTests {
    private func widget(_ index: Int, menuBar: Bool = false, notch: Bool = false) -> WidgetInstance {
        WidgetInstance(id: "w\(index)", widgetID: "test", inMenuBar: menuBar, inNotch: notch,
                       createdAt: Date(timeIntervalSince1970: Double(index)))
    }

    @Test func widgetsPastTheLimitsAreTurnedOffKeepingTheOldest() {
        // Given out of order, as an import that keeps the current widgets might.
        let widgets = (0..<6).reversed().map { widget($0, menuBar: true, notch: true) }
        let changed = WidgetSurfaces.overLimit(widgets)
        #expect(changed.map(\.id) == ["w3", "w4", "w5"])
        #expect(changed.allSatisfy { !$0.inNotch })
        #expect(changed.map(\.inMenuBar) == [true, false, false])   // four fit in the menu bar
    }

    @Test func nothingChangesWithinTheLimits() {
        let widgets = [widget(0, menuBar: true), widget(1, notch: true), widget(2)]
        #expect(WidgetSurfaces.overLimit(widgets).isEmpty)
    }

    @Test func roomIsCountedPerSurface() {
        let full = (0..<4).map { widget($0, menuBar: true) } + (4..<7).map { widget($0, notch: true) }
        #expect(!WidgetSurfaces.hasRoom(inMenuBar: true, among: full))
        #expect(!WidgetSurfaces.hasRoom(inMenuBar: false, among: full))
        #expect(WidgetSurfaces.hasRoom(inMenuBar: true, among: Array(full.dropFirst())))
    }
}
