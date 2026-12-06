#if DEBUG
import AppKit
import Domain
import WidgetRuntime
import WidgetSpec
import SwiftUI
import WidgetRender

/// Development aid: lets a build photograph its own windows so the UI can be checked without
/// screen-recording permission. Does nothing unless CRAFTPEEP_SNAPSHOT is set. Not compiled into Release.
///
///   open --env CRAFTPEEP_SNAPSHOT=overview,select CraftPeep.app
///
/// Options: a section name (overview, ai, news, radar, saved, source), `select` to select the first story,
/// `components` for the design system gallery, `panels` to also show Settings and the menu bar panel in plain windows so they can be captured.
/// PNGs are written to the app's Application Support/CraftPeep/snapshots.
/// Translucent chrome (sidebar, toolbar buttons) comes out blank; that is a limit of the capture.
enum DebugSnapshot {
    static func scheduleIfRequested(model: AppModel) {
        guard let value = ProcessInfo.processInfo.environment["CRAFTPEEP_SNAPSHOT"] else { return }
        let options = Set(value.split(separator: ",").map(String.init))
        Self.model = model

        Task {
            try? await Task.sleep(for: .seconds(4))
            // "refresh" fetches every source first, so stories carry what the current build stores.
            if options.contains("refresh") { await model.refresh() }
            if let section = SidebarSection.allCases.first(where: { options.contains($0.rawValue) }) {
                if section == .source {
                    // A busy source, so the list has something in it.
                    model.selectedSourceID = (model.sources.first { $0.name == "The Verge" } ?? model.sources.first)?.id
                }
                model.section = section
            }
            if options.contains("list") { model.layout = .list }
            if options.contains("cards") { model.layout = .cards }
            try? await Task.sleep(for: .seconds(1))
            if options.contains("select") {
                model.selection = model.stories.first?.id
                model.selectedRepositoryID = model.repositories.first?.id
            }
            // "usage" takes real memory readings quickly, so the App Usage graph has a line to draw.
            if options.contains("usage") {
                for _ in 0..<30 {
                    model.recordMemoryReadingForSnapshot()
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            if options.contains("tidy") {
                // Runs Tidy Up on the real widgets and writes their frames before and after to debug-tidy.txt.
                let before = model.debugWidgetLayout()
                await model.arrangeWidgets()
                try? await Task.sleep(for: .seconds(2))
                let text = "clearance \(model.iconClearance)\n-- before\n\(before)\n-- after\n\(model.debugWidgetLayout())"
                // Beside the snapshots folder, which is emptied before PNGs are written.
                try? text.write(to: URL.applicationSupportDirectory.appending(path: "CraftPeep/debug-tidy.txt"), atomically: true, encoding: .utf8)
            }
            if options.contains("notices") {
                show(ClearanceOutlineView().frame(width: 160, height: 420), title: "Clearance Outline", size: NSSize(width: 160, height: 420))
                show(TidyNoticeView(message: "2 widgets didn’t fit, so they stayed where they were."), title: "Tidy Notice", size: NSSize(width: 560, height: 90))
            }
            if options.contains("components") {
                show(ComponentGallery(), title: "Components", size: NSSize(width: 920, height: 560))
            }
            if options.contains("panels") {
                await model.loadGalleryPreviews()
                for definition in model.gallery {
                    for size in [WidgetSize.small, .medium, .large] {
                        let state = await model.preview(definition, size: size)
                        show(
                            DesktopWidgetContent(
                                state: state, name: definition.name,
                                header: WidgetHeader(title: definition.hasViewSetting ? WidgetViews.label(for: Self.defaultView(definition)) : definition.name,
                                                     symbol: definition.symbol ?? "square", options: definition.hasViewSetting ? model.widgetViewOptions : [],
                                                     selected: "overview", onSettings: {}),
                                perform: { _ in }
                            ),
                            title: "Widget \(definition.name) \(size.label)", size: size.contentSize
                        )
                    }
                }
                if let news = model.gallery.first {
                    let state = await model.preview(news, size: .medium)
                    for style in WidgetStyle.allCases {
                        let appearance = WidgetAppearance(style: style, tint: style == .tinted ? .indigo : .purple)
                        show(DesktopWidgetContent(state: state, name: news.name, appearance: appearance,
                                                  header: WidgetHeader(title: "Overview", symbol: news.symbol ?? "square", options: model.widgetViewOptions,
                                                                       selected: "overview", onSettings: {}),
                                                  perform: { _ in }),
                             title: "Style \(style.label)", size: WidgetSize.medium.contentSize)
                    }
                }
                show(WidgetSettingsView(model: model), title: "Widget Settings", size: NSSize(width: 700, height: 620))
                show(SettingsView(model: model), title: "Settings", size: NSSize(width: 640, height: 480))
                show(AlertSettingsView(model: model), title: "Alert Settings", size: NSSize(width: 700, height: 900))
                show(PulseView(model: model), title: "Pulse", size: NSSize(width: 360, height: 420))
                show(AISettingsView(model: model), title: "AI Settings", size: NSSize(width: 640, height: 640))
            }
            // Pictures load after the cards appear.
            try? await Task.sleep(for: .seconds(options.contains("refresh") ? 6 : 2))
            capture()
        }
    }

    private static var extraWindows: [NSWindow] = []

    private static weak var model: AppModel?

    private static func defaultView(_ definition: WidgetDefinition) -> String {
        if case .string(let view)? = definition.settings?.first(where: { $0.key == "view" })?.defaultValue { return view }
        return "overview"
    }

    private static func show(_ view: some View, title: String, size: NSSize) {
        // A fixed-size window with a plain hosting view. Letting the hosting controller size the
        // window from a TabView raised a layout exception.
        let hosting = NSHostingView(rootView: view
            .environment(\.imageStore, model?.images)
            .environment(\.widgetPicture, model?.widgetPictureProvider ?? WidgetPictureProvider { _, _ in AnyView(EmptyView()) }))
        hosting.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = title
        window.contentView = hosting
        window.orderFront(nil)
        extraWindows.append(window)
    }

    private static func capture() {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return }
        let directory = base.appendingPathComponent("CraftPeep/snapshots", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for (index, window) in NSApp.windows.enumerated() where window.isVisible {
            // Draw everything now: after a resize, parts not yet redrawn come out black.
            window.contentView?.layoutSubtreeIfNeeded()
            window.display()
            // The frame view includes the title bar and toolbar; contentView alone does not.
            guard let view = window.contentView?.superview ?? window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let name = "\(index)-\(window.title.isEmpty ? "untitled" : window.title).png"
            try? bitmap.representation(using: .png, properties: [:])?
                .write(to: directory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-")))
        }
    }
}
#endif
