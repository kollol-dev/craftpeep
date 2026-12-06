import Domain
import Foundation
import WidgetSpec

/// A saved desktop: every widget's settings, size, look and position, in a file the user can keep or
/// move to another Mac. Secrets are never written. A file being imported is untrusted: it is size-capped,
/// checked against the widgets this version ships, and anything unknown or out of range is dropped.
public struct WidgetLayoutFile: Codable, Sendable, Equatable {
    public static let fileExtension = "craftpeeplayout"
    public static let formatName = "craftpeep-widget-layout"
    public static let currentVersion = 1
    public static let maximumBytes = 1_000_000
    public static let maximumWidgets = 50
    static let maximumStringLength = 1_000
    static let maximumPlacements = 16

    public var format: String
    public var version: Int
    public var widgets: [Widget]

    public struct Widget: Codable, Sendable, Equatable {
        public var widget: String
        public var settings: [String: WidgetSettingValue]
        public var size: String
        public var style: String
        public var tint: String
        public var displays: String
        public var x: Double?
        public var y: Double?
        public var placements: [String: [Double]]
        public var layer: String
        public var clickThrough: Bool
        /// Absent in files from 0.4.0.
        public var docked: String?
        /// Absent in files from 0.5.0 and earlier.
        public var textSize: String?
        /// Absent in files from 0.5.1 and earlier.
        public var inMenuBar: Bool?
        public var inNotch: Bool?
    }

    /// Writes the widgets on the desktop, dropping any setting their definition marks as secret.
    public static func export(_ instances: [WidgetInstance], definitions: [WidgetDefinition]) throws -> Data {
        let widgets = instances.map { instance in
            let secrets = Set(definitions.first { $0.id == instance.widgetID }?.settings?.filter { $0.type == .secret }.map(\.key) ?? [])
            return Widget(
                widget: instance.widgetID,
                settings: instance.settings.filter { !secrets.contains($0.key) },
                size: instance.size, style: instance.style, tint: instance.tint, displays: instance.displays,
                x: instance.x, y: instance.y, placements: instance.placements,
                layer: instance.layer, clickThrough: instance.clickThrough, docked: instance.docked,
                textSize: instance.textSize, inMenuBar: instance.inMenuBar, inNotch: instance.inNotch
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(WidgetLayoutFile(format: formatName, version: currentVersion, widgets: widgets))
    }

    /// What importing a file would add, after checking it. Nothing is changed until the caller saves these.
    public struct ImportPlan: Sendable, Equatable {
        public var instances: [WidgetInstance]
        /// Widgets in the file that this version does not ship, by the id the file gives.
        public var skipped: [String]
    }

    public enum ImportError: Error, Equatable, Sendable {
        case tooLarge
        case notALayout
        case newerVersion(Int)
        case tooManyWidgets(Int)
        case nothingToImport

        public var message: String {
            switch self {
            case .tooLarge: "The file is larger than a widget layout can be (1 MB)."
            case .notALayout: "The file is not a CraftPeep widget layout, or it is damaged."
            case .newerVersion: "The layout was saved by a newer version of CraftPeep. Update CraftPeep to open it."
            case .tooManyWidgets(let count): "The layout has \(count) widgets; CraftPeep opens at most \(WidgetLayoutFile.maximumWidgets)."
            case .nothingToImport: "None of the widgets in the layout are available in this version of CraftPeep."
            }
        }
    }

    public static func plan(importing data: Data, definitions: [WidgetDefinition], now: Date = Date(),
                            makeID: () -> String = { UUID().uuidString }) throws(ImportError) -> ImportPlan {
        guard data.count <= maximumBytes else { throw .tooLarge }
        guard let file = try? JSONDecoder().decode(WidgetLayoutFile.self, from: data),
              file.format == formatName else { throw .notALayout }
        guard file.version <= currentVersion else { throw .newerVersion(file.version) }
        guard file.widgets.count <= maximumWidgets else { throw .tooManyWidgets(file.widgets.count) }

        var instances: [WidgetInstance] = []
        var skipped: [String] = []
        for (index, widget) in file.widgets.enumerated() {
            guard let definition = definitions.first(where: { $0.id == widget.widget }) else {
                skipped.append(String(widget.widget.prefix(80)))
                continue
            }
            let sizes = definition.sizes ?? [.small, .medium, .large]
            let layer = widget.layer == "top" ? "top" : "desktop"
            instances.append(WidgetInstance(
                id: makeID(), widgetID: definition.id,
                settings: checkedSettings(widget.settings, against: definition.settings ?? []),
                size: sizes.contains { $0.rawValue == widget.size } ? widget.size : (sizes.contains(.medium) ? "medium" : sizes[0].rawValue),
                x: coordinate(widget.x), y: coordinate(widget.y),
                // Unknown looks fall back to the defaults when drawn; only their length is limited here.
                style: String(widget.style.prefix(32)), tint: String(widget.tint.prefix(32)),
                displays: widget.displays == "all" ? "all" : "one",
                placements: checkedPlacements(widget.placements),
                layer: layer, clickThrough: layer == "top" && widget.clickThrough,
                docked: ["left", "right"].contains(widget.docked ?? "") ? widget.docked : nil,
                textSize: WidgetTextScale(stored: widget.textSize ?? "").rawValue,
                inMenuBar: widget.inMenuBar ?? false, inNotch: widget.inNotch ?? false,
                // Kept in the file's order, oldest first, as the desktop lists them.
                createdAt: now.addingTimeInterval(Double(index))
            ))
        }
        guard !instances.isEmpty else { throw .nothingToImport }
        return ImportPlan(instances: instances, skipped: skipped)
    }

    /// Keeps only settings the widget declares, of the declared type, never secrets; numbers are kept
    /// within the declared range and strings are cut to a sane length.
    static func checkedSettings(_ settings: [String: WidgetSettingValue], against declared: [WidgetSetting]) -> [String: WidgetSettingValue] {
        var result: [String: WidgetSettingValue] = [:]
        for setting in declared {
            guard let value = settings[setting.key] else { continue }
            switch (setting.type, value) {
            case (.boolean, .bool):
                result[setting.key] = value
            case (.number, .number(let number)) where number.isFinite:
                result[setting.key] = .number(min(max(number, setting.min ?? -.greatestFiniteMagnitude), setting.max ?? .greatestFiniteMagnitude))
            case (.string, .string(let text)), (.select, .string(let text)):
                result[setting.key] = .string(String(text.prefix(maximumStringLength)))
            case (.select, .number(let number)) where number.isFinite:
                result[setting.key] = value
            default:
                // Wrong type, a secret, or a kind of setting the desktop does not store.
                continue
            }
        }
        return result
    }

    static func coordinate(_ value: Double?) -> Double? {
        guard let value, value.isFinite, abs(value) < 100_000 else { return nil }
        return value
    }

    static func checkedPlacements(_ placements: [String: [Double]]) -> [String: [Double]] {
        var result: [String: [Double]] = [:]
        for (display, point) in placements.sorted(by: { $0.key < $1.key }).prefix(maximumPlacements) {
            guard display.count <= 64, point.count == 2, let x = coordinate(point[0]), let y = coordinate(point[1]) else { continue }
            result[display] = [x, y]
        }
        return result
    }
}
