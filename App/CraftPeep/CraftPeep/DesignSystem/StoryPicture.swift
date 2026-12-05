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
    var cornerRadius: CGFloat = 6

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
            withAnimation(.easeOut(duration: 0.15)) { image = loaded }
        }
    }
}

/// What a story without a picture shows: a cover made from the source's colour, a pattern that is
/// always the same for the same story, the story's kind and the source's name. Never a stock image,
/// so it cannot be mistaken for a picture of the event.
struct StoryCover: View {
    let source: String
    /// SF Symbol for the story's kind; a newspaper when it has none.
    var symbol: String?
    /// Picks the pattern, so neighbouring covers differ.
    var seed: Int64 = 0
    /// Drops the name on covers too small to read it.
    var showsName = false

    var body: some View {
        let colour = Color.source(source)
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [colour, colour.mix(with: .black, by: 0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    Self.pattern(seed: seed, in: size, context: &context)
                }
                .blendMode(.overlay)
                Image(systemName: symbol ?? "newspaper")
                    .font(.system(size: side * 0.34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsName, side >= 80, !source.isEmpty {
                    Text(source)
                        .font(.system(size: max(10, min(side * 0.09, 14)), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .padding(side * 0.07)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Diagonal stripes, rings or dots, chosen and spaced by the seed.
    private static func pattern(seed: Int64, in size: CGSize, context: inout GraphicsContext) {
        var generator = SeededGenerator(seed: UInt64(bitPattern: seed))
        let style = Int.random(in: 0..<3, using: &generator)
        let step = CGFloat.random(in: 14...26, using: &generator)
        let shade = GraphicsContext.Shading.color(.white.opacity(0.22))
        switch style {
        case 0:
            var path = Path()
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += step
            }
            context.stroke(path, with: shade, lineWidth: step * 0.3)
        case 1:
            let centre = CGPoint(x: size.width * CGFloat.random(in: 0.6...1, using: &generator), y: 0)
            var radius = step
            while radius < size.width + size.height {
                context.stroke(Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)),
                               with: shade, lineWidth: 2)
                radius += step
            }
        default:
            var y: CGFloat = step / 2
            var row = 0
            while y < size.height {
                var x: CGFloat = row.isMultiple(of: 2) ? step / 2 : step
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: shade)
                    x += step
                }
                y += step * 0.8
                row += 1
            }
        }
    }
}

/// A small, stable random generator so a story's cover pattern never changes between launches.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
