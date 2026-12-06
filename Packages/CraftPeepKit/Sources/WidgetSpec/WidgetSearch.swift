import Foundation

/// Finds widgets by words, on this Mac, over bundled and user widgets alike (ADR-015, part 3). Every word
/// typed must match the start of a word in the widget's name, description, setting labels or the kind of
/// data it reads; names count most. There is no online catalogue.
public enum WidgetSearch {
    public static func rank(_ query: String, in definitions: [WidgetDefinition]) -> [WidgetDefinition] {
        let terms = words(query)
        guard !terms.isEmpty else { return definitions }
        let scored = definitions.enumerated().compactMap { index, definition -> (Int, Int, WidgetDefinition)? in
            score(terms, definition).map { ($0, index, definition) }
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map(\.2)
    }

    /// The widget's score, or nil when some word matches nothing.
    static func score(_ terms: [String], _ definition: WidgetDefinition) -> Int? {
        let fields: [(words: [String], weight: Int)] = [
            (words(definition.name), 8),
            (words(definition.description ?? ""), 3),
            (words((definition.settings ?? []).map(\.label).joined(separator: " ")), 2),
            (words(dataWords(definition)), 2),
        ]
        var total = 0
        for term in terms {
            var best = 0
            for field in fields {
                if field.words.contains(term) { best = max(best, field.weight * 2) }
                else if field.words.contains(where: { $0.hasPrefix(term) }) { best = max(best, field.weight) }
            }
            guard best > 0 else { return nil }
            total += best
        }
        if words(definition.name).starts(with: terms) { total += 5 }
        return total
    }

    /// What the widget reads, in words someone might search for.
    static func dataWords(_ definition: WidgetDefinition) -> String {
        (definition.data ?? [:]).values.map { source -> String in
            switch source.type {
            case .query:
                switch source.from {
                case "stories": "stories news headlines articles"
                case "repositories": "repositories github code projects"
                case "topics": "topics trends developing"
                case "usage": "usage memory storage"
                default: ""
                }
            case .time: "time clock date"
            case .system: "system " + (source.kind ?? "")
            case .rss: "feed rss"
            case .ai: "ai"
            case .http, .static: ""
            }
        }.joined(separator: " ")
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }
}
