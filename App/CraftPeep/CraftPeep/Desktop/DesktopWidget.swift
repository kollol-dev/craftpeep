import AppKit
import DesktopLayout
import Domain
import SwiftUI
import WidgetBuilder
import WidgetRender
import WidgetRuntime
import WidgetSpec

/// What a desktop widget is showing. Every state is drawn; none is a blank box.
enum DesktopWidgetState: Equatable {
    case loading
    /// `unread` counts unread stories shown, for the header badge.
    case ready(RenderNode, asOf: Date?, unread: Int)
    case empty(String)
    case failed(String)
}

/// One widget on the desktop: where and how the user set it up, what it is, and what it shows now.
struct DesktopWidgetItem: Identifiable, Equatable {
    var instance: WidgetInstance
    let definition: WidgetDefinition
    var state: DesktopWidgetState
    /// The short text for the menu bar, if the widget declares one.
    var glance: String? = nil

    var id: String { instance.id }
    var size: WidgetSize { WidgetSize(rawValue: instance.size) ?? .medium }
    var keepsOnTop: Bool { instance.layer == "top" }
    /// Click Through applies only to a widget kept on top; on the desktop it would just be unreachable.
    var clicksThrough: Bool { keepsOnTop && instance.clickThrough }
    /// The edge the widget is docked to. Widgets shown on every display are never docked.
    var dockedSide: DockSide? {
        instance.displays == "all" ? nil : instance.docked.flatMap(DockSide.init(rawValue:))
    }
    var appearance: WidgetAppearance { WidgetAppearance(instance) }
}

