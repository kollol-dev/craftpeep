import Domain
import SwiftUI

/// The fixed colours behind widget styles. Everything else in a widget uses system colours.
enum WidgetPalette {
    static let lightBackground = Color(white: 0.98)
    static let darkBackground = Color(white: 0.11)
    static let graphite = Color(white: 0.45)
}

/// How a widget is drawn, chosen per widget, in the spirit of the system's own widget styles.
enum WidgetStyle: String, CaseIterable, Identifiable {
    /// Translucent, following the Mac's light or dark appearance.
    case automatic
    case light
    case dark
    /// Mostly see-through, letting the wallpaper show.
    case clear
    /// Filled with the widget's colour.
    case tinted
    /// Liquid Glass on macOS 26 and later; the translucent material of Automatic on earlier systems.
    case glass

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        case .clear: "Clear"
        case .tinted: "Tinted"
        case .glass: "Glass"
        }
    }
}

enum WidgetTint: String, CaseIterable, Identifiable {
    case blue, indigo, purple, pink, red, orange, yellow, green, teal, graphite

    var id: String { rawValue }

    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .graphite: WidgetPalette.graphite
        }
    }
}

struct WidgetAppearance: Equatable {
    var style: WidgetStyle
    var tint: WidgetTint
    var textSize: WidgetTextScale = .standard

    static let standard = WidgetAppearance(style: .automatic, tint: .blue)

    init(style: WidgetStyle, tint: WidgetTint, textSize: WidgetTextScale = .standard) {
        self.style = style
        self.tint = tint
        self.textSize = textSize
    }

    /// Unknown stored values fall back to the defaults rather than failing.
    init(_ instance: WidgetInstance) {
        style = WidgetStyle(rawValue: instance.style) ?? .automatic
        tint = WidgetTint(rawValue: instance.tint) ?? .blue
        textSize = WidgetTextScale(stored: instance.textSize)
    }

    /// Light, dark and tinted widgets look the same whatever the Mac is set to; the others follow it.
    var colorScheme: ColorScheme? {
        switch style {
        case .light: .light
        case .dark, .tinted: .dark
        case .automatic, .clear, .glass: nil
        }
    }

    /// What the widget file's "accent" colour means here. On a tinted widget the tint is the background,
    /// so headings turn white; on a light one, yellow is deepened so it stays readable.
    var accent: Color {
        switch style {
        case .tinted: .white
        case .light where tint == .yellow: tint.color.mix(with: .black, by: 0.3)
        default: tint.color
        }
    }

    /// The style's backdrop. With Reduce Transparency on, Clear gets the same solid material as
    /// Automatic, so text never sits over the wallpaper. (System materials already turn opaque themselves;
    /// Clear's extra opacity would undo that.)
    @ViewBuilder
    func background(reduceTransparency: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.widget, style: .continuous)
        switch style {
        case .automatic:
            shape.fill(.regularMaterial)
        case .light:
            shape.fill(WidgetPalette.lightBackground)
        case .dark:
            shape.fill(WidgetPalette.darkBackground)
        case .clear:
            if reduceTransparency {
                shape.fill(.regularMaterial)
            } else {
                shape.fill(.ultraThinMaterial.opacity(0.55))
            }
        case .glass:
            if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
            }
        case .tinted:
            shape.fill(LinearGradient(
                colors: [tint.color.mix(with: .white, by: 0.12), tint.color.mix(with: .black, by: 0.22)],
                startPoint: .top, endPoint: .bottom
            ))
        }
    }
}
