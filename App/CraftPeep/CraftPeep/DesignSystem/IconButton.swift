import SwiftUI

/// The one round, symbol-only button: remove crosses, card actions and widget footer actions. The
/// clickable area is a few points larger than the circle drawn. `help` doubles as the accessibility label,
/// so every icon button says what it does.
struct IconButton: View {
    enum Size {
        /// 24 pt circle, 28 pt to click. Cards and settings.
        case regular
        /// 20 pt circle, 24 pt to click. Dense chrome such as a widget's footer.
        case compact

        var diameter: CGFloat { self == .regular ? 24 : 20 }
        var font: Font { self == .regular ? .callout.weight(.semibold) : .caption.weight(.semibold) }
    }

    enum Fill {
        /// Over pictures and busy backgrounds.
        case material
        /// On plain surfaces.
        case subtle
        /// Floating over the corner of something, such as the cross that removes a widget.
        case floating
    }

    let symbol: String
    let help: String
    var size: Size = .regular
    var fill: Fill = .material
    /// A fuller accessibility label than `help`, when the button needs to say what it acts on.
    var label: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(size.font)
                .imageScale(.small)
        }
        .buttonStyle(IconButtonStyle(size: size, fill: fill))
        .help(help)
        .accessibilityLabel(label ?? help)
    }
}

/// Draws an `IconButton`. Like AppKit's own borderless buttons it answers the pointer: the circle
/// brightens under it and darkens while pressed. With Increase Contrast every circle gets an edge.
private struct IconButtonStyle: ButtonStyle {
    let size: IconButton.Size
    let fill: IconButton.Fill

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let highContrast = contrast == .increased
        configuration.label
            .foregroundStyle(fill == .subtle && !hovering ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .frame(width: size.diameter, height: size.diameter)
            .background(background, in: Circle())
            .overlay {
                if configuration.isPressed {
                    Circle().fill(.primary.opacity(0.12))
                } else if hovering {
                    Circle().fill(.primary.opacity(0.06))
                }
            }
            .overlay {
                if fill == .floating || highContrast {
                    Circle().strokeBorder(.primary.opacity(highContrast ? 0.45 : 0.15))
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(fill == .floating ? 0.2 : 0), radius: 1.5, y: 0.5)
            .opacity(isEnabled ? 1 : 0.45)
            .padding(Spacing.xxs)
            .contentShape(Circle())
            .onHover { hovering = $0 && isEnabled }
    }

    private var background: AnyShapeStyle {
        fill == .subtle ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(.regularMaterial)
    }
}