// MARK: - Appearance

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
        case .graphite: Color(white: 0.45)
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

    @ViewBuilder
    var background: some View {
        let shape = RoundedRectangle(cornerRadius: DesktopWidgetContent.cornerRadius, style: .continuous)
        switch style {
        case .automatic:
            shape.fill(.regularMaterial)
        case .light:
            shape.fill(Color(white: 0.98))
        case .dark:
            shape.fill(Color(white: 0.11))
        case .clear:
            shape.fill(.ultraThinMaterial.opacity(0.55))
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

extension WidgetSize {
    var contentSize: NSSize {
        switch self {
        case .small: NSSize(width: 300, height: 190)
        case .medium: NSSize(width: 340, height: 400)
        case .large: NSSize(width: 380, height: 620)
        }
    }

    var label: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }
}

/// A widget the AI builder suggested, waiting for the user to accept or discard it.
struct WidgetSuggestion: Equatable {
    let proposal: WidgetProposal
    let definition: WidgetDefinition
    let preview: DesktopWidgetState
    /// The widget this would change, when the request was an edit.
    let replacing: String?
}

/// Owns the desktop-level windows: one per widget, or one per widget and display when the widget is
/// shown on all displays. These are ordinary AppKit windows placed just above the desktop icons and below
/// every normal window; they are not system (WidgetKit) widgets.
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    /// Which widget a window shows, and on which display when it is one of several copies.
    private struct PanelKey: Hashable {
        let instanceID: String
        let display: String?
    }

    private var panels: [PanelKey: NSPanel] = [:]
    private var sizes: [PanelKey: WidgetSize] = [:]
    private var lastItems: [DesktopWidgetItem] = []
    private weak var model: AppModel?
    private var screenObserver: NSObjectProtocol?
    /// A pending settle per window, restarted by every move so a drag is left alone until it ends.
    private var settleTasks: [PanelKey: Task<Void, Never>] = [:]
    /// Set while this controller moves windows itself, so those moves are not treated as drags.
    private var movingProgrammatically = false
    /// Where every window was before the last Arrange, for Undo Arrange.
    private var beforeArrange: [PanelKey: NSPoint] = [:] {
        didSet { if beforeArrange.isEmpty != oldValue.isEmpty { onUndoArrangeChange?(!beforeArrange.isEmpty) } }
    }
    /// Told when Undo Arrange becomes available or stops being available.
    var onUndoArrangeChange: ((Bool) -> Void)?

    /// Widgets cannot be dragged while locked.
    var locked = false {
        didSet { for panel in panels.values { panel.isMovableByWindowBackground = !locked } }
    }

    /// Hidden widgets keep their windows, just off screen.
    var hidden = false {
        didSet {
            guard hidden != oldValue else { return }
            applyVisibility()
        }
    }

    /// The tab on the screen edge for each docked widget, by widget.
    private var tabs: [String: NSPanel] = [:]
    /// Recent horizontal positions of each window being dragged, to tell a flick from a placement.
    private var moveSamples: [PanelKey: [(time: TimeInterval, x: CGFloat)]] = [:]

    var canUndoArrange: Bool { !beforeArrange.isEmpty }

    /// Watches the pointer while any widget lets clicks through, to fade that widget as it comes near.
    private var fadeTimer: Timer?

    func sync(model: AppModel, items: [DesktopWidgetItem]) {
        self.model = model
        lastItems = items
        observeScreens()
        let screens = NSScreen.screens.compactMap { screen in Self.identifier(of: screen).map { (screen, $0) } }

        var wanted: [(PanelKey, DesktopWidgetItem, NSScreen?)] = []
        for item in items {
            if item.instance.displays == "all", !screens.isEmpty {
                wanted += screens.map { (PanelKey(instanceID: item.id, display: $0.1), item, $0.0) }
            } else {
                wanted.append((PanelKey(instanceID: item.id, display: nil), item, nil))
            }
        }

        let keep = Set(wanted.map(\.0))
        for (key, panel) in panels where !keep.contains(key) {
            panel.orderOut(nil)
            panels[key] = nil
            sizes[key] = nil
            settleTasks.removeValue(forKey: key)?.cancel()
            beforeArrange[key] = nil
        }
        for (index, (key, item, screen)) in wanted.enumerated() {
            if let panel = panels[key] {
                if sizes[key] != item.size {
                    // Keep the top-left corner where the user put it when the size changes.
                    let top = panel.frame.maxY
                    movingProgrammatically = true
                    panel.setContentSize(item.size.contentSize)
                    panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
                    movingProgrammatically = false
                    // A bigger widget may now cover a neighbour.
                    settle(key, after: .zero)
                }
            } else {
                let origin = screen.map { Self.origin(for: item.instance, size: item.size.contentSize, on: $0, display: key.display ?? "") }
                    ?? Self.origin(for: item.instance, size: item.size.contentSize, index: index)
                let panel = makePanel(model: model, item: item, origin: origin)
                panels[key] = panel
            }
            sizes[key] = item.size
            if let panel = panels[key] { applyLayer(of: item, to: panel) }
        }
        applyVisibility()
        updateFadeTimer()
    }

    // MARK: Visibility and docking

    /// Shows, hides or docks every window to match the widgets and the Hide All state, and keeps a tab on
    /// the edge for each docked widget.
    private func applyVisibility() {
        let items = Dictionary(lastItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var wantedTabs: Set<String> = []
        var appearing: [NSPanel] = []
        for (key, panel) in panels {
            guard let item = items[key.instanceID] else { continue }
            if key.display == nil, let side = item.dockedSide {
                wantedTabs.insert(item.id)
                if panel.isVisible { slideOff(panel, side: side) }
                if !hidden { showTab(for: item, side: side, panel: panel) }
            } else if hidden {
                panel.orderOut(nil)
            } else if !panel.isVisible {
                if let tab = tabs[item.id] {
                    // Coming back from the edge: slide in from where the tab is.
                    slideIn(panel, to: home(of: item, size: panel.frame.size), from: tab)
                } else {
                    appearing.append(panel)
                }
            }
        }
        reveal(appearing)
        for (id, tab) in tabs where !wantedTabs.contains(id) || hidden {
            tab.orderOut(nil)
            if !wantedTabs.contains(id) { tabs[id] = nil }
        }
    }

    /// Windows mid-way through appearing or gliding into place; their animated moves are not drags.
    private var animating: Set<ObjectIdentifier> = []

    /// Brings widgets on screen one after another, top-right first: each fades in and rises a little.
    /// With Reduce Motion on they only fade.
    private func reveal(_ list: [NSPanel]) {
        let ordered = list.sorted { a, b in
            a.frame.maxY != b.frame.maxY ? a.frame.maxY > b.frame.maxY : a.frame.maxX > b.frame.maxX
        }
        let rise: CGFloat = Self.reduceMotion ? 0 : 10
        var steps: [() -> Void] = []
        for panel in ordered {
            let target = panel.frame.origin
            animating.insert(ObjectIdentifier(panel))
            panel.alphaValue = 0
            movingProgrammatically = true
            panel.setFrameOrigin(NSPoint(x: target.x, y: target.y - rise))
            movingProgrammatically = false
            panel.orderFront(nil)
            steps.append { [weak self] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.28
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                    if rise > 0 { panel.animator().setFrameOrigin(target) }
                } completionHandler: {
                    MainActor.assumeIsolated {
                        self?.animating.remove(ObjectIdentifier(panel))
                        // Make sure it ends exactly where it belongs.
                        if panel.frame.origin != target {
                            self?.movingProgrammatically = true
                            panel.setFrameOrigin(target)
                            self?.movingProgrammatically = false
                        }
                    }
                }
            }
        }
        Self.runStaggered(steps[...], interval: 0.07)
    }

    /// Runs each step `interval` after the previous one actually ran. Chaining, rather than scheduling every
    /// step up front, keeps the gaps when the main thread is busy laying out new windows: up-front deadlines
    /// all fall due during the stall and fire together.
    private static func runStaggered(_ steps: ArraySlice<() -> Void>, interval: TimeInterval) {
        guard let first = steps.first else { return }
        DispatchQueue.main.async {
            first()
            let rest = steps.dropFirst()
            guard !rest.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + interval) { runStaggered(rest, interval: interval) }
        }
    }

    /// Where a docked widget comes back to: its stored position, or the top-right of the main display.
    private func home(of item: DesktopWidgetItem, size: NSSize) -> NSPoint {
        Self.origin(for: item.instance, size: size, index: 0)
    }

    private func slideOff(_ panel: NSPanel, side: DockSide) {
        guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { panel.orderOut(nil); return }
        move(panel, to: DesktopLayout.offscreenFrame(for: panel.frame, side: side, in: visible).origin, animate: !Self.reduceMotion)
        panel.orderOut(nil)
    }

    private func slideIn(_ panel: NSPanel, to home: NSPoint, from tab: NSPanel) {
        let side: DockSide = tab.frame.midX < (tab.screen?.frame.midX ?? 0) ? .left : .right
        let visible = (tab.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let target = NSRect(origin: home, size: panel.frame.size)
        movingProgrammatically = true
        panel.setFrame(DesktopLayout.offscreenFrame(for: target, side: side, in: visible), display: false)
        movingProgrammatically = false
        panel.orderFront(nil)
        move(panel, to: home, animate: !Self.reduceMotion)
    }

    private func showTab(for item: DesktopWidgetItem, side: DockSide, panel: NSPanel) {
        let size = panel.frame.size
        let homeFrame = NSRect(origin: home(of: item, size: size), size: size)
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(homeFrame) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let frame = DesktopLayout.tabFrame(for: homeFrame, side: side, in: visible)
        let tab = tabs[item.id] ?? makeTab()
        tabs[item.id] = tab
        tab.contentView = NSHostingView(rootView: DockTabView(
            name: item.definition.name, side: side, tint: item.appearance.tint.color
        ) { [weak self] in
            guard let self else { return }
            Task { await self.model?.undockWidget(item.id) }
        })
        tab.level = item.keepsOnTop ? .floating : Self.desktopLevel
        tab.setFrame(frame, display: true)
        tab.orderFront(nil)
    }

    private func makeTab() -> NSPanel {
        let tab = NSPanel(contentRect: NSRect(origin: .zero, size: DesktopLayout.tabSize),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        tab.isReleasedWhenClosed = false
        tab.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        tab.isOpaque = false
        tab.backgroundColor = .clear
        tab.hasShadow = true
        tab.hidesOnDeactivate = false
        return tab
    }

    /// Takes every widget window and tab off screen and forgets them, so the next sync places each one
    /// afresh. Used by Reset Widgets.
    func removeAllWindows() {
        for task in settleTasks.values { task.cancel() }
        settleTasks = [:]
        for panel in panels.values { panel.orderOut(nil) }
        for tab in tabs.values { tab.orderOut(nil) }
        panels = [:]
        sizes = [:]
        tabs = [:]
        moveSamples = [:]
        beforeArrange = [:]
    }

    /// Docks a widget from its menu, as a flick would.
    func dock(_ instanceID: String, side: DockSide) async {
        let key = PanelKey(instanceID: instanceID, display: nil)
        guard let panel = panels[key], let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let home = DesktopLayout.homeFrame(for: panel.frame, in: visible)
        slideOff(panel, side: side)
        await model?.widgetDocked(instanceID, side: side, home: home.origin)
    }

    /// Edges of a display that do not border another display, where a widget can be docked.
    private static func openSides(of screen: NSScreen) -> Set<DockSide> {
        var sides = Set(DockSide.allCases)
        for other in NSScreen.screens where other != screen {
            let overlapsVertically = other.frame.maxY > screen.frame.minY && other.frame.minY < screen.frame.maxY
            guard overlapsVertically else { continue }
            if abs(other.frame.maxX - screen.frame.minX) < 1 { sides.remove(.left) }
            if abs(other.frame.minX - screen.frame.maxX) < 1 { sides.remove(.right) }
        }
        return sides
    }

    /// Sideways speed over the last part of a drag, in points per second.
    private func releaseSpeed(_ key: PanelKey) -> CGFloat {
        guard let samples = moveSamples[key], let last = samples.last else { return 0 }
        let recent = samples.filter { last.time - $0.time <= 0.12 }
        guard let first = recent.first, last.time - first.time > 0.01 else { return 0 }
        return (last.x - first.x) / CGFloat(last.time - first.time)
    }

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Desktop widgets sit just above the desktop icons; widgets kept on top float above other windows,
    /// including full-screen apps, on every Space.
    private func applyLayer(of item: DesktopWidgetItem, to panel: NSPanel) {
        if item.keepsOnTop {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        } else {
            panel.level = Self.desktopLevel
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
        panel.ignoresMouseEvents = item.clicksThrough
        if !item.clicksThrough { panel.alphaValue = 1 }
    }

    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    /// Polls the pointer ten times a second, only while some widget lets clicks through. Needs no
    /// permission, unlike watching mouse events system-wide.
    private func updateFadeTimer() {
        let throughKeys = Set(lastItems.filter(\.clicksThrough).map(\.id))
        guard !throughKeys.isEmpty else {
            fadeTimer?.invalidate()
            fadeTimer = nil
            return
        }
        guard fadeTimer == nil else { return }
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fadeNearPointer() }
        }
    }

    private func fadeNearPointer() {
        let pointer = NSEvent.mouseLocation
        let through = Set(lastItems.filter(\.clicksThrough).map(\.id))
        for (key, panel) in panels where through.contains(key.instanceID) {
            let near = panel.frame.insetBy(dx: -24, dy: -24).contains(pointer)
            let target: CGFloat = near ? 0.12 : 1
            if abs(panel.alphaValue - target) > 0.01 {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.18
                    panel.animator().alphaValue = target
                }
            }
        }
    }

    /// Displays come and go (a laptop docked or a projector unplugged); copies follow them.
    private func observeScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let model = self.model else { return }
                self.sync(model: model, items: self.lastItems)
            }
        }
    }

    private func makePanel(model: AppModel, item: DesktopWidgetItem, origin: NSPoint) -> NSPanel {
        let size = item.size.contentSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        // On every Space, left alone by Mission Control, and not part of window cycling.
        applyLayer(of: item, to: panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = !locked
        panel.contentView = NSHostingView(
            rootView: DesktopWidgetView(model: model, instanceID: item.id)
                .environment(\.imageStore, model.images)
                .environment(\.widgetPicture, model.widgetPictureProvider)
        )
        panel.setFrameOrigin(origin)
        panel.delegate = self
        return panel
    }

    func windowDidMove(_ notification: Notification) {
        guard !movingProgrammatically, let moved = notification.object as? NSPanel,
              !animating.contains(ObjectIdentifier(moved)),
              let key = panels.first(where: { $0.value === moved })?.key else { return }
        // A drag moves the window many times; snapping waits until the mouse is up and it has stopped.
        beforeArrange = [:]
        let now = ProcessInfo.processInfo.systemUptime
        moveSamples[key, default: []].append((now, moved.frame.midX))
        moveSamples[key]?.removeAll { now - $0.time > 0.3 }
        settle(key, after: .milliseconds(180))
    }

    /// Snaps a window into place once it has stopped moving, then stores where it ended up.
    private func settle(_ key: PanelKey, after delay: Duration) {
        settleTasks[key]?.cancel()
        settleTasks[key] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            while NSEvent.pressedMouseButtons != 0 {
                try? await Task.sleep(for: .milliseconds(60))
            }
            guard !Task.isCancelled, let self, let panel = self.panels[key] else { return }
            self.settleTasks[key] = nil
            let speed = self.releaseSpeed(key)
            self.moveSamples[key] = nil
            let screen = panel.screen ?? NSScreen.main
            // Flicked off an edge, or dragged more than half past it: dock instead of snapping.
            if key.display == nil, !self.locked, let screen,
               let side = DesktopLayout.dockSide(for: panel.frame, velocityX: speed, in: screen.visibleFrame,
                                                 openSides: Self.openSides(of: screen)) {
                let home = DesktopLayout.homeFrame(for: panel.frame, in: screen.visibleFrame)
                self.slideOff(panel, side: side)
                await self.model?.widgetDocked(key.instanceID, side: side, home: home.origin)
                return
            }
            if let screen {
                let others = self.panels
                    .filter { $0.key != key && $0.value.isVisible && $0.value.screen == screen }
                    .map(\.value.frame)
                let target = DesktopLayout.settle(panel.frame, among: others, in: screen.visibleFrame)
                if target != panel.frame { self.move(panel, to: target.origin, animate: true) }
            }
            await self.model?.widgetMoved(key.instanceID, to: panel.frame.origin, display: key.display)
        }
    }

    private func move(_ panel: NSPanel, to origin: NSPoint, animate: Bool) {
        movingProgrammatically = true
        panel.setFrame(NSRect(origin: origin, size: panel.frame.size), display: true, animate: animate)
        movingProgrammatically = false
    }

    /// Lays every display's widgets out in a grid from its top-right corner, remembering where they were.
    func arrange() async {
        // Widgets still popping in would be moved back to where they were appearing; let them finish.
        for _ in 0..<40 where !animating.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
        var before: [PanelKey: NSPoint] = [:]
        var moves: [(PanelKey, NSPanel, NSPoint)] = []
        let visible = panels.filter { $0.value.isVisible }
        let byScreen = Dictionary(grouping: visible) { $0.value.screen ?? NSScreen.main }
        for (screen, entries) in byScreen {
            guard let screen else { continue }
            let frames = entries.map(\.value.frame)
            for (entry, frame) in zip(entries, DesktopLayout.arrange(frames, in: screen.visibleFrame)) {
                before[entry.key] = entry.value.frame.origin
                moves.append((entry.key, entry.value, frame.origin))
            }
        }
        glide(moves.map { ($0.1, $0.2) })
        for (key, _, origin) in moves {
            await model?.widgetMoved(key.instanceID, to: origin, display: key.display)
        }
        beforeArrange = before
    }

    /// Puts every window back where it was before the last Arrange.
    func undoArrange() async {
        let before = beforeArrange
        beforeArrange = [:]
        let moves = before.compactMap { key, origin in panels[key].map { (key, $0, origin) } }
        glide(moves.map { ($0.1, $0.2) })
        for (key, _, origin) in moves {
            await model?.widgetMoved(key.instanceID, to: origin, display: key.display)
        }
    }

    /// Moves windows to new places together, each starting a moment after the one before, top-right first,
    /// so a tidy-up reads as one motion. Nothing waits for it. With Reduce Motion on they jump.
    private func glide(_ moves: [(NSPanel, NSPoint)]) {
        let ordered = moves
            .filter { $0.0.frame.origin != $0.1 }
            .sorted { a, b in
                a.1.y != b.1.y ? a.1.y > b.1.y : a.1.x > b.1.x
            }
        guard !Self.reduceMotion else {
            for (panel, origin) in ordered { move(panel, to: origin, animate: false) }
            return
        }
        var steps: [() -> Void] = []
        for (panel, target) in ordered {
            animating.insert(ObjectIdentifier(panel))
            steps.append { [weak self] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.42
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                    panel.animator().setFrame(NSRect(origin: target, size: panel.frame.size), display: true)
                } completionHandler: {
                    MainActor.assumeIsolated {
                        self?.animating.remove(ObjectIdentifier(panel))
                        if panel.frame.origin != target {
                            self?.move(panel, to: target, animate: false)
                        }
                    }
                }
            }
        }
        Self.runStaggered(steps[...], interval: 0.04)
    }

    /// A display's lasting identifier, so a copy returns to the same place when that display does.
    static func identifier(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The saved position if it is still on a connected screen; otherwise the top-right of the main
    /// screen, stepped down and left for each further widget so new ones do not hide each other.
    static func origin(for instance: WidgetInstance, size: NSSize, index: Int) -> NSPoint {
        if let x = instance.x, let y = instance.y {
            let frame = NSRect(x: x, y: y, width: size.width, height: size.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame.insetBy(dx: 40, dy: 40)) }) {
                return frame.origin
            }
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let step = CGFloat(index % 6) * 28
        return NSPoint(x: visible.maxX - size.width - 24 - step, y: visible.maxY - size.height - 24 - step)
    }

    /// Where a copy goes on one display: where the user put it on that display, or else the same distance
    /// from the top-right corner as the widget's own position on its display.
    static func origin(for instance: WidgetInstance, size: NSSize, on screen: NSScreen, display: String) -> NSPoint {
        let visible = screen.visibleFrame
        if let saved = instance.placements[display], saved.count == 2 {
            let frame = NSRect(x: saved[0], y: saved[1], width: size.width, height: size.height)
            if visible.intersects(frame.insetBy(dx: 40, dy: 40)) { return frame.origin }
        }
        var fromRight: CGFloat = 24, fromTop: CGFloat = 24
        if let x = instance.x, let y = instance.y,
           let home = NSScreen.screens.first(where: { $0.visibleFrame.contains(NSPoint(x: x + size.width / 2, y: y + size.height / 2)) }) {
            fromRight = max(0, home.visibleFrame.maxX - CGFloat(x) - size.width)
            fromTop = max(0, home.visibleFrame.maxY - CGFloat(y) - size.height)
        }
        let x = min(max(visible.minX, visible.maxX - size.width - fromRight), visible.maxX - size.width)
        let y = min(max(visible.minY, visible.maxY - size.height - fromTop), visible.maxY - size.height)
        return NSPoint(x: x, y: y)
    }
}

