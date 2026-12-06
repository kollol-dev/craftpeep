import AppKit
import DesktopLayout
import Domain
import SwiftUI
import WidgetRender
import WidgetSpec

/// Widgets the user has also put in the menu bar: each is an item showing the widget's symbol and its
/// short glance, and clicking it shows the whole widget in a popover. The widget on the desktop is
/// unaffected. At most `WidgetSurfaces.menuBarLimit` items, oldest first.
@MainActor
final class MenuBarWidgetController: NSObject, NSPopoverDelegate {
    private var items: [String: NSStatusItem] = [:]
    private var popover: NSPopover?
    private var popoverOwner: String?
    private weak var model: AppModel?

    func sync(model: AppModel, items widgets: [DesktopWidgetItem]) {
        self.model = model
        let wanted = Array(widgets.filter(\.instance.inMenuBar)
            .sorted { ($0.instance.createdAt, $0.id) < ($1.instance.createdAt, $1.id) }
            .prefix(WidgetSurfaces.menuBarLimit))
        let keep = Set(wanted.map(\.id))
        for (id, item) in items where !keep.contains(id) {
            if popoverOwner == id { popover?.close() }
            NSStatusBar.system.removeStatusItem(item)
            items[id] = nil
        }
        for widget in wanted {
            let item = items[widget.id] ?? makeItem(for: widget.id)
            items[widget.id] = item
            configure(item, for: widget)
        }
    }

    func removeAll() {
        popover?.close()
        for item in items.values { NSStatusBar.system.removeStatusItem(item) }
        items = [:]
    }

    private func makeItem(for id: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.identifier = NSUserInterfaceItemIdentifier(id)
        item.button?.target = self
        item.button?.action = #selector(toggle(_:))
        item.button?.imagePosition = .imageLeading
        return item
    }

    private func configure(_ item: NSStatusItem, for widget: DesktopWidgetItem) {
        guard let button = item.button else { return }
        let name = widget.definition.name
        let image = NSImage(systemSymbolName: widget.definition.symbol ?? "square.grid.2x2.fill", accessibilityDescription: name)
        image?.isTemplate = true
        button.image = image
        let glance = widget.glance ?? ""
        // Digits that change width would make the menu bar shuffle on every refresh.
        button.attributedTitle = NSAttributedString(string: glance.isEmpty ? "" : " " + glance, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        ])
        button.imagePosition = glance.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = name
        button.setAccessibilityLabel(glance.isEmpty ? name : "\(name), \(glance)")
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        guard let id = sender.identifier?.rawValue, let model,
              let widget = model.widgets.first(where: { $0.id == id }) else { return }
        if let popover, popover.isShown {
            let wasOwner = popoverOwner == id
            popover.performClose(nil)
            if wasOwner { return }
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = widget.size.contentSize
        popover.contentViewController = NSHostingController(
            rootView: DesktopWidgetView(model: model, instanceID: id)
                .environment(\.imageStore, model.images)
                .environment(\.widgetPicture, model.widgetPictureProvider)
                .frame(width: widget.size.contentSize.width, height: widget.size.contentSize.height)
        )
        self.popover = popover
        popoverOwner = id
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        popoverOwner = nil
    }
}
