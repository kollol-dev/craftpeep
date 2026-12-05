import CryptoKit
import Domain
import Foundation

/// Cleans and validates raw items. Anything that fails validation is dropped, not repaired.
public enum Normaliser {
    public static let titleLimit = 300
    public static let excerptLimit = 500

    /// `maxAge` drops items published longer ago than that. Feeds often carry years of history;
    /// storing it would only have the retention job delete it again.
    public static func normalise(
        _ items: [RawItem],
        source: Source,
        now: Date,
        maxAge: TimeInterval? = nil
    ) -> [NewArticle] {
        let cutoff = maxAge.map { now.addingTimeInterval(-$0) }
        var seen = Set<String>()
        return items.compactMap { item in
            guard let article = normalise(item, source: source, now: now),
                  seen.insert(article.canonicalURL).inserted
            else { return nil }
            if let cutoff, let published = article.publishedAt, published < cutoff { return nil }
            return article
        }
    }

    public static func normalise(_ item: RawItem, source: Source, now: Date) -> NewArticle? {
        // Only web links are ever stored; relative links resolve against the source's site.
        guard let url = URLCanonicaliser.webURL(item.url, relativeTo: source.siteURL ?? source.url),
              let canonical = URLCanonicaliser.canonical(url.absoluteString)
        else { return nil }

        let publisher = item.publisher
            .map { HTMLText.truncate(HTMLText.plain($0), to: 120) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let title = HTMLText.truncate(
            withoutPublisherSuffix(HTMLText.plain(item.title), publisher: publisher), to: titleLimit
        )
        guard !title.isEmpty else { return nil }

        var excerpt = item.excerpt.map { HTMLText.truncate(HTMLText.plain($0), to: excerptLimit) }
        if excerpt?.isEmpty == true || excerpt == title { excerpt = nil }

        let author = item.author
            .map { HTMLText.truncate(HTMLText.plain($0), to: 120) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let discussion = item.discussionURL
            .flatMap { URLCanonicaliser.webURL($0) }
            .map(\.absoluteString)

        return NewArticle(
            sourceID: source.id,
            externalID: item.externalID.map { String($0.prefix(500)) },
            url: url.absoluteString,
            canonicalURL: canonical,
            title: title,
            excerpt: excerpt,
            author: author,
            publishedAt: plausible(item.publishedAt, now: now),
            retrievedAt: now,
            contentHash: hash(title: title, excerpt: excerpt),
            score: item.score.flatMap { $0 >= 0 ? $0 : nil },
            commentCount: item.commentCount.flatMap { $0 >= 0 ? $0 : nil },
            discussionURL: discussion,
            publisher: publisher,
            imageURL: imageURL(item.imageURL, article: url),
            imageWidth: item.imageWidth.flatMap { (1...20_000).contains($0) ? $0 : nil }
        )
    }

    /// Aggregators append the publisher to every headline ("Orion 3 ships - Reuters"). Left in, the same
    /// news from two publishers looks like two different headlines. Removed only when it matches the
    /// publisher the feed names, so a headline that merely contains a dash is untouched.
    static func withoutPublisherSuffix(_ title: String, publisher: String?) -> String {
        guard let publisher else { return title }
        for separator in [" - ", " – ", " — ", " | "] {
            let suffix = separator + publisher
            if title.count > suffix.count, title.lowercased().hasSuffix(suffix.lowercased()) {
                return String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return title
    }

    /// The feed's picture as an absolute web address, resolved against the article, or nil.
    static func imageURL(_ raw: String?, article: URL) -> String? {
        guard let raw, raw.count <= 2048 else { return nil }
        let decoded = HTMLText.decodeEntities(raw)
        // Protocol-relative addresses ("//cdn…") take the article's scheme.
        guard let url = URLCanonicaliser.webURL(decoded, relativeTo: article.absoluteString) else { return nil }
        let string = url.absoluteString
        return string.count <= 2048 ? string : nil
    }

    /// A date in the future or before the web existed is a feed bug or a scheduled post. Treat it as
    /// missing rather than guess; the article then sorts by when it was first seen. A few minutes of
    /// slack allows for clocks that disagree.
    static func plausible(_ date: Date?, now: Date) -> Date? {
        guard let date else { return nil }
        let earliest = Date(timeIntervalSince1970: 788_918_400) // 1 January 1995
        guard date >= earliest, date <= now.addingTimeInterval(300) else { return nil }
        return date
    }

    static func hash(title: String, excerpt: String?) -> String {
        let digest = SHA256.hash(data: Data((title + "\n" + (excerpt ?? "")).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
