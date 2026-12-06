import Domain
import Foundation

extension PageRule {
    public enum Problem: Error, Equatable, Sendable, CustomStringConvertible {
        case selector(field: String, PageSelector.Problem)

        public var description: String {
            switch self {
            case .selector(let field, let problem): "The \(field) selector is not allowed (\(problem))."
            }
        }
    }

    /// The same rule with every selector checked against the allowed subset and written canonically.
    public func validated() throws(Problem) -> PageRule {
        func check(_ text: String?, _ field: String) throws(Problem) -> String? {
            guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            do {
                return try PageSelector(text).description
            } catch {
                throw .selector(field: field, error)
            }
        }
        guard let item = try check(item, "item") else { throw .selector(field: "item", .empty) }
        return PageRule(item: item, title: try check(title, "title"), link: try check(link, "link"),
                        date: try check(date, "date"), excerpt: try check(excerpt, "summary"))
    }
}
