import Foundation

/// The stricter rules for widget files the user made (written by a model from a description, ADR-015),
/// applied on top of the spec's own validation every time such a file is read. A user widget reads the
/// store and nothing else: no network, AI or system sources, no fixed data, and every link it opens and
/// picture it shows comes straight from stored items, so a file can never send what it shows anywhere.
public enum UserWidgetPolicy {
    public static let idPrefix = "user."
    public static let maximumBytes = 64 * 1024
    public static let maximumDepth = 14
    public static let maximumNodes = 400
    public static let allowedSources: Set<WidgetDataSourceType> = [.query, .time]

    /// Decodes a user widget file with the spec's checks and then this policy's.
    public static func decode(_ data: Data) throws -> WidgetDefinition {
        guard data.count <= maximumBytes else {
            throw WidgetSpecError.invalid(["the file is larger than \(maximumBytes / 1024) KB"])
        }
        do {
            let definition = try WidgetSpecLoader.decode(data)
            let issues = issues(in: definition)
            guard issues.isEmpty else { throw WidgetSpecError.invalid(issues) }
            return definition
        } catch WidgetSpecError.invalid(let specIssues) {
            // Lead with this policy's reasons, which say what a user widget may do, then the spec's.
            let policyIssues = (try? JSONDecoder().decode(WidgetDefinition.self, from: data)).map(issues(in:)) ?? []
            throw WidgetSpecError.invalid(policyIssues + specIssues.filter { !policyIssues.contains($0) })
        }
    }

    public static func issues(in definition: WidgetDefinition) -> [String] {
        var issues: [String] = []
        if !definition.id.hasPrefix(idPrefix) { issues.append("a user widget's id must start with \(idPrefix)") }
        if let permissions = definition.permissions,
           !(permissions.network ?? []).isEmpty || !(permissions.system ?? []).isEmpty || permissions.ai == true {
            issues.append("a user widget cannot ask for network, system or AI permissions")
        }
        for (name, source) in (definition.data ?? [:]).sorted(by: { $0.key < $1.key }) where !allowedSources.contains(source.type) {
            issues.append("data.\(name): a user widget can only use query and time sources, not \(source.type.rawValue)")
        }
        for setting in definition.settings ?? [] where setting.type == .secret {
            issues.append("setting '\(setting.key)': a user widget cannot have secret settings")
        }
        if let glance = definition.glance, glance.count > 200 { issues.append("glance is too long") }
        var nodes = 0
        for (key, component) in definition.view.sorted(by: { $0.key < $1.key }) {
            check(component, path: "view.\(key)", depth: 1, nodes: &nodes, issues: &issues)
        }
        if nodes > maximumNodes { issues.append("the views have \(nodes) parts; at most \(maximumNodes) are allowed") }
        return issues
    }

    private static func check(_ component: WidgetComponent, path: String, depth: Int, nodes: inout Int, issues: inout [String]) {
        nodes += 1
        guard depth <= maximumDepth else {
            issues.append("\(path): nested more than \(maximumDepth) levels deep")
            return
        }
        if component.type == .image, let url = component.url, !isStoredValue(url) {
            issues.append("\(path): a picture's url must be a stored item's field, such as {{ s.image }}")
        }
        if let action = component.action {
            switch action.type {
            case .openURL:
                if !isStoredValue(action.value ?? "") {
                    issues.append("\(path): openURL must open a stored item's link, such as {{ s.url }}")
                }
            case .copy, .refresh:
                break
            case .clear:
                issues.append("\(path): a user widget cannot clear the app's caches")
            }
        }
        for (index, child) in (component.children ?? []).enumerated() {
            check(child, path: "\(path).children[\(index)]", depth: depth + 1, nodes: &nodes, issues: &issues)
        }
        if let item = component.item {
            check(item.value, path: "\(path).item", depth: depth + 1, nodes: &nodes, issues: &issues)
        }
    }

    /// An expression that only reads fields: one `{{ … }}` with no string literals, no joining and no
    /// settings, so its value is whatever the store holds and cannot be built into a new address.
    static func isStoredValue(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("{{"), trimmed.hasSuffix("}}") else { return false }
        let inner = trimmed.dropFirst(2).dropLast(2)
        guard !inner.contains("{{"), !inner.contains("}}") else { return false }
        if inner.contains(where: { "'\"+`(\\".contains($0) }) { return false }
        let words = inner.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") })
        return !words.contains { $0 == "settings" || $0.hasPrefix("settings.") }
    }
}
