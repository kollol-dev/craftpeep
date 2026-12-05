import Domain
import Foundation
@testable import Intelligence
import Testing

@Suite struct TopicDetectorTests {
    private func story(_ id: Int64, _ headline: String, hoursAgo: Double, by reporters: Set<String>) -> TopicDetector.Story {
        TopicDetector.Story(id: id, headline: headline, firstSeenAt: now.addingTimeInterval(-hoursAgo * 3600), reporters: reporters, weight: reporters.count)
    }

    /// Many different stories, none big alone, all about one subject: the shape of an encryption scare.
    private var scare: [TopicDetector.Story] {
        [
            story(1, "Banks review encryption after AI warning", hoursAgo: 2, by: ["Wire"]),
            story(2, "What the encryption panic means for you", hoursAgo: 5, by: ["Daily Tech"]),
            story(3, "Exchange sets aside fund for encryption threats", hoursAgo: 9, by: ["Ledger", "Wire"]),
            story(4, "Former agency chief: calm down about Encryption", hoursAgo: 12, by: ["The Register"]),
            story(5, "Upgrading encryption is slow and painful", hoursAgo: 20, by: ["Byte"]),
            story(6, "Rumours of broken encryption keep coming", hoursAgo: 30, by: ["Gadget Post"]),
            story(7, "Lawmakers ask labs about encryption claims", hoursAgo: 40, by: ["Capitol"])
        ]
    }

    /// Ordinary traffic: a subject that is always in the news, and other headlines.
    private var background: [TopicDetector.Story] {
        var stories: [TopicDetector.Story] = []
        for day in 0..<12 {
            let hours = Double(60 + day * 24)
            stories.append(story(Int64(100 + day), "Northwind chips sell out again in market", hoursAgo: hours, by: ["Wire", "Daily Tech"]))
            stories.append(story(Int64(200 + day), "Cloud outage hits region for an hour", hoursAgo: hours + 3, by: ["Byte"]))
        }
        for index in 0..<8 {
            let gadget = ["laptops", "phones", "servers", "cameras", "tablets", "routers", "watches", "drones"][index]
            stories.append(story(Int64(300 + index), "Northwind chips sell \(gadget) in market", hoursAgo: Double(index * 5 + 1),
                                 by: ["Wire", "Daily Tech", "Byte", "Ledger", "Capitol", "Gadget Post"]))
        }
        return stories
    }

    @Test func aSuddenSubjectAcrossManySmallStoriesIsATopic() throws {
        let topics = TopicDetector().detect(scare + background, now: now)
        let topic = try #require(topics.first)
        #expect(topic.label == "Encryption")
        #expect(topic.recentCount == 7)
        #expect(topic.reporterCount == 7)
        #expect(Set(topic.clusterIDs) == Set(1...7))
        #expect(topic.clusterIDs.first == 3)                 // the most covered story leads
        // "Northwind chips" appears in eight recent stories but every day before too: not developing.
        #expect(!topics.contains { $0.terms.contains("chip") })
    }

    @Test func tooFewSourcesIsNotATopic() {
        let oneVoice = scare.map { var story = $0; story.reporters = ["Wire"]; return story }
        #expect(TopicDetector().detect(oneVoice + background, now: now).isEmpty)
    }

    @Test func wordsThatTravelTogetherAreOneTopicInHeadlineOrder() throws {
        let names = ["Wire", "Daily Tech", "Ledger", "Byte", "Capitol", "Gadget Post"]
        let stories = (0..<6).map { index in
            story(Int64(index), "Jensen Huang says \(["chips", "power", "robots", "cars", "phones", "games"][index]) are next",
                  hoursAgo: Double(index + 1), by: [names[index]])
        }
        let topic = try #require(TopicDetector().detect(stories, now: now).first)
        #expect(topic.label == "Jensen Huang")
        #expect(TopicDetector().detect(stories, now: now).count == 1)
    }

    @Test func datesAndAmountsNeverMakeATopic() {
        let names = ["Wire", "Daily Tech", "Ledger", "Byte", "Capitol", "Gadget Post"]
        let stories = (0..<6).map { index in
            story(Int64(index), "December brings $\(index) million for \(["farms", "ports", "roads", "parks", "banks", "malls"][index])",
                  hoursAgo: Double(index + 1), by: [names[index]])
        }
        #expect(TopicDetector().detect(stories, now: now).isEmpty)
    }

    @Test func spellingFollowsTheHeadlines() {
        #expect(TopicDetector.display(["RSA": 3, "rsa": 1], fallback: "rsa") == "RSA")
        #expect(TopicDetector.display(["encryption": 2], fallback: "encrypt") == "Encryption")
        #expect(TopicDetector.subjectStem("December") == nil)
        #expect(TopicDetector.subjectStem("encrypted") == "encrypt")
    }
}
