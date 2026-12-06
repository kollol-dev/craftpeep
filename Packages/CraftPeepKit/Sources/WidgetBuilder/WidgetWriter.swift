import AI
import Domain
import Foundation
import WidgetSpec

/// A widget file a model wrote, checked and ready to preview. Nothing is saved until the user accepts.
public struct WrittenWidget: Sendable, Equatable {
    public var definition: WidgetDefinition
    /// The file as it will be stored: the model's file with the id, spec and version set by the app.
    public var file: String
    public var explanation: String
    public var unmet: String?
}

/// Writes a new widget file from a description (ADR-015, part 2). The model writes JSON in the existing
/// widget spec, as a string in a fixed schema; the app sets the id, spec and version, then checks it with
/// the spec's loader and the stricter user widget policy. Model output is never run: a widget file is data
/// the existing renderer draws from the store.
public struct WidgetWriter: Sendable {
    static let system = """
        You write desktop widgets for the CraftPeep app, as JSON files in its widget format.

        The user message is a JSON document. "request" is what the person asked for, in their own words. \
        "examples" are complete widget files that ship with the app: follow their structure exactly. \
        "current", when present, is a widget file the person already has and wants changed: keep \
        everything the request does not ask to change. "problem_with_your_last_answer", when present, \
        lists what was wrong with your previous file.

        The format, briefly:
        - Top level: "name", "description", "symbol" (an SF Symbol name), "sizes", optional "settings", \
        "data", "view" (with a "default" entry and optional "small", "medium", "large"), optional "glance".
        - Data sources may only be {"type":"query"} over "from": stories, repositories, topics or usage \
        (with optional "where" {"view", "subject", "kinds", "sinceHours", "entities", "saved", "language"}, \
        "sort": rank or latest, "limit" 1 to 50), or {"type":"time"}. No other source types.
        - Story rows have: headline, url, discussionURL, source, sources, sourceCount, kind, kindSymbol, \
        support, publishedAt, points, comments, isRead, isSaved, excerpt, image, imageIsWide, cover, monogram, \
        sourceColor. Repository rows: fullName, owner, name, description, url, language, stars, starsPerDay, \
        growth, isMeasured, monogram, sourceColor. Topic rows: label, stories, sources, surge, monogram. Usage: \
        memoryText, picturesInMemoryText, pictureCacheText, pictureCachePercent, databaseText, memoryHistory, \
        historyText.
        - Components: vstack, hstack, zstack, spacer, divider, text, number, image, icon, progress, chart, \
        list, badge, button, with the properties the examples use. Text goes in {{ }} expressions, which \
        support fields, arithmetic, comparisons, a ? b : c, and the functions format, round, floor, ceil, \
        clamp, min, max, sum, avg, count, join, map, filter, first, last, upper, lower, default, ago.
        - A picture's "url" and an openURL action's "value" must be a single stored field, such as \
        "{{ s.image }}" or "{{ s.url }}": no text, joining or settings in them. No "clear" actions.
        - Keep it small: at most a few hundred components across all views.

        Return:
        - "widget_file": the complete widget file as a JSON string. Leave out "id", "spec", "version" and \
        "permissions"; the app sets them.
        - "explanation": one plain sentence saying what the widget shows.
        - "unmet": if part of the request cannot be done from what the store holds, one sentence saying what, \
        otherwise null. Never pretend: there is no weather, stock price, calendar or arbitrary web data.

        British English in any text shown to the person.
        """

    static let schema: JSON = .object([
        "type": .string("object"),
        "properties": .object([
            "widget_file": .object(["type": .string("string")]),
            "explanation": .object(["type": .string("string")]),
            "unmet": .object(["anyOf": .array([.object(["type": .string("string")]), .object(["type": .string("null")])])]),
        ]),
        "required": .array(["widget_file", "explanation", "unmet"].map(JSON.string)),
        "additionalProperties": .bool(false),
    ])

    private let gateway: AIGateway
    private let makeSuffix: @Sendable () -> String

    public init(gateway: AIGateway, makeSuffix: @escaping @Sendable () -> String = { String(UUID().uuidString.prefix(6)).lowercased() }) {
        self.gateway = gateway
        self.makeSuffix = makeSuffix
    }

