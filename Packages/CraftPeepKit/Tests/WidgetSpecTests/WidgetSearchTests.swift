import Foundation
import Testing
@testable import WidgetSpec

@Suite struct WidgetSearchTests {
    private func widget(_ id: String, _ name: String, _ description: String = "", from: String? = nil, setting: String? = nil) throws -> WidgetDefinition {
        var object: [String: Any] = ["spec": "0.2", "id": id, "name": name, "description": description, "version": "1.0.0",
                                     "view": ["default": ["type": "text", "text": "x"]]]
        if let from { object["data"] = ["d": ["type": "query", "from": from]] }
        if let setting { object["settings"] = [["key": "k", "type": "boolean", "label": setting]] }
        return try WidgetSpecLoader.decode(JSONSerialization.data(withJSONObject: object))
    }

    @Test func namesRankAboveDescriptionsAndEveryWordMustMatch() throws {
        let list = [
            try widget("com.a.news", "News List", "Headlines from your sources.", from: "stories"),
            try widget("com.a.top", "Top Story", "The single most important news.", from: "stories"),
            try widget("com.a.repos", "Rising Repositories", "Fast-growing GitHub projects.", from: "repositories"),
            try widget("user.saved-1", "Saved for later", "Stories you kept.", from: "stories", setting: "Show pictures"),
        ]
        #expect(WidgetSearch.rank("news", in: list).map(\.id) == ["com.a.news", "com.a.top", "user.saved-1"])
        #expect(WidgetSearch.rank("github", in: list).map(\.id) == ["com.a.repos"])
        #expect(WidgetSearch.rank("rep", in: list).map(\.id) == ["com.a.repos"])
        #expect(WidgetSearch.rank("top news", in: list).map(\.id) == ["com.a.top"])
        #expect(WidgetSearch.rank("pictures", in: list).map(\.id) == ["user.saved-1"])
        #expect(WidgetSearch.rank("weather", in: list).isEmpty)
        #expect(WidgetSearch.rank("  ", in: list).map(\.id) == list.map(\.id))
    }

    @Test func ignoresCaseAndAccents() throws {
        let list = [try widget("user.cafe-1", "Café Corner")]
        #expect(WidgetSearch.rank("CAFE", in: list).count == 1)
    }
}
