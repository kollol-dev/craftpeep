import Domain
import Foundation

/// Trending models on the Hugging Face Hub, through its public API (`/api/models?sort=trendingScore`,
/// as used by Hugging Face's own client library). Each model becomes one item dated when the model was
/// created, so old models that are still trending sort as old and do not crowd the latest list.
///
/// Quantised copies and repackagings (GGUF, FP8, MLX and the like) are left out: they repeat a model
/// that is already listed. So are repositories without a task or with few likes, which are mostly
/// personal fine-tunes.
public struct HuggingFaceModelsAdapter: SourceAdapter {
    public static let minimumLikes = 100

    public init() {}

    public let accept = "application/json"

    public func parse(_ data: Data, source: Source) throws -> [RawItem] {
        let models: [Model]
        do {
            models = try JSONDecoder().decode([Model].self, from: data)
        } catch {
            throw IngestionError.malformed("unexpected Hugging Face response")
        }
        return models.compactMap { model in
            guard !model.isPrivate, let task = model.pipelineTag, (model.likes ?? 0) >= Self.minimumLikes,
                  !Self.isRepackaging(model.id) else { return nil }
            let parts = model.id.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty,
                  let url = URL(string: "https://huggingface.co/\(model.id)") else { return nil }
            let organisation = parts[0], name = parts[1]
            var details = [Self.taskName(task)]
            if let likes = model.likes { details.append("\(Self.count(likes)) likes") }
            if let downloads = model.downloads, downloads > 0 { details.append("\(Self.count(downloads)) downloads") }
            return RawItem(
                externalID: model.id,
                url: url.absoluteString,
                title: "\(name) by \(organisation), trending on Hugging Face",
                excerpt: details.joined(separator: " · "),
                author: organisation,
                publishedAt: model.createdAt.flatMap(Self.date)
            )
        }
    }

    static func isRepackaging(_ id: String) -> Bool {
        let lower = id.lowercased()
        let markers = ["gguf", "-fp8", "-fp4", "-awq", "-gptq", "-mlx", "mlx-community/", "-4bit", "-8bit",
                       "-bnb", "-exl2", "-int4", "-int8", "-onnx", "uncensored", "abliterated", "obliterated", "nvfp4", "-mxfp4"]
        return markers.contains { lower.contains($0) } || lower.hasPrefix("unsloth/")
    }

    /// Stored text, so the same in every locale: 4,872.
    static func count(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_GB")))
    }

    /// "image-text-to-text" → "Image text to text".
    static func taskName(_ task: String) -> String {
        let words = task.replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func date(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private struct Model: Decodable {
        let id: String
        let createdAt: String?
        let likes: Int?
        let downloads: Int?
        let pipelineTag: String?
        let isPrivate: Bool

        enum CodingKeys: String, CodingKey {
            case id, createdAt, likes, downloads
            case pipelineTag = "pipeline_tag"
            case isPrivate = "private"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
            likes = try container.decodeIfPresent(Int.self, forKey: .likes)
            downloads = try container.decodeIfPresent(Int.self, forKey: .downloads)
            pipelineTag = try container.decodeIfPresent(String.self, forKey: .pipelineTag)
            isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        }
    }
}
