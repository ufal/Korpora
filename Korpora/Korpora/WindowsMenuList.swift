import Cocoa

/// The Window menu lists windows, not tabs, as Safari's does (docs/windows-and-tabs.md): of a window's tabs only the
/// one in front is listed, under its title. AppKit lists every tab otherwise, since each is a window of its own. The
/// tabs of a window are in its tab bar and in View > Show All Tabs.
@MainActor
final class WindowsMenuList: NSObject, NSMenuDelegate {
    static let shared = WindowsMenuList()

    private var observers: [NSObjectProtocol] = []

    /// Keeps the list up to date from now on: when a tab comes to the front (it becomes main), and when the menu opens.
    func install(in menu: NSMenu) {
        menu.delegate = self
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                // After the change: a closed tab's neighbour comes to the front in the next turn.
                DispatchQueue.main.async { MainActor.assumeIsolated { Self.update() } }
            })
        }
    }

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated { Self.update() }
    }

    static func update() {
        for window in NSApp.windows where window.windowController is ConcordanceWindowController {
            let group = window.tabGroup
            let hidden = (group?.windows.count ?? 1) > 1 && group?.selectedWindow !== window
            if window.isExcludedFromWindowsMenu != hidden {
                window.isExcludedFromWindowsMenu = hidden
            }
        }
    }
}
