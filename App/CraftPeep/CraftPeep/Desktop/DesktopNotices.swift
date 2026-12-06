import AppKit
import DesktopLayout
import SwiftUI

/// Outlines the strip kept clear for desktop icons on the main display while its width is being changed
/// in Settings, so it can be matched to where the icons are. Fades a moment after the last change.
final class IconClearanceOutline {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(width: CGFloat) {
        hideTask?.cancel()
        guard width > 0, let screen = NSScreen.screens.first else { hide(); return }
        // Exactly what the layout keeps clear: the visible frame less the area widgets may use.
        let visible = screen.visibleFrame
        let usable = DesktopLayout.usable(visible, clearingRight: width)
        let frame = NSRect(x: usable.maxX, y: visible.minY, width: visible.maxX - usable.maxX, height: visible.height)
        let panel = self.panel ?? DesktopNoticePanel.make(level: DesktopNoticePanel.aboveIcons)
        if self.panel == nil { panel.contentView = NSHostingView(rootView: ClearanceOutlineView()) }
        self.panel = panel
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        guard let panel else { return }
        DesktopNoticePanel.fadeOut(panel)
    }
}

struct ClearanceOutlineView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(Color.accentColor.opacity(0.12))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            }
            .overlay(alignment: .top) {
                Text("Kept clear for desktop icons")
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, Spacing.xs)
                    .background(.regularMaterial, in: Capsule())
                    .padding(Spacing.m)
            }
            .padding(Spacing.s)
    }
}

/// A short note at the top of the main display after Tidy Up, when some widgets fitted nowhere.
final class TidyNotice {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(leftover: Int) {
        hideTask?.cancel()
        guard let screen = NSScreen.screens.first else { return }
        let text = leftover == 1
            ? "1 widget didn’t fit, so it stayed where it was."
            : "\(leftover) widgets didn’t fit, so they stayed where they were."
        let host = NSHostingView(rootView: TidyNoticeView(message: text))
        let size = host.fittingSize
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - Spacing.xl,
                           width: size.width, height: size.height)
        let panel = self.panel ?? DesktopNoticePanel.make(level: .floating)
        self.panel = panel
        panel.contentView = host
        panel.setFrame(frame, display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let panel = self?.panel else { return }
            DesktopNoticePanel.fadeOut(panel)
        }
    }
}

struct TidyNoticeView: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(message).font(.callout.weight(.semibold))
            Text("Make some widgets smaller, or keep less space clear for icons in Settings → Widgets.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.l)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .padding(Spacing.s)
    }
}

/// Click-through, borderless panels for the two notices above.
private enum DesktopNoticePanel {
    /// Just above Finder's icons, where widgets themselves sit.
    static let aboveIcons = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    static func make(level: NSWindow.Level) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }

    static func fadeOut(_ panel: NSPanel) {
        guard !Motion.reduced else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.fade
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { if panel.alphaValue == 0 { panel.orderOut(nil) } }
        }
    }
}