/// What the frame around a widget shows at the top: its symbol, its title and, for widgets that can show
/// different lists, a menu to switch between them.
struct WidgetHeader {
    var title: String
    var symbol: String
    /// Empty for widgets with nothing to switch.
    var options: [(id: String, label: String)] = []
    var selected: String?
    var onSelect: (String) -> Void = { _ in }
    var onSettings: (() -> Void)?
}

/// A widget on the desktop, with a menu for the things a user does to it.
struct DesktopWidgetView: View {
    let model: AppModel
    let instanceID: String
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let item = model.widgets.first { $0.id == instanceID }
        DesktopWidgetContent(
            state: item?.state ?? .loading,
            name: item?.definition.name ?? "Widget",
            appearance: item?.appearance ?? .standard,
            header: item.map(header)
        ) { model.perform($0) }
            .contextMenu {
                if let item, item.definition.hasViewSetting {
                    Menu("Show") {
                        ForEach(model.widgetViewOptions, id: \.id) { option in
                            Toggle(option.label, isOn: Binding(
                                get: { item.currentView == option.id },
                                set: { if $0 { Task { await model.setWidgetSetting(instanceID, key: "view", value: .string(option.id)) } } }
                            ))
                        }
                    }
                }
                Menu("Appearance") {
                    ForEach(WidgetStyle.allCases) { style in
                        Toggle(style.label, isOn: Binding(
                            get: { item?.appearance.style == style },
                            set: { if $0 { Task { await model.setWidgetAppearance(instanceID, style: style) } } }
                        ))
                    }
                }
                Menu("Colour") {
                    ForEach(WidgetTint.allCases) { tint in
                        Toggle(tint.label, isOn: Binding(
                            get: { item?.appearance.tint == tint },
                            set: { if $0 { Task { await model.setWidgetAppearance(instanceID, tint: tint) } } }
                        ))
                    }
                }
                Menu("Show On") {
                    Toggle("This Display", isOn: Binding(
                        get: { item?.instance.displays != "all" },
                        set: { if $0 { Task { await model.setWidgetDisplays(instanceID, all: false) } } }
                    ))
                    Toggle("All Displays", isOn: Binding(
                        get: { item?.instance.displays == "all" },
                        set: { if $0 { Task { await model.setWidgetDisplays(instanceID, all: true) } } }
                    ))
                }
                Menu("Size") {
                    ForEach([WidgetSize.small, .medium, .large], id: \.self) { size in
                        Toggle(size.label, isOn: Binding(
                            get: { item?.size == size },
                            set: { if $0 { Task { await model.setWidgetSize(instanceID, size) } } }
                        ))
                    }
                }
                Menu("Text Size") {
                    ForEach(WidgetTextScale.allCases) { textSize in
                        Toggle(textSize.label, isOn: Binding(
                            get: { item?.appearance.textSize == textSize },
                            set: { if $0 { Task { await model.setWidgetTextSize(instanceID, textSize) } } }
                        ))
                    }
                }
                Toggle("Show in Menu Bar", isOn: Binding(
                    get: { item?.instance.inMenuBar == true },
                    set: { on in Task { await model.setWidgetInMenuBar(instanceID, on) } }
                ))
                .disabled(!model.canShowWidget(instanceID, inMenuBar: true))
                .badge(model.isNew(.menuBarWidgets) ? Text("NEW") : nil)
                if model.hasNotch {
                    Toggle("Show in Notch", isOn: Binding(
                        get: { item?.instance.inNotch == true },
                        set: { on in Task { await model.setWidgetInNotch(instanceID, on) } }
                    ))
                    .disabled(!model.canShowWidget(instanceID, inMenuBar: false))
                    .badge(model.isNew(.notchShelf) ? Text("NEW") : nil)
                }
                Toggle("Keep on Top", isOn: Binding(
                    get: { item?.keepsOnTop == true },
                    set: { on in Task { await model.setWidgetKeepsOnTop(instanceID, on) } }
                ))
                Toggle("Click Through", isOn: Binding(
                    get: { item?.clicksThrough == true },
                    set: { on in Task { await model.setWidgetClicksThrough(instanceID, on) } }
                ))
                .disabled(item?.keepsOnTop != true)
                .help("Clicks reach the window behind, and the widget fades as the pointer comes near. Turn it off from the Widgets menu.")
                if item?.instance.displays != "all" {
                    Menu("Dock to Edge") {
                        Button("Left") { Task { await model.dockWidget(instanceID, side: .left) } }
                        Button("Right") { Task { await model.dockWidget(instanceID, side: .right) } }
                    }
                }
                Button("Widget Settings…") { showSettings() }
                Divider()
                WidgetCanvasMenu(model: model)
                Divider()
                Button("Remove from Desktop", role: .destructive) {
                    Task { await model.removeWidget(instanceID) }
                }
            }
    }

    private func showSettings() {
        NSApp.activate()
        openSettings()
    }

    private func header(_ item: DesktopWidgetItem) -> WidgetHeader {
        let symbol = item.definition.symbol ?? "square.grid.2x2.fill"
        guard item.definition.hasViewSetting else {
            return WidgetHeader(title: item.definition.name, symbol: symbol, onSettings: showSettings)
        }
        return WidgetHeader(
            title: WidgetViews.label(for: item.currentView),
            symbol: item.currentView.hasPrefix("folder:") ? "folder.fill" : symbol,
            options: model.widgetViewOptions,
            selected: item.currentView,
            onSelect: { id in Task { await model.setWidgetSetting(instanceID, key: "view", value: .string(id)) } },
            onSettings: showSettings
        )
    }
}

