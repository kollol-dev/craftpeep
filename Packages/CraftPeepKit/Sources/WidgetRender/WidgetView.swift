import Charts
import SwiftUI
import WidgetSpec

/// Draws a picture reference at a size. The host supplies it, since only the host may load pictures.
public struct WidgetPictureProvider: Sendable {
    public let draw: @MainActor @Sendable (_ reference: String, _ points: CGFloat) -> AnyView

    public init(draw: @escaping @MainActor @Sendable (_ reference: String, _ points: CGFloat) -> AnyView) {
        self.draw = draw
    }

    static let placeholder = WidgetPictureProvider { _, _ in AnyView(Rectangle().fill(.quaternary)) }
}

private struct WidgetPictureKey: EnvironmentKey {
    static let defaultValue = WidgetPictureProvider.placeholder
}

private struct WidgetTextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    public var widgetPicture: WidgetPictureProvider {
        get { self[WidgetPictureKey.self] }
        set { self[WidgetPictureKey.self] = newValue }
    }

    /// How much larger or smaller than usual a widget's text is drawn; 1 is the usual size.
    public var widgetTextScale: CGFloat {
        get { self[WidgetTextScaleKey.self] }
        set { self[WidgetTextScaleKey.self] = newValue }
    }
}

/// macOS's sizes for the text styles widgets use, so text can be scaled from them. At a scale of 1 the
/// result matches the text style itself.
enum WidgetTextMetrics {
    static func pointSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        default: 10 // footnote, caption, caption2
        }
    }
}

/// Draws a render tree with native SwiftUI views. It cannot fetch, evaluate or run anything;
/// actions are handed to the host.
public struct WidgetView: View {
    private let node: RenderNode
    private let accent: Color
    private let onAction: (RenderAction) -> Void

    /// `accent` is what the "accent" colour token means for this widget.
    public init(node: RenderNode, accent: Color = .accentColor, onAction: @escaping (RenderAction) -> Void) {
        self.node = node
        self.accent = accent
        self.onAction = onAction
    }

    public var body: some View {
        NodeView(node: node, accent: accent, onAction: onAction)
    }
}

private struct NodeView: View {
    let node: RenderNode
    let accent: Color
    let onAction: (RenderAction) -> Void
    @Environment(\.widgetPicture) private var picture
    @Environment(\.widgetTextScale) private var textScale

    var body: some View {
        styled
    }

    @ViewBuilder
    private var styled: some View {
        let view = content
            .frame(width: node.width.map { CGFloat($0) }, height: node.height.map { CGFloat($0) })
            .padding(CGFloat(node.padding ?? 0))
            .background(node.background.map { $0.style(accent: accent) } ?? AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: CGFloat(node.radius ?? 0)))
        if let action = node.action, node.kind != .button {
            Button { onAction(action) } label: { view.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            view
        }
    }

