import Domain

/// The menu bar and the notch shelf hold only a few widgets each.
public enum WidgetSurfaces {
    /// macOS hides menu bar items that do not fit, on a notched Mac behind the notch, so keep the number low.
    public static let menuBarLimit = 4
    /// Three small or medium widgets side by side is as wide as a shelf under the notch can sensibly be.
    public static let notchLimit = 3

    /// Turns off the menu bar and notch for widgets past each limit, keeping the oldest. Returns only the
    /// widgets that changed, so a caller saves just those.
    public static func overLimit(_ instances: [WidgetInstance]) -> [WidgetInstance] {
        let ordered = instances.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        var menuBar = 0, notch = 0
        var changed: [String: WidgetInstance] = [:]
        for instance in ordered {
            var updated = instance
            if instance.inMenuBar {
                menuBar += 1
                if menuBar > menuBarLimit { updated.inMenuBar = false }
            }
            if instance.inNotch {
                notch += 1
                if notch > notchLimit { updated.inNotch = false }
            }
            if updated != instance { changed[updated.id] = updated }
        }
        return ordered.compactMap { changed[$0.id] }
    }

    /// Whether one more widget can be turned on for the menu bar or the notch.
    public static func hasRoom(inMenuBar: Bool, among instances: [WidgetInstance]) -> Bool {
        inMenuBar ? instances.filter(\.inMenuBar).count < menuBarLimit
                  : instances.filter(\.inNotch).count < notchLimit
    }
}
