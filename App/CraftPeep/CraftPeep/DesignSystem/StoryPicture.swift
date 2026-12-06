import Images
import SwiftUI
import WidgetRuntime

/// List or cards. A density setting still decides how much a list row shows.
enum StoryLayout: String, CaseIterable, Identifiable {
    case list, cards

    var id: String { rawValue }
    var title: String { self == .list ? "List" : "Cards" }
    var symbol: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

/// When pictures from feeds are downloaded. Loading one tells the publisher's image server your address.
enum ImageLoading: String, CaseIterable, Identifiable {
    case always, onOpen, never

    var id: String { rawValue }
    static let storageKey = "images.loading"

    var title: String {
        switch self {
        case .always: "Always"
        case .onOpen: "Only for the story I open"
        case .never: "Never"
        }
    }
}

/// How much disk the downloaded pictures may take before the least recently used are removed.
enum PictureCacheLimit: Int, CaseIterable, Identifiable {
    case small = 100, medium = 200, large = 500

    var id: Int { rawValue }
    static let storageKey = "images.diskLimitMB"
    var bytes: Int { rawValue * 1024 * 1024 }
    var title: String { "\(rawValue) MB" }

    static var current: PictureCacheLimit {
        PictureCacheLimit(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .medium
    }
}

private struct ImageStoreKey: EnvironmentKey {
    static let defaultValue: ImageStore? = nil
}

extension EnvironmentValues {
    var imageStore: ImageStore? {
        get { self[ImageStoreKey.self] }
        set { self[ImageStoreKey.self] = newValue }
    }
}

extension Color {
    /// `#RRGGBB`, or grey for anything else.
    init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0x8E8E93
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static func source(_ name: String) -> Color { Color(hex: WidgetRuntime.color(for: name)) }
}

/// A source's initial on its colour: what a story with no picture shows. Never a stock image.
struct SourceTile: View {
    let name: String
    var cornerRadius: CGFloat = Radius.small

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.source(name))
            .overlay {
                GeometryReader { proxy in
                    Text(WidgetRuntime.monogram(name))
                        .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A story's picture from its feed, shrunk to the size drawn. While loading, or when there is none,
/// the given placeholder shows instead.
struct FeedPicture<Placeholder: View>: View {
    let address: String?
    /// Longest side in points; the picture is decoded at twice this for Retina screens.
    let points: CGFloat
    /// The detail pane counts as opening the story, for the "only for the story I open" setting.
    var isOpenedStory = false
    @ViewBuilder var placeholder: () -> Placeholder

    @Environment(\.imageStore) private var store
    @AppStorage(ImageLoading.storageKey) private var loading = ImageLoading.always
    @State private var image: CGImage?

    private var allowed: Bool {
        switch loading {
        case .always: true
        case .onOpen: isOpenedStory
        case .never: false
        }
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .clipped()
        .task(id: "\(address ?? "")|\(allowed)|\(Int(points))") {
            image = nil
            guard allowed, let address, let store else { return }
            let loaded = await store.image(at: address, maxPixelSize: Int(points * 2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.animation(Motion.quick)) { image = loaded }
        }
    }
}

/// What a story without a picture shows: CraftPeep's own artwork, the same for every story, with the
/// source's tile and the story's kind in a corner so neighbouring cards can still be told apart. It is
/// clearly not a picture of the event.
struct StoryCover: View {
    let source: String
    /// SF Symbol for the story's kind, or nil when it has none.
    var symbol: String?

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack(alignment: .bottomLeading) {
                Image("CardPlaceholder")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                // Too small to read on list thumbnails and widget rows; the artwork alone is enough there.
                if side >= 80, !source.isEmpty {
                    HStack(spacing: Spacing.xs) {
                        SourceTile(name: source, cornerRadius: Radius.tile)
                            .frame(width: 18, height: 18)
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                    .padding(Spacing.xs)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                    .padding(Spacing.m)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
