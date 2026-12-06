import AppKit
import DesktopLayout
import Domain
import SwiftUI
import WidgetRender
import WidgetSpec

/// The shelf that opens from the notch. On each display with a notch, an invisible window exactly the size
/// of the notch waits for the pointer; resting on it or clicking it opens a black shelf joined to the notch
/// with the chosen widgets side by side, which closes when the pointer leaves. The notch is dead space in
/// the menu bar, so the waiting window takes no clicks from anything else. It watches only the pointer
/// over CraftPeep's own windows, which needs no permission.
@MainActor
final class NotchShelfController {
    private struct Display {
        let screen: NSScreen
        let notch: CGRect
        let trigger: NSPanel
    }

    private var displays: [Display] = []
    private var shelf: NSPanel?
    private var shelfScreen: NSScreen?
    private var items: [DesktopWidgetItem] = []
    private weak var model: AppModel?
    private var openTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var observingScreens = false

    /// Above the menu bar, so the shelf can join the notch.
    private static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
    private static let restDelay: Duration = .milliseconds(150)

    var hasNotch: Bool { NSScreen.screens.contains { Self.notch(of: $0) != nil } }

    func sync(model: AppModel, items widgets: [DesktopWidgetItem]) {
        self.model = model
        items = Array(widgets.filter(\.instance.inNotch)
            .sorted { ($0.instance.createdAt, $0.id) < ($1.instance.createdAt, $1.id) }
            .prefix(WidgetSurfaces.notchLimit))
        observeScreens()
        if items.isEmpty || !model.notchShelfEnabled {
            close(animated: false)
            removeTriggers()
            return
        }
        if displays.isEmpty || displays.contains(where: { !NSScreen.screens.contains($0.screen) }) {
            rebuildTriggers()
        }
        // An open shelf follows changes to its widgets.
        if let screen = shelfScreen, shelf != nil {
            close(animated: false)
            show(on: screen, animated: false)
        }
    }

    /// Opens the shelf on the first display with a notch, as if the pointer had rested there.
    func open() {
        guard let display = displays.first else { return }
        show(on: display.screen, animated: true)
    }

    // MARK: Triggers

    /// Where the notch is on `screen`, in global coordinates, if it has one.
    static func notch(of screen: NSScreen) -> CGRect? {
        func global(_ area: CGRect?) -> CGRect? {
            guard let area else { return nil }
            // Reported relative to the screen on some systems and globally on others; accept both.
            let frame = screen.frame
            return frame.contains(CGPoint(x: area.midX, y: area.midY)) ? area : area.offsetBy(dx: frame.minX, dy: frame.minY)
        }
        return NotchShelf.notch(left: global(screen.auxiliaryTopLeftArea), right: global(screen.auxiliaryTopRightArea))
    }

    private func rebuildTriggers() {
        removeTriggers()
        for screen in NSScreen.screens {
            guard let notch = Self.notch(of: screen) else { continue }
            let trigger = makePanel(frame: notch)
            let view = PointerView(frame: NSRect(origin: .zero, size: notch.size))
            view.onEnter = { [weak self] in self?.scheduleOpen(on: screen) }
            view.onExit = { [weak self] in self?.openTask?.cancel() }
            view.onClick = { [weak self] in self?.show(on: screen, animated: true) }
            trigger.contentView = view
            trigger.orderFrontRegardless()
            displays.append(Display(screen: screen, notch: notch, trigger: trigger))
        }
    }

    private func removeTriggers() {
        for display in displays { display.trigger.orderOut(nil) }
        displays = []
    }

