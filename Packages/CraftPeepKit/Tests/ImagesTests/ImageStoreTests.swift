import CoreGraphics
import Foundation
import ImageIO
import Domain
import Ingestion
import Testing
import UniformTypeIdentifiers
@testable import Images

/// A fake network that serves fixed bytes and records what was asked for.
private actor FakeHTTP: HTTPClient {
    var responses: [String: Data] = [:]
    private(set) var requests: [String] = []
    private(set) var maxBytesSeen: [Int] = []
    var delay: Duration = .zero

    func serve(_ data: Data, at address: String) { responses[address] = data }
    func setDelay(_ delay: Duration) { self.delay = delay }

    nonisolated func get(_ url: URL, validators: HTTPValidators?, accept: String, maxBytes: Int, allowInsecure: Bool) async throws -> HTTPResult {
        try await record(url, maxBytes: maxBytes)
    }

    private func record(_ url: URL, maxBytes: Int) async throws -> HTTPResult {
        requests.append(url.absoluteString)
        maxBytesSeen.append(maxBytes)
        if delay > .zero { try await Task.sleep(for: delay) }
        guard let data = responses[url.absoluteString] else { throw IngestionError.httpStatus(404) }
        guard data.count <= maxBytes else { throw IngestionError.tooLarge(limitBytes: maxBytes) }
        return .ok(data: data, validators: HTTPValidators(etag: nil, lastModified: nil))
    }
}

/// A plain picture made on the spot; no real picture is stored in the repository.
private func picture(width: Int, height: Int, type: UTType = .png) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("craftpeep-images-\(UUID().uuidString)")
}

@Suite struct ImageStoreTests {
    @Test func loadsAndShrinksAPictureToTheDrawnSize() async throws {
        let http = FakeHTTP()
        await http.serve(picture(width: 1200, height: 600), at: "https://img.example/a.png")
        let store = ImageStore(http: http, directory: nil)

        let image = try #require(await store.image(at: "https://img.example/a.png", maxPixelSize: 300))
        #expect(image.width == 512)   // rounded up to the next size step, never the full 1200
        #expect(image.height == 256)
        #expect(await http.maxBytesSeen == [5 * 1024 * 1024])

        // Asked again at the same size: from memory, no second request.
        _ = await store.image(at: "https://img.example/a.png", maxPixelSize: 300)
        #expect(await http.requests.count == 1)
    }

    @Test func plainHTTPIsUpgradedAndOtherSchemesAreRefused() async throws {
        let http = FakeHTTP()
        await http.serve(picture(width: 100, height: 100), at: "https://img.example/b.png")
        let store = ImageStore(http: http, directory: nil)

        #expect(await store.image(at: "http://img.example/b.png", maxPixelSize: 100) != nil)
        #expect(await store.image(at: "file:///etc/passwd", maxPixelSize: 100) == nil)
        #expect(await store.image(at: "javascript:alert(1)", maxPixelSize: 100) == nil)
        #expect(await store.image(at: "data:image/png;base64,AAAA", maxPixelSize: 100) == nil)
        #expect(await http.requests == ["https://img.example/b.png"])
    }

    @Test func refusesThingsThatAreNotRasterPictures() async throws {
        let http = FakeHTTP()
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>"#.utf8)
        await http.serve(svg, at: "https://img.example/c.svg")
        await http.serve(Data("<html><body>Not found</body></html>".utf8), at: "https://img.example/d.jpg")
        await http.serve(Data(repeating: 0, count: 1000), at: "https://img.example/e.png")
        let store = ImageStore(http: http, directory: nil)

        #expect(await store.image(at: "https://img.example/c.svg", maxPixelSize: 100) == nil)
        #expect(await store.image(at: "https://img.example/d.jpg", maxPixelSize: 100) == nil)
        #expect(await store.image(at: "https://img.example/e.png", maxPixelSize: 100) == nil)
        // A failure is remembered for the session rather than requested on every scroll.
        _ = await store.image(at: "https://img.example/d.jpg", maxPixelSize: 100)
        #expect(await http.requests.count == 3)
    }

