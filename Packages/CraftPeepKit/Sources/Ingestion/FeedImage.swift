import Foundation

/// Picks the picture a feed offers for an item. Only what the feed itself carries: CraftPeep never
/// fetches an article's page to find one. Everything here is untrusted and only ever becomes a URL
/// string, checked again by the normaliser.
enum FeedImage {
    /// Where the feed put the picture. Earlier cases are more deliberate choices by the publisher.
    enum Origin: Int, Comparable {
        case mediaContent, enclosure, jsonFeed, mediaThumbnail, inlineHTML

        static func < (lhs: Origin, rhs: Origin) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    struct Candidate: Equatable {
        var url: String
        var width: Int?
        var origin: Origin
    }

    /// The widest wins, then the most deliberate origin. A picture without a stated width counts as
    /// fairly large when the publisher chose it as the item's media, and as small otherwise.
    static func best(_ candidates: [Candidate]) -> Candidate? {
        let usable = candidates.filter { !looksDecorative($0.url) && ($0.width ?? 100) >= 100 }
        func effective(_ c: Candidate) -> Int { c.width ?? (c.origin <= .jsonFeed ? 600 : 300) }
        return usable.min { a, b in
            let aw = effective(a), bw = effective(b)
            if aw != bw { return aw > bw }
            return a.origin < b.origin
        }
    }

    /// `media:content` is used for video and audio too; only images count.
    static func isImage(medium: String?, type: String?, url: String) -> Bool {
        if let medium = medium?.lowercased() { return medium == "image" }
        if let type = type?.lowercased() { return type.hasPrefix("image/") }
        return hasImageExtension(url)
    }

    static func hasImageExtension(_ url: String) -> Bool {
        let path = (URL(string: url)?.path ?? url).lowercased()
        return [".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif"].contains { path.hasSuffix($0) }
    }

    /// The first `<img>` in an item's HTML that is not a tracking pixel, avatar or icon.
    static func firstImage(inHTML html: String) -> Candidate? {
        guard html.range(of: "<img", options: .caseInsensitive) != nil else { return nil }
        var searchStart = html.startIndex
        var examined = 0
        while examined < 20,
              let open = html.range(of: "<img", options: .caseInsensitive, range: searchStart..<html.endIndex) {
            examined += 1
            let close = html[open.upperBound...].firstIndex(of: ">") ?? html.endIndex
            let tag = String(html[open.upperBound..<close].prefix(2000))
            searchStart = close
            guard let source = attribute("src", in: tag) else { continue }
            let width = attribute("width", in: tag).flatMap { Int($0.filter(\.isNumber).prefix(5)) }
            let height = attribute("height", in: tag).flatMap { Int($0.filter(\.isNumber).prefix(5)) }
            if let width, width < 100 { continue }
            if let height, height < 60 { continue }
            let url = HTMLText.decodeEntities(source)
            if looksDecorative(url) || url.lowercased().hasPrefix("data:") { continue }
            return Candidate(url: url, width: width, origin: .inlineHTML)
        }
        return nil
    }

    /// Hosts and paths that serve counters, avatars, emoji and share buttons rather than pictures.
    static func looksDecorative(_ url: String) -> Bool {
        let lower = url.lowercased()
        let markers = [
            "feedburner.com/~ff", "feedburner.com/~r", "feeds.feedburner.com/~", "/pixel", "pixel.",
            "gravatar.com", "/avatar", "/emoji", "s.w.org/images/core/emoji", "/smilies/", "doubleclick",
            "stats.wp.com", "/tracking", "/beacon", "share-button", "/icons/", "favicon", "1x1", "spacer.gif",
            "blank.gif", "/badge"
        ]
        return markers.contains { lower.contains($0) }
    }

    /// An attribute's value from the inside of a tag: `src="…"`, `src='…'` or `src=…`.
    static func attribute(_ name: String, in tag: String) -> String? {
        var search = tag.startIndex
        while let found = tag.range(of: name, options: .caseInsensitive, range: search..<tag.endIndex) {
            search = found.upperBound
            // Must be a whole attribute name: "src", not "data-src" or "srcset".
            if found.lowerBound > tag.startIndex {
                let before = tag[tag.index(before: found.lowerBound)]
                if !(before.isWhitespace || before == "/") { continue }
            }
            var index = found.upperBound
            while index < tag.endIndex, tag[index].isWhitespace { index = tag.index(after: index) }
            guard index < tag.endIndex, tag[index] == "=" else { continue }
            index = tag.index(after: index)
            while index < tag.endIndex, tag[index].isWhitespace { index = tag.index(after: index) }
            guard index < tag.endIndex else { return nil }
            let quote = tag[index]
            if quote == "\"" || quote == "'" {
                let start = tag.index(after: index)
                let end = tag[start...].firstIndex(of: quote) ?? tag.endIndex
                let value = tag[start..<end].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
            let end = tag[index...].firstIndex { $0.isWhitespace || $0 == ">" } ?? tag.endIndex
            let value = String(tag[index..<end])
            return value.isEmpty ? nil : value
        }
        return nil
    }
}