    private func observeScreens() {
        guard !observingScreens else { return }
        observingScreens = true
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let model = self.model else { return }
                self.close(animated: false)
                self.removeTriggers()
                self.sync(model: model, items: model.widgets)
            }
        }
    }

    private func scheduleOpen(on screen: NSScreen) {
        openTask?.cancel()
        openTask = Task { [weak self] in
            try? await Task.sleep(for: Self.restDelay)
            guard !Task.isCancelled else { return }
            self?.show(on: screen, animated: true)
        }
    }

    // MARK: Shelf

    /// Widgets in the shelf are drawn small or medium; a large one is shown at medium.
    private static func shelfSize(_ item: DesktopWidgetItem) -> WidgetSize {
        item.size == .large ? .medium : item.size
    }

    private func show(on screen: NSScreen, animated: Bool) {
        closeTask?.cancel()
        guard shelf == nil, let model, !items.isEmpty,
              let notch = displays.first(where: { $0.screen == screen })?.notch else { return }
        let sizes: [CGSize] = items.map { Self.shelfSize($0).contentSize }
        let frame = NotchShelf.frame(notch: notch, sizes: sizes, in: screen.frame)
        let panel = makePanel(frame: frame)
        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let host = NSHostingView(rootView: NotchShelfView(
            model: model, items: items.map { ($0.id, Self.shelfSize($0)) }, notchHeight: notch.height
        )
            .environment(\.imageStore, model.images)
            .environment(\.widgetPicture, model.widgetPictureProvider))
        host.frame = content.bounds
        host.autoresizingMask = [.width, .height]
        content.addSubview(host)
        panel.contentView = content
        shelf = panel
        shelfScreen = screen
        watchPointer(shelf: panel, frame: frame, notch: notch)

        guard animated else { panel.orderFrontRegardless(); return }
        if Self.reduceMotion {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.18; panel.animator().alphaValue = 1 }
        } else {
            // Grows down and out of the notch.
            panel.setFrame(notch, display: false)
            panel.alphaValue = 0.6
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = 1
            }
        }
    }

    /// Checks ten times a second, only while the shelf is open, where the pointer is, and closes the shelf
    /// once it has been away long enough. Not while a mouse button is down, so a menu opened from a widget
    /// in the shelf is not pulled out from under the pointer.
    private func watchPointer(shelf panel: NSPanel, frame: CGRect, notch: CGRect) {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            let opened = ContinuousClock.now
            var visited = false
            var awaySince: ContinuousClock.Instant?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.shelf === panel else { return }
                let pointer = NSEvent.mouseLocation
                let over = frame.contains(pointer) || notch.contains(pointer) || NSEvent.pressedMouseButtons != 0
                if over {
                    visited = true
                    awaySince = nil
                } else if awaySince == nil {
                    awaySince = .now
                }
                let seconds = { (duration: Duration) in Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18 }
                let outside = awaySince.map { seconds(ContinuousClock.now - $0) } ?? 0
                if NotchShelf.shouldClose(openFor: seconds(ContinuousClock.now - opened), visited: visited, outsideFor: outside) {
                    self.close(animated: true)
                    return
                }
            }
        }
    }

    private func close(animated: Bool) {
        openTask?.cancel()
        closeTask?.cancel()
        guard let panel = shelf else { return }
        shelf = nil
        shelfScreen = nil
        guard animated else { panel.orderOut(nil); return }
        let notch = displays.first { $0.screen.frame.intersects(panel.frame) }?.notch
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
            if let notch, !Self.reduceMotion { panel.animator().setFrame(notch, display: true) }
        } completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = Self.level
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Reports the pointer coming, going and clicking.
private final class PointerView: NSView {
    var onEnter: () -> Void = {}
    var onExit: () -> Void = {}
    var onClick: () -> Void = {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onEnter() }
    override func mouseExited(with event: NSEvent) { onExit() }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The shelf itself: black, joined to the notch at the top, rounded at the bottom, with the widgets below
/// the notch.
private struct NotchShelfView: View {
    let model: AppModel
    let items: [(id: String, size: WidgetSize)]
    let notchHeight: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: NotchShelf.gap) {
            ForEach(items, id: \.id) { item in
                DesktopWidgetView(model: model, instanceID: item.id)
                    .frame(width: item.size.contentSize.width, height: item.size.contentSize.height)
            }
        }
        .padding(.top, notchHeight + NotchShelf.padding)
        .padding([.horizontal, .bottom], NotchShelf.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28, style: .continuous)
                .fill(.black)
        )
        .environment(\.colorScheme, .dark)
    }
}
