import CryptoKit
import Domain
import Foundation
import SwiftSoup

/// A parsed page and what can be read from it without a model: an outline for proposing a rule, any feeds
/// it advertises, and items by a rule. Page text is untrusted; only plain text and absolute https links
/// leave this type.
public struct PageDocument {
    private let document: Document
    public let url: URL

    /// Pages are parsed only up to 2 MB of text.
    public init(html: String, url: URL) throws {
        document = try SwiftSoup.parse(String(html.prefix(PageFetcher.maximumBytes)), url.absoluteString)
        self.url = url
    }

    public var title: String? {
        let title = (try? document.title())?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : String(title.prefix(200))
    }

    // MARK: Feed discovery

    /// RSS, Atom and JSON feeds the page advertises with `<link rel="alternate">`, as absolute https URLs.
    public func feeds() -> [URL] {
        let types = ["application/rss+xml", "application/atom+xml", "application/feed+json", "application/json", "application/rdf+xml"]
        guard let links = try? document.select("link[href]") else { return [] }
        var found: [URL] = []
        for link in links {
            let rel = ((try? link.attr("rel")) ?? "").lowercased().split(separator: " ")
            let type = ((try? link.attr("type")) ?? "").lowercased()
            guard rel.contains("alternate"), types.contains(type),
                  let url = Self.httpsURL((try? link.absUrl("href")) ?? ""), !found.contains(url) else { continue }
            found.append(url)
            if found.count == 10 { break }
        }
        return found
    }

    // MARK: Outline

    public static let outlineLimit = 30 * 1024
    static let skipped: Set<String> = ["script", "style", "noscript", "template", "svg", "iframe", "head", "canvas",
                                       "video", "audio", "picture", "source", "form", "input", "button", "select", "textarea"]

    /// The page's structure as indented lines of tag, id, classes, a few useful attributes and a little text,
    /// for a model to propose a rule from. Capped at 30 KB.
    public func outline() -> String {
        var lines: [String] = []
        var size = 0
        func visit(_ element: Element, depth: Int) -> Bool {
            let tag = element.tagName().lowercased()
            guard !Self.skipped.contains(tag) else { return true }
            var line = String(repeating: " ", count: min(depth, 20)) + Self.signature(element)
            let own = Self.clean(element.ownText(), limit: 80)
            if !own.isEmpty { line += " \"" + own + "\"" }
            if tag == "a", let href = try? element.attr("href"), !href.isEmpty { line += " href=" + String(href.prefix(80)) }
            if let datetime = try? element.attr("datetime"), !datetime.isEmpty { line += " datetime=" + String(datetime.prefix(40)) }
            size += line.utf8.count + 1
            guard size <= Self.outlineLimit else { return false }
            lines.append(line)
            for child in element.children() {
                guard visit(child, depth: depth + 1) else { return false }
            }
            return true
        }
        if let body = document.body() { _ = visit(body, depth: 0) }
        return lines.joined(separator: "\n")
    }

    /// A fingerprint of the page's shape (tags, ids and classes, no text), to notice when a layout changes.
    public func shapeHash() -> String {
        var shape = ""
        func visit(_ element: Element) {
            guard !Self.skipped.contains(element.tagName().lowercased()), shape.utf8.count < 200_000 else { return }
            shape += Self.signature(element) + "\n"
            element.children().forEach(visit)
        }
        if let body = document.body() { visit(body) }
        return SHA256.hash(data: Data(shape.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func signature(_ element: Element) -> String {
        var out = element.tagName().lowercased()
        let id = element.id()
        if !id.isEmpty, id.count <= 64 { out += "#" + id }
        if let classes = try? element.classNames() {
            for name in classes.prefix(4) where name.count <= 48 { out += "." + name }
        }
        return out
    }

    // MARK: Extraction

    public static let maximumItems = 100

    /// Items read by `rule` (which must already be validated). An item needs a title and an https link;
    /// links are made absolute; a date is read from a `datetime` attribute or recognised text, or left
    /// missing. Duplicate links are dropped.
    public func items(using rule: PageRule) -> [RawItem] {
        guard let elements = try? document.select(rule.item) else { return [] }
        var seen: Set<String> = []
        var items: [RawItem] = []
        for element in elements {
            guard items.count < Self.maximumItems else { break }
            let titleElement = rule.title.flatMap { try? element.select($0).first() } ?? (rule.title == nil ? element : nil)
            let title = Self.clean((try? titleElement?.text()) ?? "", limit: 300)
            guard !title.isEmpty, let link = linkElement(in: element, rule: rule, titleElement: titleElement),
                  let url = Self.httpsURL((try? link.absUrl("href")) ?? "") else { continue }
            let key = url.absoluteString
            guard seen.insert(key).inserted else { continue }
            let excerpt = rule.excerpt.flatMap { try? element.select($0).first() }.map { Self.clean((try? $0.text()) ?? "", limit: 500) }
            let date = rule.date.flatMap { try? element.select($0).first() }.flatMap(Self.date(of:))
            items.append(RawItem(url: key, title: title, excerpt: excerpt?.isEmpty == false ? excerpt : nil, publishedAt: date))
        }
        return items
    }

    private func linkElement(in element: Element, rule: PageRule, titleElement: Element?) -> Element? {
        if let selector = rule.link {
            guard let found = try? element.select(selector).first() else { return nil }
            return found.hasAttr("href") ? found : (try? found.select("a[href]").first())
        }
        if element.tagName().lowercased() == "a", element.hasAttr("href") { return element }
        if let titleElement {
            if titleElement.tagName().lowercased() == "a", titleElement.hasAttr("href") { return titleElement }
            if let inside = try? titleElement.select("a[href]").first() { return inside }
        }
        return try? element.select("a[href]").first()
    }

    static func httpsURL(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host(), !host.isEmpty,
              url.user == nil, !PageAddress.isPrivateLiteral(host) else { return nil }
        return url
    }

    static func clean(_ text: String, limit: Int) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let printable = String(String.UnicodeScalarView(collapsed.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        return String(printable.prefix(limit))
    }

    // MARK: Dates

    static func date(of element: Element) -> Date? {
        for attribute in ["datetime", "content", "title"] {
            if let value = try? element.attr(attribute), let date = PageDates.parse(value) { return date }
        }
        if let time = try? element.select("time[datetime]").first(), let value = try? time.attr("datetime"),
           let date = PageDates.parse(value) { return date }
        return PageDates.parse((try? element.text()) ?? "")
    }
}

/// Dates as pages write them: ISO 8601, then a few common English forms. Anything else is missing, never
/// guessed.
public enum PageDates {
    private static let formats = [
        "yyyy-MM-dd", "d MMMM yyyy", "d MMM yyyy", "MMMM d, yyyy", "MMM d, yyyy", "MMM. d, yyyy",
        "EEEE, MMMM d, yyyy", "EEE, d MMM yyyy", "d MMMM yyyy HH:mm", "MMMM d, yyyy 'at' h:mm a",
    ]

    public static func parse(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 60 else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.isLenient = false
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