extension WidgetDefinition {
    /// Widgets whose file declares a "view" setting can be switched between lists from their header.
    var hasViewSetting: Bool { settings?.contains { $0.key == "view" } == true }
}

extension DesktopWidgetItem {
    var currentView: String {
        if case .string(let view)? = instance.settings["view"], !view.isEmpty { return view }
        // Otherwise the list the widget file starts on: Saved for Read Later, a folder for New Models.
        if case .string(let view)? = definition.settings?.first(where: { $0.key == "view" })?.defaultValue, !view.isEmpty { return view }
        return "overview"
    }
}

/// On a coloured background the system's label colours are translucent and wash out; use solid white
/// and two steps of it instead.
private struct TintedText: ViewModifier {
    let isTinted: Bool

    func body(content: Content) -> some View {
        if isTinted {
            content.foregroundStyle(.white, .white.opacity(0.8), .white.opacity(0.62))
        } else {
            content
        }
    }
}

/// Draws a widget inside the standard frame: header, content and footer. Used on the desktop and for previews.
struct DesktopWidgetContent: View {
    /// The system's widgets use a large, continuous corner; matching it is most of what makes one feel native.
    static let cornerRadius: CGFloat = 22

    let state: DesktopWidgetState
    let name: String
    var appearance: WidgetAppearance = .standard
    var header: WidgetHeader?
    let perform: (RenderAction) -> Void

    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let header { headerBar(header) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
                .mask(fadeAtBottom)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdrop }
        .clipShape(shape)
        .overlay(shape.strokeBorder(edgeHighlight, lineWidth: 1))
        .modifier(TintedText(isTinted: appearance.style == .tinted))
        .environment(\.colorScheme, appearance.colorScheme ?? systemScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(header?.title ?? name) widget")
    }

