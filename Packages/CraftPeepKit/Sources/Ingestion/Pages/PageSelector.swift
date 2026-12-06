import Foundation

/// A CSS selector from the small subset page sources allow: a tag (or `*`), `.class`, `#id`, `[attr]` and
/// `[attr="value"]`, joined by descendant (space) or child (`>`) combinators. Anything else (pseudo-classes,
/// sibling combinators, attribute operators, commas, escapes) is refused, so a selector can only pick out
/// elements and never means more than it appears to.
public struct PageSelector: Sendable, Equatable, CustomStringConvertible {
    public enum Problem: Error, Equatable, Sendable {
        case empty
        case tooLong
        case tooDeep
        case unexpected(Character)
        case unterminated
    }

    public static let maximumLength = 200
    public static let maximumParts = 6

    struct Compound: Sendable, Equatable {
        var tag: String?
        var classes: [String] = []
        var id: String?
        var attributes: [(name: String, value: String?)] = []

        static func == (lhs: Compound, rhs: Compound) -> Bool {
            lhs.tag == rhs.tag && lhs.classes == rhs.classes && lhs.id == rhs.id
                && lhs.attributes.map(\.name) == rhs.attributes.map(\.name) && lhs.attributes.map(\.value) == rhs.attributes.map(\.value)
        }

        var text: String {
            var out = tag ?? ""
            if let id { out += "#" + id }
            out += classes.map { "." + $0 }.joined()
            out += attributes.map { attribute in
                attribute.value.map { "[\(attribute.name)=\"\($0)\"]" } ?? "[\(attribute.name)]"
            }.joined()
            return out.isEmpty ? "*" : out
        }
    }

    enum Combinator: Sendable, Equatable { case descendant, child }

    let parts: [(combinator: Combinator?, compound: Compound)]

    public static func == (lhs: PageSelector, rhs: PageSelector) -> Bool { lhs.description == rhs.description }

    /// The selector written out in a canonical form, which is what is handed to the parser.
    public var description: String {
        parts.map { part in
            switch part.combinator {
            case .child?: "> " + part.compound.text
            case .descendant?, nil: part.compound.text
            }
        }.joined(separator: " ")
    }

    public init(_ source: String) throws(Problem) {
        let text = source.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw .empty }
        guard text.count <= Self.maximumLength else { throw .tooLong }
        var characters = Array(text)[...]
        var parts: [(Combinator?, Compound)] = []
        var pending: Combinator?

        func isNameCharacter(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_") }
        func readName() throws(Problem) -> String {
            var name = ""
            while let c = characters.first, isNameCharacter(c) {
                name.append(c)
                characters.removeFirst()
            }
            guard !name.isEmpty, name.count <= 64 else { throw characters.first.map(Problem.unexpected) ?? .unterminated }
            return name
        }

        while let first = characters.first {
            if first == " " {
                characters.removeFirst()
                if pending == nil, !parts.isEmpty { pending = .descendant }
                continue
            }
            if first == ">" {
                characters.removeFirst()
                guard !parts.isEmpty, pending != .child else { throw .unexpected(">") }
                pending = .child
                continue
            }
            var compound = Compound()
            if first == "*" {
                characters.removeFirst()
            } else if isNameCharacter(first) {
                compound.tag = try readName().lowercased()
            }
            while let c = characters.first, c != " ", c != ">" {
                switch c {
                case ".":
                    characters.removeFirst()
                    compound.classes.append(try readName())
                case "#":
                    characters.removeFirst()
                    guard compound.id == nil else { throw .unexpected("#") }
                    compound.id = try readName()
                case "[":
                    characters.removeFirst()
                    let name = try readName().lowercased()
                    var value: String?
                    if characters.first == "=" {
                        characters.removeFirst()
                        guard characters.first == "\"" else { throw characters.first.map(Problem.unexpected) ?? .unterminated }
                        characters.removeFirst()
                        var collected = ""
                        while let v = characters.first, v != "\"" {
                            guard v != "\\", !v.isNewline, collected.count < 100 else { throw .unexpected(v) }
                            collected.append(v)
                            characters.removeFirst()
                        }
                        guard characters.first == "\"" else { throw .unterminated }
                        characters.removeFirst()
                        value = collected
                    }
                    guard characters.first == "]" else { throw characters.first.map(Problem.unexpected) ?? .unterminated }
                    characters.removeFirst()
                    compound.attributes.append((name, value))
                default:
                    throw .unexpected(c)
                }
            }
            parts.append((parts.isEmpty ? nil : (pending ?? .descendant), compound))
            pending = nil
            guard parts.count <= Self.maximumParts else { throw .tooDeep }
        }
        guard !parts.isEmpty, pending != .child else { throw .unterminated }
        self.parts = parts.map { (combinator: $0.0, compound: $0.1) }
    }
}
