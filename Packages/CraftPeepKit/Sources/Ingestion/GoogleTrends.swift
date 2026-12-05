import Domain
import Foundation

/// Google's public "Trending now" RSS feed (`trends.google.com/trending/rss?geo=GB`): the searches rising
/// fastest in one country, about ten at a time, each with a few news articles about it.
///
/// Almost all of it is sport and celebrity. Only searches that look like technology, AI or security are
/// kept, judged from the search term and its articles' headlines; on most days that is none, and nothing
/// is shown. Each trend links to its first article, since the feed gives every item the same link.
public struct GoogleTrendsAdapter: SourceAdapter {
    public init() {}

    public let accept = "application/rss+xml, application/xml;q=0.9, text/xml;q=0.8"

    public func parse(_ data: Data, source: Source) throws -> [RawItem] {
        let handler = Handler()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = handler
        guard parser.parse() || !handler.trends.isEmpty, handler.sawRSS else {
            throw IngestionError.notAFeed
        }
        return handler.trends.compactMap(Self.item)
    }

    struct Trend {
        var term = ""
        var traffic: String?
        var published: String?
        var articles: [(title: String, url: String, source: String?)] = []
    }

    static func item(_ trend: Trend) -> RawItem? {
        let term = trend.term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, let first = trend.articles.first(where: { $0.url.hasPrefix("https://") || $0.url.hasPrefix("http://") }),
              isTechnology(term: term, headlines: trend.articles.map(\.title)) else { return nil }
        var title = "Search trend: \(term)"
        if let traffic = trend.traffic, !traffic.isEmpty { title += " (\(traffic) searches)" }
        let excerpt = trend.articles.prefix(3).map { article in
            article.source.map { "\(article.title) (\($0))" } ?? article.title
        }.joined(separator: " · ")
        let date = trend.published.flatMap(FeedDateParser().parse)
        return RawItem(
            externalID: "\(term.lowercased())|\(trend.published ?? "")",
            url: first.url,
            title: title,
            excerpt: excerpt,
            publishedAt: date
        )
    }

    /// Whole words or phrases that mark a search as technology news. Lower case.
    static let vocabulary: Set<String> = [
        "ai", "a.i.", "artificial intelligence", "openai", "chatgpt", "gpt", "claude", "anthropic", "gemini",
        "deepmind", "copilot", "llm", "grok", "xai", "mistral", "llama", "deepseek", "qwen", "perplexity",
        "nvidia", "amd", "intel", "tsmc", "arm", "qualcomm", "chip", "chips", "semiconductor",
        "apple", "iphone", "ipad", "macbook", "mac", "ios", "macos", "vision pro", "airpods",
        "google", "android", "pixel", "chrome", "youtube", "microsoft", "windows", "xbox", "azure", "teams",
        "amazon", "aws", "alexa", "meta", "facebook", "instagram", "whatsapp", "threads", "tiktok", "x.com",
        "twitter", "elon musk", "musk", "tesla", "spacex", "starlink", "samsung", "galaxy", "sony", "playstation",
        "ps5", "nintendo", "switch 2", "steam", "valve", "netflix", "spotify", "reddit", "discord", "github",
        "linux", "cloudflare", "outage", "hack", "hacked", "hacker", "breach", "ransomware",
        "cyber", "cyberattack", "malware", "phishing", "encryption", "rsa", "quantum", "bitcoin", "crypto",
        "ethereum", "blockchain", "robot", "robotaxi", "waymo", "drone", "5g", "broadband", "software",
        "smartphone", "laptop", "gpu", "data centre", "data center", "semiconductors"
    ]

    static func isTechnology(term: String, headlines: [String]) -> Bool {
        // The term itself must be about technology, or most of its articles must be: one stray
        // mention of "app" in a football report is not enough.
        if matches(term) { return true }
        let hits = headlines.filter(matches).count
        return headlines.count >= 2 && hits * 2 >= headlines.count + 1
    }

    static func matches(_ text: String) -> Bool {
        let words = " " + text.lowercased()
            .map { $0.isLetter || $0.isNumber || $0 == "." ? $0 : " " }
            .reduce(into: "") { $0.append($1) }
            .split(separator: " ").joined(separator: " ") + " "
        return vocabulary.contains { words.contains(" \($0) ") }
    }

    private final class Handler: NSObject, XMLParserDelegate {
        private(set) var trends: [Trend] = []
        private(set) var sawRSS = false
        private var current: Trend?
        private var article: (title: String, url: String, source: String?)?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "rss" { sawRSS = true }
            if name == "item" { current = Trend() }
            if name == "ht:news_item" { article = ("", "", nil) }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            defer { text = "" }
            guard current != nil else { return }
            switch name {
            case "title" where article == nil: current?.term = value
            case "ht:approx_traffic": current?.traffic = value
            case "pubDate": current?.published = value
            case "ht:news_item_title": article?.title = value
            case "ht:news_item_url": article?.url = value
            case "ht:news_item_source": article?.source = value.isEmpty ? nil : value
            case "ht:news_item":
                if let article, !article.title.isEmpty { current?.articles.append(article) }
                article = nil
            case "item":
                if let current, trends.count < 50 { trends.append(current) }
                current = nil
            default: break
            }
        }
    }
}