    // MARK: Frame

    /// The style's background, with a soft glow of the widget's colour from the top corner.
    @ViewBuilder
    private var backdrop: some View {
        ZStack {
            appearance.background
            switch appearance.style {
            case .tinted:
                LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
            case .light:
                RadialGradient(colors: [appearance.tint.color.opacity(0.10), .clear], center: .topLeading, startRadius: 0, endRadius: 280)
            default:
                RadialGradient(colors: [appearance.tint.color.opacity(0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 300)
            }
        }
    }

    /// A light top edge and a faint lower one, which reads as glass rather than a flat card.
    private var edgeHighlight: LinearGradient {
        let top: Color = appearance.style == .light ? .black.opacity(0.06) : .white.opacity(appearance.style == .tinted ? 0.35 : 0.16)
        let bottom: Color = appearance.style == .light ? .black.opacity(0.10) : .white.opacity(0.04)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    /// Long lists fade out instead of being cut off mid-line.
    private var fadeAtBottom: LinearGradient {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func headerBar(_ header: WidgetHeader) -> some View {
        HStack(spacing: 9) {
            iconTile(header.symbol)
            if header.options.isEmpty {
                Text(header.title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(1)
            } else {
                Menu {
                    ForEach(header.options, id: \.id) { option in
                        Button {
                            header.onSelect(option.id)
                        } label: {
                            if option.id == header.selected { Label(option.label, systemImage: "checkmark") } else { Text(option.label) }
                        }
                        if option.id == "saved", header.options.count > 4 { Divider() }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(header.title)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                .help("Choose what this widget shows")
                .accessibilityLabel("Showing \(header.title). Choose what this widget shows")
            }
            Spacer(minLength: 4)
            if case .ready(_, _, let unread) = state, unread > 0 {
                Text("\(unread) new")
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .foregroundStyle(appearance.style == .tinted ? appearance.tint.color : .white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(appearance.style == .tinted ? AnyShapeStyle(.white) : AnyShapeStyle(appearance.accent.gradient), in: Capsule())
                    .accessibilityLabel("\(unread) unread")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 2)
    }

    /// A small app-icon-like tile: the widget's colour with a white symbol.
    private func iconTile(_ symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(appearance.style == .tinted
                  ? AnyShapeStyle(.white.opacity(0.22))
                  : AnyShapeStyle(LinearGradient(colors: [appearance.tint.color.mix(with: .white, by: 0.15), appearance.tint.color.mix(with: .black, by: 0.15)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)))
            .frame(width: 24, height: 24)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .shadow(color: appearance.tint.color.opacity(appearance.style == .tinted ? 0 : 0.35), radius: 3, y: 1)
            .accessibilityHidden(true)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready(let node, _, _):
            // Longer lists scroll; rows and their pictures are made only as they come into view.
            ScrollView(.vertical) {
                WidgetView(node: node, accent: appearance.accent, onAction: perform)
                    .environment(\.widgetTextScale, appearance.textSize.scale)
                    .padding(.bottom, 30)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            // The last visible row fades out, so a row cut by the edge reads as "more below", not as broken.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
            }
        case .empty(let text):
            message(text, symbol: "tray")
        case .failed(let reason):
            message(reason, symbol: "exclamationmark.triangle")
        }
    }

    private func message(_ text: String, symbol: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Freshness is always stated, and old data says that it is old. Refresh and Settings sit beside it.
    private var footer: some View {
        HStack(spacing: 10) {
            if case .ready(_, let asOf, _) = state {
                let stale = asOf.map { $0.timeIntervalSinceNow < -8 * 3600 } ?? true
                Text(asOf.map { (stale ? "Not updated since " : "Updated ") + $0.relative } ?? "Never updated")
                    .font(.system(.caption2, design: .rounded, weight: .medium))
                    .foregroundStyle(stale ? .secondary : .tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            footerButton("arrow.clockwise", help: "Refresh") { perform(.refresh) }
            if let onSettings = header?.onSettings {
                footerButton("gearshape", help: "Widget settings", action: onSettings)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .padding(.top, 4)
    }

    private func footerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .background(.quaternary.opacity(0.6), in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The tab a docked widget leaves on the edge of the display. Clicking it brings the widget back.
private struct DockTabView: View {
    let name: String
    let side: DockSide
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            // Rounded only on the side facing into the screen.
            let shape = side == .left
                ? UnevenRoundedRectangle(bottomTrailingRadius: 7, topTrailingRadius: 7, style: .continuous)
                : UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, style: .continuous)
            Image(systemName: side == .left ? "chevron.compact.right" : "chevron.compact.left")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: DesktopLayout.tabSize.width, height: DesktopLayout.tabSize.height)
                .background(tint.opacity(hovering ? 1 : 0.8).gradient, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Show \(name)")
        .accessibilityLabel("Show \(name)")
    }
}
