import Domain
import Foundation
import Testing
import WidgetSpec
@testable import DesktopLayout

/// A synthetic widget with one setting of each kind the desktop stores, plus a secret.
private let gauge: WidgetDefinition = {
    let json = """
    {
      "spec": "0.2", "id": "test.gauge", "name": "Gauge", "version": "1.0.0", "sizes": ["small", "large"],
      "settings": [
        { "key": "title", "type": "string", "label": "Title" },
        { "key": "count", "type": "number", "label": "Count", "min": 1, "max": 10 },
        { "key": "compact", "type": "boolean", "label": "Compact" },
        { "key": "mode", "type": "select", "label": "Mode", "options": [{ "value": "a", "label": "A" }] },
        { "key": "token", "type": "secret", "label": "Token" }
      ],
      "view": { "default": { "type": "text", "text": "x" } }
    }
    """
    return try! JSONDecoder().decode(WidgetDefinition.self, from: Data(json.utf8))
}()

private let now = Date(timeIntervalSince1970: 1_794_310_000)

private func ids() -> () -> String {
    var next = 0
    return { next += 1; return "id-\(next)" }
}

private func layout(_ widgets: String, version: Int = 1, format: String = WidgetLayoutFile.formatName) -> Data {
    Data(#"{ "format": "\#(format)", "version": \#(version), "widgets": [\#(widgets)] }"#.utf8)
}

private func widget(_ id: String = "test.gauge", settings: String = "{}", size: String = "small", extra: String = "") -> String {
    #"{ "widget": "\#(id)", "settings": \#(settings), "size": "\#(size)", "style": "glass", "tint": "teal", "displays": "one", "placements": {}, "layer": "desktop", "clickThrough": false \#(extra) }"#
}

@Suite struct WidgetLayoutFileTests {
    @Test func exportThenImportReproducesTheDesktop() throws {
        let original = [
            WidgetInstance(id: "a", widgetID: "test.gauge", settings: ["title": .string("Mine"), "count": .number(3)], size: "large",
                           x: 120, y: 340.5, style: "tinted", tint: "orange", displays: "all",
                           placements: ["DISPLAY-1": [10, 20]], layer: "top", clickThrough: true, docked: "left",
                           textSize: "large", inMenuBar: true, inNotch: true, createdAt: now),
            WidgetInstance(id: "b", widgetID: "test.gauge", size: "small", createdAt: now)
        ]
        let data = try WidgetLayoutFile.export(original, definitions: [gauge])
        let plan = try WidgetLayoutFile.plan(importing: data, definitions: [gauge], now: now, makeID: ids())

        #expect(plan.skipped.isEmpty)
        #expect(plan.instances.count == 2)
        for (imported, source) in zip(plan.instances, original) {
            var expected = source
            expected.id = imported.id
            expected.createdAt = imported.createdAt
            #expect(imported == expected)
        }
        // New identities, in the file's order.
        #expect(plan.instances.map(\.id) == ["id-1", "id-2"])
        #expect(plan.instances[0].createdAt < plan.instances[1].createdAt)
    }

    @Test func secretsAreNeverWrittenOrRead() throws {
        let instance = WidgetInstance(id: "a", widgetID: "test.gauge", settings: ["token": .string("sk-not-a-real-key"), "title": .string("T")], createdAt: now)
        let data = try WidgetLayoutFile.export([instance], definitions: [gauge])
        #expect(!String(decoding: data, as: UTF8.self).contains("sk-not-a-real-key"))

        let crafted = layout(widget(settings: #"{ "token": "planted", "title": "T" }"#))
        let plan = try WidgetLayoutFile.plan(importing: crafted, definitions: [gauge], makeID: ids())
        #expect(plan.instances[0].settings == ["title": .string("T")])
    }

    @Test func settingsAreCheckedAgainstTheWidget() throws {
        let long = String(repeating: "x", count: 5_000)
        let settings = #"{ "title": "\#(long)", "count": 999, "compact": "yes", "mode": "a", "unknown": true }"#
        let plan = try WidgetLayoutFile.plan(importing: layout(widget(settings: settings)), definitions: [gauge], makeID: ids())
        let checked = plan.instances[0].settings
        #expect(checked["title"] == .string(String(repeating: "x", count: 1_000)))
        #expect(checked["count"] == .number(10))      // kept within the declared maximum
        #expect(checked["compact"] == nil)            // wrong type
        #expect(checked["mode"] == .string("a"))
        #expect(checked["unknown"] == nil)            // not declared
    }

    @Test func positionsAndChoicesOutOfRangeFallBack() throws {
        let extra = #", "x": 1e300, "y": -40, "displays": "everywhere", "layer": "sky", "clickThrough": true, "docked": "up", "placements": { "A": [1, 2], "B": [1], "C": [1e9, 0] }"#
        let raw = #"{ "widget": "test.gauge", "settings": {}, "size": "medium", "style": "glass", "tint": "teal" \#(extra) }"#
        let plan = try WidgetLayoutFile.plan(importing: layout(raw), definitions: [gauge], makeID: ids())
        let widget = plan.instances[0]
        #expect(widget.size == "small")               // gauge has no medium size
        #expect(widget.x == nil && widget.y == -40)
        #expect(widget.displays == "one")
        #expect(widget.layer == "desktop" && !widget.clickThrough)   // click-through only on top
        #expect(widget.placements == ["A": [1, 2]])
        #expect(widget.docked == nil)
        #expect(widget.textSize == "default")         // absent, as in files from 0.5.0
        #expect(!widget.inMenuBar && !widget.inNotch)  // absent, as in files from 0.5.1
    }

    @Test func anUnknownTextSizeIsDrawnAtTheUsualSize() throws {
        let plan = try WidgetLayoutFile.plan(importing: layout(widget(extra: #", "textSize": "enormous""#)), definitions: [gauge], makeID: ids())
        #expect(plan.instances[0].textSize == "default")
        #expect(WidgetTextScale(stored: "enormous") == .standard)
        #expect(WidgetTextScale(stored: "extra-large").scale > 1)
    }

    @Test func unknownWidgetsAreSkippedAndNamed() throws {
        let plan = try WidgetLayoutFile.plan(importing: layout(widget() + "," + widget("com.example.weather")), definitions: [gauge], makeID: ids())
        #expect(plan.instances.count == 1)
        #expect(plan.skipped == ["com.example.weather"])
    }

    @Test(arguments: [
        (layout(widget(), format: "something-else"), WidgetLayoutFile.ImportError.notALayout),
        (Data("not json".utf8), .notALayout),
        (Data(#"{ "format": "craftpeep-widget-layout", "version": 1, "widgets": [ { "widget": 3 } ] }"#.utf8), .notALayout),
        (layout(widget(), version: 2), .newerVersion(2)),
        (layout(Array(repeating: widget(), count: 51).joined(separator: ",")), .tooManyWidgets(51)),
        (layout(widget("com.example.weather")), .nothingToImport),
        (layout(""), .nothingToImport),
        (Data(count: WidgetLayoutFile.maximumBytes + 1), .tooLarge)
    ])
    func badFilesAreRefusedWithAReason(data: Data, error: WidgetLayoutFile.ImportError) {
        #expect(throws: error) { try WidgetLayoutFile.plan(importing: data, definitions: [gauge]) }
        #expect(!error.message.isEmpty)
    }
}
