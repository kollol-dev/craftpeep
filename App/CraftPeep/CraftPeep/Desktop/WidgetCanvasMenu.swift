import DesktopLayout
import SwiftUI
import WidgetSpec

/// The commands that act on all desktop widgets at once. The same items appear in a widget's right-click
/// menu, the Widgets menu in the menu bar and the menu bar item's popover.
struct WidgetCanvasMenu: View {
    let model: AppModel

    var body: some View {
        Menu("Desktops") {
            Section("Starters") {
                ForEach(StarterDesktops.all, id: \.name) { starter in
                    Button(starter.name) { WidgetLayoutPanels.switchTo(starter, model: model) }
                        .help(starter.summary)
                }
            }
            if !model.savedDesktops.isEmpty {
                Section("Saved") {
                    ForEach(model.savedDesktops, id: \.self) { name in
                        Button(name) { WidgetLayoutPanels.switchTo(name, model: model) }
                    }
                }
            }
            Divider()
            Button("Save This Desktop…") { WidgetLayoutPanels.saveDesktop(model: model) }
                .disabled(model.widgets.isEmpty)
            if !model.savedDesktops.isEmpty {
                Menu("Delete Desktop") {
                    ForEach(model.savedDesktops, id: \.self) { name in
                        Button(name) { WidgetLayoutPanels.deleteDesktop(name, model: model) }
                    }
                }
            }
        }
        Divider()
        Button("Tidy Up Widgets") { Task { await model.arrangeWidgets() } }
            .disabled(model.widgets.isEmpty)
        Button("Undo Tidy Up") { Task { await model.undoArrangeWidgets() } }
            .disabled(!model.canUndoArrange)
        Divider()
        Toggle("Lock Widget Positions", isOn: Binding(
            get: { model.widgetsLocked },
            set: { model.setWidgetsLocked($0) }
        ))
        Button(model.widgetsHidden ? "Show All Widgets" : "Hide All Widgets") {
            model.setWidgetsHidden(!model.widgetsHidden)
        }
        .disabled(model.widgets.isEmpty)
        Button("Reset Widgets…") { WidgetLayoutPanels.reset(model: model) }
            .disabled(model.widgets.isEmpty)
        #if DEBUG
        // The shelf normally opens when the pointer rests on the notch; this opens it without a pointer.
        Button("Open Notch Shelf") { model.openNotchShelf() }
            .disabled(!model.hasNotch)
        #endif
        Divider()
        Button("Export Widget Layout…") { WidgetLayoutPanels.export(model: model) }
            .disabled(model.widgets.isEmpty)
        Button("Import Widget Layout…") { WidgetLayoutPanels.importLayout(model: model) }
        Button("Restore Previous Widgets…") { WidgetLayoutPanels.restorePrevious(model: model) }
            .disabled(!model.hasPreviousWidgetLayout)
        // A docked widget's tab can be hidden behind windows; this always brings it back.
        let docked = model.widgets.filter { $0.dockedSide != nil }
        if !docked.isEmpty {
            Divider()
            Menu("Docked Widgets") {
                ForEach(docked) { item in
                    Button("Show \(item.definition.name)") { Task { await model.undockWidget(item.id) } }
                }
            }
        }
        // A widget that lets clicks through cannot be right-clicked, so this is where it is turned off.
        let through = model.widgets.filter(\.clicksThrough)
        if !through.isEmpty {
            Divider()
            Menu("Click Through") {
                ForEach(through) { item in
                    Button("Stop for \(item.definition.name)") {
                        Task { await model.setWidgetClicksThrough(item.id, false) }
                    }
                }
            }
        }
    }
}
