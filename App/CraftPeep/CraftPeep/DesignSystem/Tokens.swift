import AppKit
import SwiftUI

/// Space between and around things. One scale; the values people actually reach for (2, 4, 6, 8, 12, 16,
/// 20) all sit on it. Values off the scale are a smell: use the nearest stop unless optical alignment
/// needs otherwise, and say why.
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 6
    static let m: CGFloat = 8
    static let l: CGFloat = 12
    static let xl: CGFloat = 16
    static let xxl: CGFloat = 20

    /// Between a label and its detail, inside one row.
    static let tight = xxs
    /// Between rows and controls in a group.
    static let row = m
    /// Between groups.
    static let block = l
    /// Around a page or sheet.
    static let page = xxl
}

/// Corner radii, from the smallest tile to the notch shelf. Nested shapes use a smaller radius than the
/// shape around them (roughly the outer radius less the padding between them).
enum Radius {
    /// Source monograms and other tiny tiles.
    static let tile: CGFloat = 4
    /// Thumbnails, chips, the widget's symbol tile and edge tabs.
    static let small: CGFloat = 6
    /// Inset panels and pictures inside cards.
    static let control: CGFloat = 8
    /// Hero pictures.
    static let picture: CGFloat = 10
    /// Story cards.
    static let card: CGFloat = 12
    /// Large story cards.
    static let largeCard: CGFloat = 14
    /// Desktop widgets.
    static let widget: CGFloat = 22
    /// The bottom corners of the notch shelf.
    static let shelf: CGFloat = 28
}

/// Timings for movement. AppKit window animations and SwiftUI share them, and every one of them checks
/// Reduce Motion through `Motion.reduced`.
enum Motion {
    /// Pictures arriving, small state changes.
    static let quick: TimeInterval = 0.15
    /// Fades in and out of windows.
    static let fade: TimeInterval = 0.18
    /// Scrolling to a selection and other in-window moves.
    static let standard: TimeInterval = 0.2
    /// Widgets popping in.
    static let popIn: TimeInterval = 0.28
    /// The notch shelf growing out of the notch.
    static let shelf: TimeInterval = 0.3
    /// Widgets gliding to new places (Tidy Up, Undo).
    static let glide: TimeInterval = 0.42

    /// Fast out, long settle: things arrive quickly and come to rest gently.
    static var settleCurve: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1) }

    /// True when the user has asked macOS to reduce motion; moves become jumps or fades.
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// A SwiftUI animation of `duration`, or none at all with Reduce Motion on.
    static func animation(_ duration: TimeInterval = standard) -> Animation? {
        reduced ? nil : .easeInOut(duration: duration)
    }
}