    /// `current` is the user widget being changed, which keeps its id and gets a new version.
    public func write(request: String, examples: [WidgetDefinition], current: WidgetDefinition? = nil) async throws -> WrittenWidget {
        let trimmed = String(request.trimmingCharacters(in: .whitespacesAndNewlines).prefix(800))
        guard !trimmed.isEmpty else { throw ProviderError.invalidResponse("describe the widget first") }
        var correction: String?
        for attempt in 0..<2 {
            let response = try await gateway.complete(AIRequest(
                feature: .widgetWriter, system: Self.system,
                user: Self.document(request: trimmed, examples: examples, current: current, correction: correction),
                schema: Self.schema, maxOutputTokens: 16_000, effort: .medium
            ))
            guard let json = JSON.firstObject(in: response.text) else { throw ProviderError.invalidResponse("reply was not JSON") }
            switch Self.check(json, current: current, suffix: makeSuffix()) {
            case .success(let written): return written
            case .failure(let problem):
                if attempt == 1 { throw ProviderError.invalidResponse(problem.message) }
                correction = problem.message
            }
        }
        throw ProviderError.invalidResponse("no usable answer")
    }

    struct Problem: Error, Equatable {
        let message: String
    }

    static func document(request: String, examples: [WidgetDefinition], current: WidgetDefinition?, correction: String?) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func text(_ definition: WidgetDefinition) -> JSON {
            .string(String(decoding: (try? encoder.encode(definition)) ?? Data(), as: UTF8.self))
        }
        var root: [String: JSON] = ["request": .string(request), "examples": .array(examples.prefix(3).map(text))]
        if let current { root["current"] = text(current) }
        if let correction { root["problem_with_your_last_answer"] = .string(correction) }
        return String(decoding: (try? encoder.encode(JSON.object(root))) ?? Data(), as: UTF8.self)
    }

    /// The model's file is untrusted. The app sets the fields that identify it, then the loader and the
    /// user widget policy decide whether it may exist at all.
    static func check(_ json: JSON, current: WidgetDefinition?, suffix: String) -> Result<WrittenWidget, Problem> {
        guard let file = json["widget_file"]?.string, file.utf8.count <= UserWidgetPolicy.maximumBytes,
              let object = try? JSONSerialization.jsonObject(with: Data(file.utf8)) as? [String: Any] else {
            return .failure(Problem(message: "widget_file was not a JSON object of at most 64 KB."))
        }
        var fields = object
        fields.removeValue(forKey: "$schema")
        fields.removeValue(forKey: "permissions")
        fields.removeValue(forKey: "author")
        let name = (fields["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        fields["id"] = current?.id ?? identifier(for: name, suffix: suffix)
        fields["spec"] = WidgetSpecInfo.version
        fields["version"] = current.map { nextVersion(after: $0.version) } ?? "1.0.0"
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else {
            return .failure(Problem(message: "widget_file could not be read."))
        }
        do {
            let definition = try UserWidgetPolicy.decode(data)
            let explanation = clean(json["explanation"]?.string) ?? "A widget called \(definition.name)."
            return .success(WrittenWidget(definition: definition, file: String(decoding: data, as: UTF8.self),
                                          explanation: explanation, unmet: clean(json["unmet"]?.string)))
        } catch let error as WidgetSpecError {
            return .failure(Problem(message: String(error.description.prefix(2_000))))
        } catch {
            return .failure(Problem(message: "widget_file could not be read."))
        }
    }

    /// `user.` and a slug of the name, with a short suffix so two widgets with one name do not collide.
    static func identifier(for name: String, suffix: String) -> String {
        let slug = name.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" }
        let collapsed = String(slug).split(separator: "-").joined(separator: "-").prefix(40)
        let tail = suffix.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return UserWidgetPolicy.idPrefix + (collapsed.isEmpty ? "widget" : String(collapsed)) + "-" + (tail.isEmpty ? "1" : tail)
    }

    static func nextVersion(after version: String) -> String {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return "1.0.0" }
        return "\(parts[0]).\(parts[1] + 1).0"
    }

    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : String(collapsed.prefix(300))
    }
}
