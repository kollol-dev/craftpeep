import Foundation

/// A value the user chose for one of a widget's settings.
public enum WidgetSettingValue: Sendable, Equatable, Codable {
    case bool(Bool)
    case number(Double)
    case string(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

/// One widget the user has put on the desktop: which widget, how it is set up, and where it sits.
/// The widget's definition is not stored here; it is looked up by `widgetID`.
public struct WidgetInstance: Sendable, Equatable, Identifiable {
    public var id: String
    public var widgetID: String
    public var settings: [String: WidgetSettingValue]
    /// "small", "medium" or "large".
    public var size: String
    /// Bottom-left corner in screen coordinates. Nil until the user has moved it.
    public var x: Double?
    public var y: Double?
    /// How the widget is drawn: "automatic", "light", "dark", "clear" or "tinted".
    public var style: String
    /// The accent colour's name, used for the header and, in the tinted style, the whole background.
    public var tint: String
    /// "one" shows the widget where the user put it; "all" puts a copy on every connected display.
    public var displays: String
    /// Bottom-left corner of each copy when shown on all displays, keyed by the display's identifier.
    public var placements: [String: [Double]]
    /// "desktop" sits just above the desktop icons; "top" floats above other windows and full-screen apps.
    public var layer: String
    /// Only for widgets on top: clicks pass through to the window behind, and the widget fades as the
    /// pointer comes near.
    public var clickThrough: Bool
    /// "left" or "right" when the widget has been flicked off that edge of its display and shows only as
    /// a tab; nil when it is on screen. `x` and `y` keep where it goes back to.
    public var docked: String?
    /// A `WidgetTextScale` raw value: how large the widget's text is drawn.
    public var textSize: String
    /// Also shown as a menu bar item, with the full widget in a popover.
    public var inMenuBar: Bool
    /// Also shown in the shelf that opens from the notch, on displays that have one.
    public var inNotch: Bool
    public var createdAt: Date

    public init(
        id: String, widgetID: String, settings: [String: WidgetSettingValue] = [:], size: String = "medium",
        x: Double? = nil, y: Double? = nil, style: String = "automatic", tint: String = "blue",
        displays: String = "one", placements: [String: [Double]] = [:], layer: String = "desktop",
        clickThrough: Bool = false, docked: String? = nil, textSize: String = WidgetTextScale.standard.rawValue,
        inMenuBar: Bool = false, inNotch: Bool = false, createdAt: Date
    ) {
        self.docked = docked
        self.textSize = textSize
        self.inMenuBar = inMenuBar
        self.inNotch = inNotch
        self.layer = layer
        self.clickThrough = clickThrough
        self.displays = displays
        self.placements = placements
        self.style = style
        self.tint = tint
        self.id = id
        self.widgetID = widgetID
        self.settings = settings
        self.size = size
        self.x = x
        self.y = y
        self.createdAt = createdAt
    }
}

public protocol WidgetInstanceRepository: Sendable {
    /// Oldest first.
    func allInstances() async throws -> [WidgetInstance]
    func save(_ instance: WidgetInstance) async throws
    func delete(instanceID: String) async throws
}

/// How large a widget's text is drawn. Widget sizes stay fixed, so larger text shows less and cuts off
/// with an ellipsis rather than spilling out.
public enum WidgetTextScale: String, CaseIterable, Sendable, Identifiable {
    case small
    case standard = "default"
    case large
    case extraLarge = "extra-large"

    public var id: String { rawValue }

    /// Unknown stored values are drawn at the usual size.
    public init(stored: String) {
        self = WidgetTextScale(rawValue: stored) ?? .standard
    }

    public var scale: Double {
        switch self {
        case .small: 0.88
        case .standard: 1
        case .large: 1.15
        case .extraLarge: 1.3
        }
    }

    public var label: String {
        switch self {
        case .small: "Small"
        case .standard: "Default"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }
}
