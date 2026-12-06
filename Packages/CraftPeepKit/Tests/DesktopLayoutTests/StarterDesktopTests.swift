import Foundation
import Testing
import WidgetRuntime
@testable import DesktopLayout

@Suite struct StarterDesktopTests {
    @Test(arguments: StarterDesktops.all.map(\.name))
    func everyStarterImportsWholeAgainstTheBundledWidgets(name: String) throws {
        let starter = try #require(StarterDesktops.all.first { $0.name == name })
        let plan = try WidgetLayoutFile.plan(importing: starter.layoutData(), definitions: BundledWidgets.all())
        #expect(plan.skipped.isEmpty)
        #expect(plan.instances.count == starter.widgets.count)
        // Nothing the starter sets is dropped by the checks.
        for (instance, widget) in zip(plan.instances, starter.widgets) {
            #expect(instance.settings == widget.settings)
            #expect(instance.size == widget.size)
            #expect(instance.x == nil && instance.y == nil)
        }
    }

    @Test func startersHaveDistinctNames() {
        #expect(Set(StarterDesktops.all.map(\.name)).count == StarterDesktops.all.count)
    }

    @Test(arguments: [
        ("  Work  ", "Work"),
        ("a/b:c", "abc"),
        ("..hidden", "hidden"),
        (String(repeating: "x", count: 80), String(repeating: "x", count: 60))
    ])
    func savedDesktopNamesAreSafeFileNames(input: String, expected: String) {
        #expect(DesktopName.sanitized(input) == expected)
    }

    @Test func aNameWithNothingLeftIsRefused() {
        #expect(DesktopName.sanitized("  / : ") == nil)
    }
}
