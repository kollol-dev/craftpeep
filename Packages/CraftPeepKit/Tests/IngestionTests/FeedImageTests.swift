import Domain
import Foundation
import Testing
@testable import Ingestion

/// Pictures come only from what a feed carries. Synthetic feeds; no publisher's feed is copied.
@Suite struct FeedImageTests {
    private func images(_ xml: String) throws -> [String?] {
        let raw = try FeedParser.parse(Data(xml.utf8))
        return Normaliser.normalise(raw, source: makeSource(), now: testNow).map(\.imageURL)
    }

    private func rss(_ items: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/" xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel><title>T</title>\(items)</channel></rss>
        """
    }

    @Test func readsEachKindOfFeedPicture() throws {
        let found = try images(rss("""
            <item><title>Media content</title><link>https://example.com/a</link>
              <media:content url="https://img.example/a.jpg" medium="image" width="1200"/></item>
            <item><title>Thumbnail</title><link>https://example.com/b</link>
              <media:thumbnail url="https://img.example/b.jpg" width="240" height="135"/></item>
            <item><title>Enclosure</title><link>https://example.com/c</link>
              <enclosure url="https://img.example/c.png" type="image/png" length="1000"/></item>
            <item><title>Inline</title><link>https://example.com/d</link>
              <content:encoded><![CDATA[<p>Hello</p><img src="https://img.example/d.webp" width="800">]]></content:encoded></item>
            <item><title>Escaped HTML in the description</title><link>https://example.com/e</link>
              <description>&lt;img src="https://img.example/e.jpg?w=800&amp;h=450"&gt; Text</description></item>
            <item><title>None</title><link>https://example.com/f</link><description>Just words</description></item>
            """))
        #expect(found == [
            "https://img.example/a.jpg", "https://img.example/b.jpg", "https://img.example/c.png",
            "https://img.example/d.webp", "https://img.example/e.jpg?w=800&h=450", nil
        ])
    }

    @Test func prefersTheWidestPictureAndIgnoresVideo() throws {
        let found = try images(rss("""
            <item><title>Several sizes</title><link>https://example.com/a</link>
              <media:group>
                <media:content url="https://img.example/small.jpg" medium="image" width="140"/>
                <media:content url="https://img.example/large.jpg" medium="image" width="1020"/>
                <media:content url="https://video.example/clip.mp4" medium="video" width="1920"/>
              </media:group>
              <media:thumbnail url="https://img.example/thumb.jpg" width="320"/></item>
            """))
        #expect(found == ["https://img.example/large.jpg"])
    }

    @Test func skipsPixelsAvatarsAndIcons() throws {
        let found = try images(rss("""
            <item><title>Tracker first</title><link>https://example.com/a</link>
              <content:encoded><![CDATA[
                <img src="https://stats.example/pixel.gif" width="1" height="1">
                <img src="https://secure.gravatar.com/avatar/abc?s=96">
                <img src="https://s.w.org/images/core/emoji/15.0/72x72/1f600.png">
                <img src="data:image/png;base64,AAAA">
                <img src="https://img.example/real.jpg" alt="Real">
              ]]></content:encoded></item>
            <item><title>Only a tracker</title><link>https://example.com/b</link>
              <content:encoded><![CDATA[<img src="https://feeds.feedburner.com/~r/x/~4/abc" height="1" width="1">]]></content:encoded></item>
            """))
        #expect(found == ["https://img.example/real.jpg", nil])
    }

    @Test func resolvesRelativeAddressesAndRejectsOtherSchemes() throws {
        let found = try images(rss("""
            <item><title>Relative</title><link>https://example.com/posts/a</link>
              <content:encoded><![CDATA[<img src="/images/a.png">]]></content:encoded></item>
            <item><title>Protocol-relative</title><link>https://example.com/b</link>
              <media:content url="//cdn.example/b.jpg" medium="image"/></item>
            <item><title>Script</title><link>https://example.com/c</link>
              <media:content url="javascript:alert(1)" medium="image"/></item>
            <item><title>File</title><link>https://example.com/d</link>
              <enclosure url="file:///etc/passwd" type="image/jpeg"/></item>
            """))
        #expect(found == ["https://example.com/images/a.png", "https://cdn.example/b.jpg", nil, nil])
    }

    @Test func atomAndJSONFeedPictures() throws {
        let atom = try images("""
            <?xml version="1.0" encoding="utf-8"?>
            <feed xmlns="http://www.w3.org/2005/Atom" xmlns:media="http://search.yahoo.com/mrss/">
              <title>T</title>
              <entry><title>Atom entry</title><link href="https://example.com/a"/>
                <media:thumbnail url="https://img.example/atom.jpg"/></entry>
              <entry><title>Atom inline</title><link href="https://example.com/b"/>
                <content type="html">&lt;p&gt;&lt;img src='https://img.example/inline.jpg'/&gt;&lt;/p&gt;</content></entry>
            </feed>
            """)
        #expect(atom == ["https://img.example/atom.jpg", "https://img.example/inline.jpg"])

        let json = try FeedParser.parse(Data("""
            {"version": "https://jsonfeed.org/version/1.1", "title": "T", "items": [
              {"id": "1", "url": "https://example.com/1", "title": "Banner", "banner_image": "https://img.example/banner.jpg"},
              {"id": "2", "url": "https://example.com/2", "title": "Image", "image": "https://img.example/image.jpg"},
              {"id": "3", "url": "https://example.com/3", "title": "Inline", "content_html": "<img src=\\"https://img.example/3.jpg\\">"},
              {"id": "4", "url": "https://example.com/4", "title": "None", "content_text": "words"}
            ]}
            """.utf8))
        #expect(json.map(\.imageURL) == [
            "https://img.example/banner.jpg", "https://img.example/image.jpg", "https://img.example/3.jpg", nil
        ])
    }

    @Test func attributeReadingIsStrict() {
        #expect(FeedImage.attribute("src", in: #" data-src="a.jpg" src="b.jpg""#) == "b.jpg")
        #expect(FeedImage.attribute("src", in: #" srcset="a.jpg 2x" src='c.jpg'"#) == "c.jpg")
        #expect(FeedImage.attribute("src", in: " src=d.jpg width=3") == "d.jpg")
        #expect(FeedImage.attribute("src", in: #" alt="no source""#) == nil)
    }
}
