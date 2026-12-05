import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Ingestion
import UniformTypeIdentifiers

/// Loads the pictures feeds offer, for drawing only. Pictures are untrusted bytes from many hosts, so:
/// https only (plain http addresses are upgraded, never followed), a size cap while downloading, raster
/// formats only (no SVG, no PDF), a cap on stated pixel dimensions before anything is decoded, and every
/// picture shrunk to the size it is drawn at. No cookies and no shared cache: requests go through the
/// same ephemeral client as feeds.
///
/// The engine never calls this; the interface asks for a picture when a card is about to appear.
public actor ImageStore {
    public struct Limits: Sendable {
        /// Largest download accepted.
        public var maxBytes = 5 * 1024 * 1024
        /// Largest width or height a picture may claim before it is decoded.
        public var maxPixelDimension = 12_000
        /// Disk cache size; the least recently used pictures are removed beyond it.
        public var diskBytes = 200 * 1024 * 1024
        /// Decoded pictures kept in memory, counted in pixels (about 4 bytes each).
        public var memoryPixels = 40_000_000

        public init() {}
    }

    /// Raster formats ImageIO decodes that feeds actually use.
    static let allowedTypes: Set<String> = [
        UTType.jpeg.identifier, UTType.png.identifier, UTType.gif.identifier, UTType.webP.identifier,
        UTType.heic.identifier, "public.avif", UTType.tiff.identifier
    ]

    static let accept = "image/avif,image/webp,image/png,image/jpeg,image/gif;q=0.8"

    private let http: any HTTPClient
    private let directory: URL?
    private var limits: Limits

    private var memory: [String: CGImage] = [:]
    private var memoryOrder: [String] = []
    private var memoryPixels = 0
    private var inFlight: [String: Task<Data?, Never>] = [:]
    /// Addresses that failed this session, so a broken picture is not requested on every scroll.
    private var failed: Set<String> = []
    private var writesSinceTrim = 0

    /// `directory` holds downloaded pictures between launches; nil keeps them in memory only.
    public init(http: any HTTPClient, directory: URL?, limits: Limits = Limits()) {
        self.http = http
        self.directory = directory
        self.limits = limits
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    /// The picture at `address`, at most `maxPixelSize` on its longer side, or nil if it cannot be
    /// loaded safely. Never throws: a missing picture is drawn as the source tile instead.
    public func image(at address: String, maxPixelSize: Int) async -> CGImage? {
        guard let url = Self.secureURL(address) else { return nil }
        let key = Self.key(url)
        let size = max(16, min(maxPixelSize, 4096))
        let memoryKey = "\(key)@\(Self.bucket(size))"
        if let cached = memory[memoryKey] {
            touch(memoryKey)
            return cached
        }
        guard !failed.contains(key) else { return nil }

        guard let data = await bytes(for: url, key: key),
              let image = Self.decode(data, maxPixelSize: Self.bucket(size), limits: limits) else {
            failed.insert(key)
            removeFromDisk(key)
            return nil
        }
        remember(image, as: memoryKey)
        return image
    }

    /// Bytes held by decoded pictures in memory (four per pixel).
    public func memoryUsage() -> Int { memoryPixels * 4 }

    /// The disk cache's current limit in bytes.
    public var diskLimit: Int { limits.diskBytes }

    /// Changes the disk cache's limit and trims to it at once.
    public func setDiskLimit(_ bytes: Int) {
        limits.diskBytes = max(bytes, 0)
        trimDisk()
    }

    /// Frees decoded pictures held in memory. Pictures on disk stay, so they come back without a download.
    public func clearMemory() {
        memory = [:]
        memoryOrder = []
        memoryPixels = 0
        failed = []
    }

    /// Deletes pictures on disk not used since `date`. Returns how many bytes were freed.
    @discardableResult
    public func removeUnused(since date: Date) -> Int {
        var freed = 0
        for file in Self.files(in: directory) where file.used < date {
            if (try? FileManager.default.removeItem(at: file.url)) != nil { freed += file.size }
        }
        return freed
    }

    /// Removes every stored picture, from memory and disk.
    public func removeAll() {
        clearMemory()
        guard let directory else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        files.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// Bytes on disk, for the settings screen.
    public func diskUsage() -> Int {
        Self.files(in: directory).reduce(0) { $0 + $1.size }
    }

    // MARK: - Fetching

    private func bytes(for url: URL, key: String) async -> Data? {
        if let file = directory?.appendingPathComponent(key), let data = try? Data(contentsOf: file) {
            // Marks it recently used, for trimming.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return data
        }
        if let running = inFlight[key] { return await running.value }

        let http = self.http
        let maxBytes = limits.maxBytes
        let task = Task<Data?, Never> {
            guard case .ok(let data, _)? = try? await http.get(
                url, validators: nil, accept: Self.accept, maxBytes: maxBytes, allowInsecure: false
            ) else { return nil }
            return data
        }
        inFlight[key] = task
        let data = await task.value
        inFlight[key] = nil

        if let data, Self.isAllowedImage(data), let file = directory?.appendingPathComponent(key) {
            try? data.write(to: file, options: .atomic)
            writesSinceTrim += 1
            if writesSinceTrim >= 25 {
                writesSinceTrim = 0
                trimDisk()
            }
        }
        return data
    }

    private func removeFromDisk(_ key: String) {
        guard let file = directory?.appendingPathComponent(key) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    /// Deletes the least recently used files until the cache is within its limit.
    public func trimDisk() {
        var files = Self.files(in: directory)
        var total = files.reduce(0) { $0 + $1.size }
        guard total > limits.diskBytes else { return }
        files.sort { $0.used < $1.used }
        for file in files where total > limits.diskBytes {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private static func files(in directory: URL?) -> [(url: URL, size: Int, used: Date)] {
        guard let directory else { return [] }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }

    // MARK: - Memory

    private func remember(_ image: CGImage, as key: String) {
        memory[key] = image
        memoryOrder.append(key)
        memoryPixels += image.width * image.height
        while memoryPixels > limits.memoryPixels, memoryOrder.count > 1 {
            let oldest = memoryOrder.removeFirst()
            if let removed = memory.removeValue(forKey: oldest) {
                memoryPixels -= removed.width * removed.height
            }
        }
    }

    private func touch(_ key: String) {
        if let index = memoryOrder.firstIndex(of: key) {
            memoryOrder.remove(at: index)
            memoryOrder.append(key)
        }
    }

    // MARK: - Checks and decoding

    /// An https address for the picture. Plain http is upgraded rather than followed; anything else is refused.
    static func secureURL(_ address: String) -> URL? {
        guard address.count <= 2048, var components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(), let host = components.host, !host.isEmpty
        else { return nil }
        switch scheme {
        case "https": break
        case "http": components.scheme = "https"
        default: return nil
        }
        return components.url
    }

    static func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Sizes are rounded up to a few steps so a picture is decoded a handful of times, not once per layout.
    static func bucket(_ size: Int) -> Int {
        for step in [64, 128, 256, 512, 768, 1024, 1600, 2048] where size <= step { return step }
        return 4096
    }

    static func isAllowedImage(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String? else { return false }
        return allowedTypes.contains(type)
    }

    /// Decodes only an allowed raster format, only after checking its stated size, and straight to a
    /// thumbnail, so a hostile file never gets a full-size bitmap.
    static func decode(_ data: Data, maxPixelSize: Int, limits: Limits) -> CGImage? {
        guard data.count <= limits.maxBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?, allowedTypes.contains(type),
              CGImageSourceGetCount(source) >= 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              width <= limits.maxPixelDimension, height <= limits.maxPixelDimension
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixelSize, max(width, height))
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
