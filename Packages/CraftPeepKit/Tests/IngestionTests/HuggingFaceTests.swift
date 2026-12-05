import Domain
import Foundation
import Testing
@testable import Ingestion

@Suite struct HuggingFaceTests {
    @Test func keepsNewOriginalModelsAndDropsCopiesAndPersonalRepos() throws {
        let items = try HuggingFaceModelsAdapter().parse(fixture("huggingface-trending.json"), source: makeSource(kind: .huggingFace))
        #expect(items.map(\.externalID) == ["northwind/Orion-3-35B", "tessera/Granite-Doc-2B"])
        let orion = try #require(items.first)
        #expect(orion.title == "Orion-3-35B by northwind, trending on Hugging Face")
        #expect(orion.url == "https://huggingface.co/northwind/Orion-3-35B")
        #expect(orion.excerpt == "Image text to text · 4,872 likes · 120,345 downloads")
        #expect(orion.publishedAt == ISO8601DateFormatter().date(from: "2026-12-03T09:15:00Z"))
        #expect(items[1].publishedAt == ISO8601DateFormatter().date(from: "2026-11-23T08:00:00Z"))
    }

    @Test func anythingElseIsMalformed() {
        #expect(throws: IngestionError.self) {
            try HuggingFaceModelsAdapter().parse(Data("<html>".utf8), source: makeSource(kind: .huggingFace))
        }
    }
}

@Suite struct HuggingFaceRepackagingTests {
    @Test(arguments: ["Example/Model-35B-OBLITERATED", "someone/Model-7B-NVFP4", "lab/Model-20B-MXFP4", "x/Model-abliterated-v2"])
    func modifiedCopiesAreSkipped(_ id: String) {
        #expect(HuggingFaceModelsAdapter.isRepackaging(id))
    }

    @Test(arguments: ["Example/Model-35B-A3B", "lab/Strata-8B", "org/flux-2"])
    func originalsAreKept(_ id: String) {
        #expect(!HuggingFaceModelsAdapter.isRepackaging(id))
    }
}
