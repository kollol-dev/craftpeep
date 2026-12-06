import AppKit
import DesktopLayout
import Domain
import UniformTypeIdentifiers
import WidgetSpec

/// The save and open panels and the confirmation for widget layout files. Called from menus, which may
/// be in the menu bar item's popover with no window of CraftPeep's own in front, so these use AppKit
/// panels rather than SwiftUI's file sheets.
@MainActor
enum WidgetLayoutPanels {
    /// A layout file is JSON with its own extension; the type is made from the extension so no
    /// Info.plist declaration is needed.
    static let contentType = UTType(filenameExtension: WidgetLayoutFile.fileExtension, conformingTo: .json) ?? .json

    static func export(model: AppModel) {
        let data: Data
        do {
            data = try model.widgetLayoutData()
        } catch {
            report("CraftPeep could not save the widget layout.", detail: error.localizedDescription)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [contentType]
        panel.nameFieldStringValue = "CraftPeep Widgets.\(WidgetLayoutFile.fileExtension)"
        panel.message = "Saves each widget's settings, size, look and position. API keys are never included."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await Task.detached { try data.write(to: url, options: .atomic) }.value
            } catch {
                report("CraftPeep could not save the widget layout.", detail: error.localizedDescription)
            }
        }
    }

    static func importLayout(model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [contentType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            let plan: WidgetLayoutFile.ImportPlan
            do {
                let data = try await AppModel.readBounded(url, limit: WidgetLayoutFile.maximumBytes)
                plan = try model.planWidgetImport(data)
            } catch let error as WidgetLayoutFile.ImportError {
                report("CraftPeep could not open the widget layout.", detail: error.message)
                return
            } catch {
                report("CraftPeep could not read that file.", detail: error.localizedDescription)
                return
            }
            guard let replacing = confirm(plan, model: model) else { return }
            do {
                try await model.applyWidgetImport(plan, replacing: replacing)
            } catch {
                report("CraftPeep could not add the widgets.", detail: "Your current widgets are unchanged. \(error.localizedDescription)")
            }
        }
    }

    static func restorePrevious(model: AppModel) {
        let alert = NSAlert()
        alert.messageText = "Restore the previous widgets?"
        alert.informativeText = "The widgets you had before the last import come back. The widgets on the desktop now are kept, so you can switch back the same way."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do {
                try await model.restorePreviousWidgetLayout()
            } catch let error as WidgetLayoutFile.ImportError {
                report("CraftPeep could not restore the previous widgets.", detail: error.message)
            } catch {
                report("CraftPeep could not restore the previous widgets.", detail: error.localizedDescription)
            }
        }
    }

    static func switchTo(_ name: String, model: AppModel) {
        Task {
            do { try await model.switchToDesktop(named: name) } catch { reportSwitch(error) }
        }
    }

    static func switchTo(_ starter: StarterDesktops.Starter, model: AppModel) {
        Task {
            do { try await model.switchToStarter(starter) } catch { reportSwitch(error) }
        }
    }

    private static func reportSwitch(_ error: Error) {
        let detail = (error as? WidgetLayoutFile.ImportError)?.message ?? error.localizedDescription
        report("CraftPeep could not switch desktops.", detail: "Your widgets are unchanged. \(detail)")
    }

    static func reset(model: AppModel) {
        let alert = NSAlert()
        alert.messageText = "Reset all widgets?"
        alert.informativeText = "Every widget comes back onto the main display and is lined up from the top-right corner. Docked and hidden widgets are shown, positions are unlocked and Click Through is turned off. Settings and looks are kept, and Restore Previous Widgets puts everything back as it was."
        alert.addButton(withTitle: "Reset Widgets")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do { try await model.resetWidgets() } catch {
                report("CraftPeep could not reset the widgets.", detail: "Nothing was changed. \(error.localizedDescription)")
            }
        }
    }

    static func saveDesktop(model: AppModel) {
        let alert = NSAlert()
        alert.messageText = "Save this desktop"
        alert.informativeText = "Saves every widget with its settings, look and position under a name, so you can switch back to it in one click. A desktop with the same name is replaced."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue
        Task {
            do {
                if try await model.saveDesktop(named: name) == nil {
                    report("That name cannot be used.", detail: "Use letters, numbers or spaces.")
                }
            } catch {
                report("CraftPeep could not save the desktop.", detail: error.localizedDescription)
            }
        }
    }

    static func deleteDesktop(_ name: String, model: AppModel) {
        let alert = NSAlert()
        alert.messageText = "Delete the desktop “\(name)”?"
        alert.informativeText = "It moves to the Trash. The widgets on your desktop now are not affected."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do { try await model.deleteDesktop(named: name) } catch {
                report("CraftPeep could not delete the desktop.", detail: error.localizedDescription)
            }
        }
    }

    /// Shows what the file would add. Returns true to replace the current widgets, false to add to them,
    /// nil to cancel.
    private static func confirm(_ plan: WidgetLayoutFile.ImportPlan, model: AppModel) -> Bool? {
        let names = plan.instances.map { instance in
            model.gallery.first { $0.id == instance.widgetID }?.name ?? instance.widgetID
        }
        let alert = NSAlert()
        alert.messageText = plan.instances.count == 1 ? "Add 1 widget from this layout?" : "Add \(plan.instances.count) widgets from this layout?"
        var detail = names.joined(separator: ", ") + "."
        if !plan.skipped.isEmpty {
            detail += "\n\nNot available in this version, so left out: " + plan.skipped.joined(separator: ", ") + "."
        }
        if !model.widgets.isEmpty {
            detail += "\n\nReplacing keeps your current widgets, so Restore Previous Widgets can bring them back."
        }
        alert.informativeText = detail
        if model.widgets.isEmpty {
            alert.addButton(withTitle: "Add Widgets")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn ? false : nil
        }
        alert.addButton(withTitle: "Replace My Widgets")
        alert.addButton(withTitle: "Add to My Widgets")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return false
        default: return nil
        }
    }

    private static func report(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