    @Test func refusesOversizedDownloadsAndPictures() async throws {
        let http = FakeHTTP()
        await http.serve(picture(width: 400, height: 400), at: "https://img.example/big.png")
        var limits = ImageStore.Limits()
        limits.maxPixelDimension = 300
        let store = ImageStore(http: http, directory: nil, limits: limits)
        #expect(await store.image(at: "https://img.example/big.png", maxPixelSize: 100) == nil)

        var tiny = ImageStore.Limits()
        tiny.maxBytes = 50
        let strict = ImageStore(http: http, directory: nil, limits: tiny)
        #expect(await strict.image(at: "https://img.example/big.png", maxPixelSize: 100) == nil)
    }

    @Test func picturesSurviveARelaunchOnDisk() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = FakeHTTP()
        await http.serve(picture(width: 200, height: 100, type: .jpeg), at: "https://img.example/f.jpg")

        _ = await ImageStore(http: http, directory: directory).image(at: "https://img.example/f.jpg", maxPixelSize: 200)
        let relaunched = ImageStore(http: http, directory: directory)
        #expect(await relaunched.image(at: "https://img.example/f.jpg", maxPixelSize: 200) != nil)
        #expect(await http.requests.count == 1)
        #expect(await relaunched.diskUsage() > 0)

        await relaunched.removeAll()
        #expect(await relaunched.diskUsage() == 0)
    }

    @Test func requestsForOnePictureShareOneDownload() async throws {
        let http = FakeHTTP()
        await http.serve(picture(width: 100, height: 100), at: "https://img.example/g.png")
        await http.setDelay(.milliseconds(50))
        let store = ImageStore(http: http, directory: nil)

        async let first = store.image(at: "https://img.example/g.png", maxPixelSize: 64)
        async let second = store.image(at: "https://img.example/g.png", maxPixelSize: 64)
        let results = await [first, second]
        #expect(results.allSatisfy { $0 != nil })
        #expect(await http.requests.count == 1)
    }

    @Test func diskCacheIsTrimmedOldestFirst() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = FakeHTTP()
        let data = picture(width: 300, height: 300)
        for index in 0..<4 { await http.serve(data, at: "https://img.example/\(index).png") }
        var limits = ImageStore.Limits()
        limits.diskBytes = data.count * 2
        let store = ImageStore(http: http, directory: directory, limits: limits)
        for index in 0..<4 {
            _ = await store.image(at: "https://img.example/\(index).png", maxPixelSize: 64)
            try await Task.sleep(for: .milliseconds(20))
        }
        await store.trimDisk()
        #expect(await store.diskUsage() <= data.count * 2)
        // The newest is kept.
        let keyOfNewest = ImageStore.key(URL(string: "https://img.example/3.png")!)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(keyOfNewest).path))
    }
}

@Suite struct ImageStoreHousekeepingTests {
    @Test func freeingMemoryKeepsPicturesOnDisk() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = FakeHTTP()
        await http.serve(picture(width: 200, height: 100), at: "https://img.example/h.png")
        let store = ImageStore(http: http, directory: directory)

        _ = await store.image(at: "https://img.example/h.png", maxPixelSize: 200)
        #expect(await store.memoryUsage() == 200 * 100 * 4)   // never enlarged past its own size
        await store.clearMemory()
        #expect(await store.memoryUsage() == 0)
        #expect(await store.diskUsage() > 0)
        // Back from disk, not the network.
        #expect(await store.image(at: "https://img.example/h.png", maxPixelSize: 200) != nil)
        #expect(await http.requests.count == 1)
    }

    @Test func lowerLimitTrimsAtOnceAndOldPicturesAreRemoved() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = FakeHTTP()
        let data = picture(width: 300, height: 300)
        for index in 0..<3 { await http.serve(data, at: "https://img.example/k\(index).png") }
        let store = ImageStore(http: http, directory: directory)
        for index in 0..<3 {
            _ = await store.image(at: "https://img.example/k\(index).png", maxPixelSize: 64)
            try await Task.sleep(for: .milliseconds(20))
        }
        await store.setDiskLimit(data.count)
        #expect(await store.diskLimit == data.count)
        #expect(await store.diskUsage() <= data.count)

        let freed = await store.removeUnused(since: Date().addingTimeInterval(60))
        #expect(freed > 0)
        #expect(await store.diskUsage() == 0)
    }
}
