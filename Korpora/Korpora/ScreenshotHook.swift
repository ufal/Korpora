#if DEBUG
import Cocoa

/// For the help book's screenshots (scripts/help-screenshots.sh, docs/help.md): what a person would click, taken from
/// launch arguments, so each picture can be made again. Debug builds only; a release has none of it.
///
/// - `-KorporaScreenshotWindowSize 900x600`: the size of a concordance window's content.
/// - `-KorporaScreenshotRow 3`: the line selected (once the table has it) before the action.
/// - `-KorporaScreenshotAction frequenciesTapped:`: sent through the responder chain once a concordance's results and
///   its selected row are back (`ConcordanceViewController.restoreViewState`): `frequenciesTapped:`,
///   `collocationsTapped:`, `sortTapped:`, `attributesTapped:`, `contextTapped:`, `operationsTapped:`, or one of
///   `ConcordanceViewController.performScreenshotAction`'s (`treeWindow`, `arcsWindow`, `textWindow`, `expandArcs`).
/// - `-KorporaScreenshotLaunchAction newDocument:`: sent once the app has launched (no document needed).
/// - `-KorporaScreenshotSettings trees`: opens Settings on that pane at launch.
enum ScreenshotHook {
    private static let defaults = UserDefaults.standard

    /// Settings is what the picture shows: the app opens no empty concordance at launch.
    static var opensSettings: Bool { defaults.string(forKey: "KorporaScreenshotSettings") != nil }

    static func applicationDidLaunch() {
        if let pane = defaults.string(forKey: "KorporaScreenshotSettings").flatMap(SettingsWindowController.Pane.init) {
            SettingsWindowController.shared.show(pane)
        }
        if let action = defaults.string(forKey: "KorporaScreenshotLaunchAction") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                NSApp.sendAction(NSSelectorFromString(action), to: nil, from: nil)
            }
        }
    }

    /// Once per concordance: its results and selection are back.
    @MainActor
    static func concordanceRestored(_ controller: NSViewController, document: NSDocument) {
        guard let window = controller.view.window else { return }
        if let size = defaults.string(forKey: "KorporaScreenshotWindowSize")?.split(separator: "x").compactMap({ Double($0) }),
           size.count == 2 {
            window.setContentSize(NSSize(width: size[0], height: size[1]))
            window.center()
        }
        let row = defaults.object(forKey: "KorporaScreenshotRow") == nil ? nil : defaults.integer(forKey: "KorporaScreenshotRow")
        let action = defaults.string(forKey: "KorporaScreenshotAction")
        // The rows come in after the view state: wait for them (up to 20 s).
        func step(_ tries: Int) {
            let table = tableView(in: controller.view)
            if let row, let table, table.numberOfRows <= row, tries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { step(tries - 1) }
                return
            }
            func select() {
                guard let row, let table, row < table.numberOfRows else { return }
                table.selectRowIndexes([row], byExtendingSelection: false)
                table.scrollRowToVisible(row)
                window.makeFirstResponder(table)
            }
            select()
            // The picture shows the concordance as opened, not "Edited".
            document.updateChangeCount(.changeCleared)
            guard let action else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                window.makeKeyAndOrderFront(nil)
                // Once more: the table may have been reloaded since (the first results are in, then the rest).
                select()
                if let concordance = controller as? ConcordanceViewController, concordance.performScreenshotAction(action) {
                    // Arcs under a line show best without the line's selection over them.
                    if action == "expandArcs" { table?.deselectAll(nil) }
                } else {
                    NSApp.sendAction(NSSelectorFromString(action), to: controller, from: nil)
                }
                // The selection marked the concordance changed: the picture shows it as opened, not "Edited".
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { document.updateChangeCount(.changeCleared) }
            }
        }
        step(80)
    }

    private static func tableView(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for subview in view.subviews { if let table = tableView(in: subview) { return table } }
        return nil
    }
}
#endif
