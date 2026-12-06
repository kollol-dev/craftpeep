import AppKit
import SwiftUI

/// The surface every story card sits on: the control background, a continuous corner and a hairline
/// edge that strengthens under the pointer. Selection draws the accent edge, which goes grey when the
/// window is not frontmost, as AppKit's own selection does. With Increase Contrast the edge is darker.
private struct CardSurface: ViewModifier {
    let radius: CGFloat
    let isSelected: Bool
    let isHovering: Bool

    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorSchemeContrast) private var contrast

    private var edge: Color {
        if isSelected { return appearsActive ? .accentColor : Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        let base = contrast == .increased ? 0.4 : 0.08
        return Color.primary.opacity(isHovering ? base + 0.1 : base)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(shape)
            .overlay { shape.strokeBorder(edge, lineWidth: isSelected ? 2 : 1) }
            .contentShape(shape)
    }
}

extension View {
    /// Draws the view as a story card. Pass `isHovering` from the card's own `onHover`.
    func cardSurface(radius: CGFloat = Radius.card, isSelected: Bool, isHovering: Bool = false) -> some View {
        modifier(CardSurface(radius: radius, isSelected: isSelected, isHovering: isHovering))
    }
}
