import Domain
import Foundation

/// Desktops that come with CraftPeep, so one click gives a whole new set of widgets. They name bundled
/// widgets only and carry no positions: the app arranges them on the main display when switched to.
public enum StarterDesktops {
    public struct Starter: Sendable {
        public let name: String
        public let summary: String
        let widgets: [WidgetLayoutFile.Widget]

        /// The starter as a layout file, imported through the same checks as any other.
        public func layoutData() throws -> Data {
            try JSONEncoder().encode(WidgetLayoutFile(format: WidgetLayoutFile.formatName,
                                                      version: WidgetLayoutFile.currentVersion, widgets: widgets))
        }
    }

    public static let all: [Starter] = [
        Starter(name: "Morning Brief", summary: "The top story, the news, developing topics and what you saved.", widgets: [
            widget("com.craftpeep.top-story", size: "large"),
            widget("com.craftpeep.news-list", settings: ["view": .string("overview")]),
            widget("com.craftpeep.developing-topics"),
            widget("com.craftpeep.read-later", size: "small")
        ]),
        Starter(name: "Developer", summary: "Rising repositories, developer news, new AI models and CraftPeep's own memory.", widgets: [
            widget("com.craftpeep.repository-list"),
            widget("com.craftpeep.news-list", settings: ["view": .string("folder:Developer")]),
            widget("com.craftpeep.new-models"),
            widget("com.craftpeep.app-usage", size: "small")
        ]),
        Starter(name: "Minimal", summary: "Just the top story and a short list of news.", widgets: [
            widget("com.craftpeep.top-story", size: "small"),
            widget("com.craftpeep.news-list", size: "small", settings: ["view": .string("overview")])
        ])
    ]

    private static func widget(_ id: String, size: String = "medium",
                               settings: [String: WidgetSettingValue] = [:]) -> WidgetLayoutFile.Widget {
        WidgetLayoutFile.Widget(widget: id, settings: settings, size: size, style: "automatic", tint: "blue",
                                displays: "one", x: nil, y: nil, placements: [:], layer: "desktop",
                                clickThrough: false, docked: nil, textSize: nil, inMenuBar: nil, inNotch: nil)
    }
}

/// Names for desktops the user saves, used as file names.
public enum DesktopName {
    /// Trims, drops characters that cannot be in a file name, and limits the length. Nil when nothing is left.
    public static func sanitized(_ name: String) -> String? {
        let cleaned = name
            .components(separatedBy: CharacterSet(charactersIn: "/:\\\0").union(.controlCharacters))
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let limited = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespaces)
        return limited.isEmpty ? nil : limited
    }
}