    @ViewBuilder
    private var content: some View {
        switch node.kind {
        case .vstack where node.lazy:
            LazyVStack(alignment: horizontal, spacing: node.spacing.map { CGFloat($0) }) { children }
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        case .vstack:
            VStack(alignment: horizontal, spacing: node.spacing.map { CGFloat($0) }) { children }
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        case .image:
            // The frame decides the size and the picture fills it, cropped; it never sizes the frame itself.
            Color.clear
                .frame(width: node.width.map { CGFloat($0) }, height: CGFloat(node.height ?? 120))
                .frame(maxWidth: node.width == nil ? .infinity : nil)
                .overlay { picture.draw(node.picture ?? "", CGFloat(max(node.width ?? 360, node.height ?? 0))) }
                .clipShape(RoundedRectangle(cornerRadius: CGFloat(node.radius ?? 0), style: .continuous))
                .accessibilityHidden(true)
        case .hstack:
            // Pictures have no text baseline; a row with one lines up along the top instead.
            HStack(alignment: node.children.contains { $0.kind == .image } ? .top : .firstTextBaseline,
                   spacing: node.spacing.map { CGFloat($0) }) { rowChildren }
        case .zstack:
            ZStack(alignment: frameAlignment) { children }
        case .chart:
            ChartNodeView(node: node, accent: accent)
        case .spacer:
            // Takes only what the text beside it does not need, so labels are not cut short for empty space.
            Spacer(minLength: 6)
                .layoutPriority(-1)
        case .divider:
            Divider()
        case .text:
            Text(node.text ?? "")
                .font(font)
                .foregroundStyle(node.color?.style(accent: accent) ?? AnyShapeStyle(.primary))
                .lineLimit(node.lines)
                .multilineTextAlignment(textAlignment)
                .frame(maxWidth: .infinity, alignment: frameAlignment)
        case .icon:
            Image(systemName: node.symbol ?? "questionmark")
                .font(font)
                .foregroundStyle(node.color?.style(accent: accent) ?? AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
        case .badge:
            Text(node.text ?? "")
                .font(.system(size: WidgetTextMetrics.pointSize(.caption2) * textScale, weight: .semibold, design: .rounded))
                .foregroundStyle(node.color?.style(accent: accent) ?? AnyShapeStyle(.secondary))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(node.background.map { $0.style(accent: accent) } ?? AnyShapeStyle(.quaternary), in: Capsule())
                .lineLimit(1)
        case .button:
            Button(node.text ?? "") {
                if let action = node.action { onAction(action) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    /// A row's children. What follows a spacer (a value, a badge) keeps its natural width, and the
    /// text before it takes what is left, rather than both being cut to half the row.
    @ViewBuilder
    private var rowChildren: some View {
        let firstSpacer = node.children.firstIndex { $0.kind == .spacer }
        ForEach(Array(node.children.enumerated()), id: \.offset) { index, child in
            if let firstSpacer, index > firstSpacer {
                NodeView(node: child, accent: accent, onAction: onAction)
                    .fixedSize(horizontal: true, vertical: false)
            } else {
                NodeView(node: child, accent: accent, onAction: onAction)
            }
        }
    }

    @ViewBuilder
    private var children: some View {
        ForEach(Array(node.children.enumerated()), id: \.offset) { _, child in
            NodeView(node: child, accent: accent, onAction: onAction)
        }
    }

    private var font: Font {
        let style: Font.TextStyle = switch node.size {
        case .caption: .caption
        case .title: .title3
        case .display: .largeTitle
        case .body, nil: .callout
        }
        let weight: Font.Weight = switch node.weight {
        case .light: .light
        case .medium: .medium
        case .bold: .bold
        case .regular, nil: .regular
        }
        let design: Font.Design = switch node.design {
        case "rounded": .rounded
        case "serif": .serif
        case "monospaced": .monospaced
        default: .default
        }
        return .system(size: WidgetTextMetrics.pointSize(style) * textScale, weight: weight, design: design)
    }

    private var horizontal: HorizontalAlignment {
        switch node.align {
        case .center: .center
        case .trailing: .trailing
        case .leading, nil: .leading
        }
    }

    private var frameAlignment: Alignment {
        switch node.align {
        case .center: .center
        case .trailing: .trailing
        case .leading, nil: .leading
        }
    }

    private var textAlignment: TextAlignment {
        switch node.align {
        case .center: .center
        case .trailing: .trailing
        case .leading, nil: .leading
        }
    }
}

extension RenderColor {
    /// Primary and secondary are hierarchical, so the host decides what they look like (white on a
    /// tinted widget, for example) without the widget file knowing.
    func style(accent: Color) -> AnyShapeStyle {
        switch self {
        case .primary: AnyShapeStyle(.primary)
        case .secondary: AnyShapeStyle(.secondary)
        case .accent: AnyShapeStyle(accent)
        case .positive: AnyShapeStyle(Color.green)
        case .negative: AnyShapeStyle(Color.red)
        case .rgb(let red, let green, let blue): AnyShapeStyle(Color(red: red, green: green, blue: blue))
        }
    }
}

/// A small chart of one series, oldest value first. No axes: a widget shows the figures it needs as text.
private struct ChartNodeView: View {
    let node: RenderNode
    let accent: Color

    private var tint: Color {
        switch node.color {
        case .positive: .green
        case .negative: .red
        case .secondary: .secondary
        case .primary: .primary
        case .accent, nil: accent
        case .rgb(let red, let green, let blue): Color(red: red, green: green, blue: blue)
        }
    }

    private var points: [(index: Int, value: Double)] {
        node.series.enumerated().map { ($0.offset, $0.element) }
    }

    /// The vertical range, padded so a nearly flat line does not fill the chart edge to edge.
    private var range: ClosedRange<Double> {
        let low = node.series.min() ?? 0
        let high = node.series.max() ?? 1
        let pad = max((high - low) * 0.15, abs(high) * 0.02, 0.5)
        return (node.chartStyle == .columns ? min(low, 0) : low - pad)...(high + pad)
    }

    var body: some View {
        Chart(points, id: \.index) { point in
            switch node.chartStyle {
            case .columns:
                BarMark(x: .value("Reading", point.index), y: .value("Value", point.value))
                    .foregroundStyle(tint.gradient)
            case .area:
                AreaMark(x: .value("Reading", point.index), yStart: .value("Base", range.lowerBound), yEnd: .value("Value", point.value))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Reading", point.index), y: .value("Value", point.value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .interpolationMethod(.monotone)
            case .line, .sparkline:
                LineMark(x: .value("Reading", point.index), y: .value("Value", point.value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: node.chartStyle == .sparkline ? 1.5 : 2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: range)
        .chartXScale(domain: 0...max(node.series.count - 1, 1))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: CGFloat(node.height ?? 60))
        .accessibilityLabel("Chart of \(node.series.count) readings, from \(Int(node.series.first ?? 0)) to \(Int(node.series.last ?? 0))")
    }
}
