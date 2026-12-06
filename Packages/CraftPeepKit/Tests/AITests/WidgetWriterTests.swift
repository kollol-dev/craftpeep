import AI
import Foundation
import Testing
import WidgetRuntime
import WidgetSpec
@testable import WidgetBuilder

@Suite struct WidgetWriterTests {
    static let goodFile = """
    {"name":"Saved for later","description":"Stories you saved.","symbol":"bookmark.fill","sizes":["small","medium"],
     "data":{"saved":{"type":"query","from":"stories","where":{"view":"saved"},"limit":5}},
     "view":{"default":{"type":"list","each":"{{ data.saved }}","as":"s","item":{"type":"text","text":"{{ s.headline }}","action":{"type":"openURL","value":"{{ s.url }}"}}}}}
    """
    static let networkFile = """
    {"name":"Weather","data":{"w":{"type":"http","url":"https://api.example.com/weather"}},"view":{"default":{"type":"text","text":"{{ data.w }}"}}}
    """

    private func reply(_ file: String, explanation: String = "Shows your saved stories.") -> FakeTransport.Reply {
        let body = try! JSONSerialization.data(withJSONObject: ["widget_file": file, "explanation": explanation, "unmet": NSNull()])
        return .http(200, anthropicReply(String(decoding: body, as: UTF8.self)))
    }

    @Test func writesAUserWidgetWithAnAppSetIdentity() async throws {
        let harness = try GatewayHarness([reply(Self.goodFile)])
        let written = try await WidgetWriter(gateway: harness.gateway, makeSuffix: { "ab12cd" })
            .write(request: "my saved stories", examples: try BundledWidgets.all())
        #expect(written.definition.id == "user.saved-for-later-ab12cd")
        #expect(written.definition.version == "1.0.0")
        #expect(written.definition.spec == WidgetSpecInfo.version)
        #expect(try UserWidgetPolicy.decode(Data(written.file.utf8)) == written.definition)

        let call = try #require(await harness.transport.calls.first)
        let user = try #require(call.body["messages"]?.array?.first?["content"]?.string)
        let document = try #require(JSON.firstObject(in: user))
        #expect(document["request"]?.string == "my saved stories")
        #expect(document["examples"]?.array?.count == 3)
        #expect(call.body["tools"] == nil)
    }

    @Test func aFileThatBreaksThePolicyIsCorrectedOnceThenRefused() async throws {
        let corrected = try GatewayHarness([reply(Self.networkFile), reply(Self.goodFile)])
        let written = try await WidgetWriter(gateway: corrected.gateway).write(request: "weather", examples: [])
        #expect(written.definition.name == "Saved for later")
        let calls = await corrected.transport.calls
        let secondText = try #require(calls[1].body["messages"]?.array?.first?["content"]?.string)
        let second = try #require(JSON.firstObject(in: secondText))
        #expect(second["problem_with_your_last_answer"]?.string?.contains("query and time") == true)

        let refused = try GatewayHarness([reply(Self.networkFile)])
        await #expect(throws: ProviderError.self) { try await WidgetWriter(gateway: refused.gateway).write(request: "weather", examples: []) }
        #expect(await refused.transport.calls.count == 2)
    }

    @Test func anEditKeepsTheIdAndBumpsTheVersion() async throws {
        let harness = try GatewayHarness([reply(Self.goodFile), reply(Self.goodFile)])
        let first = try await WidgetWriter(gateway: harness.gateway, makeSuffix: { "x1" }).write(request: "saved", examples: [])
        let edited = try await WidgetWriter(gateway: harness.gateway, makeSuffix: { "zz" }).write(request: "bigger", examples: [], current: first.definition)
        #expect(edited.definition.id == first.definition.id)
        #expect(edited.definition.version == "1.1.0")
    }

    @Test func identifiers() {
        #expect(WidgetWriter.identifier(for: "Café News!", suffix: "A1") == "user.caf-news-a1")
        #expect(WidgetWriter.identifier(for: "", suffix: "") == "user.widget-1")
    }
}
