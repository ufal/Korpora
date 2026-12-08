import Cocoa

/// The places in Korpora's help book the app opens (docs/help.md). Each is an `<a name>` that scripts/build-help.sh
/// puts on its page (`HelpBook.appAnchors` in scripts/help-builder); Help Viewer finds it by name.
enum HelpAnchor: String, CaseIterable {
    case tutorial
    case queryLanguage = "query-language"
    case dependencyQueries = "dependency-queries"
    case queryDialects = "query-dialects"
    case udGuidelines = "ud-guidelines"
    case whatsNew = "whats-new"

    var menuTitle: String {
        switch self {
        case .tutorial: "Tutorial"
        case .queryLanguage: "Query Language"
        case .dependencyQueries: "Dependency Queries"
        case .queryDialects: "Query Dialects (CQP, Manatee, PML-TQ)"
        case .udGuidelines: "Universal Dependencies Guidelines"
        case .whatsNew: "What’s New in Korpora"
        }
    }

    static let bookName = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") as? String

    func open() {
        NSHelpManager.shared.openHelpAnchor(rawValue, inBook: Self.bookName)
    }
}

/// The Help menu: Korpora Help (⌘?), its sections, and a way to report a problem. Set as `NSApp.helpMenu`, so macOS
/// adds its search field, which searches the menus and the help book.
final class HelpMenuController: NSObject {
    static let shared = HelpMenuController()

    /// Sections shown in the menu. The tutorial joins them once the book has it (docs/help.md, step 4).
    private static let items: [HelpAnchor?] = [.queryLanguage, .dependencyQueries, .queryDialects, nil, .udGuidelines, nil, .whatsNew]

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(withTitle: "Korpora Help", action: #selector(NSApplication.showHelp(_:)), keyEquivalent: "?")
        menu.addItem(.separator())
        for anchor in Self.items {
            guard let anchor else { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: anchor.menuTitle, action: #selector(openAnchor(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = anchor.rawValue
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let report = NSMenuItem(title: "Report a Problem…", action: #selector(reportProblem(_:)), keyEquivalent: "")
        report.target = self
        menu.addItem(report)
        return menu
    }

    @objc private func openAnchor(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let anchor = HelpAnchor(rawValue: name) else { return }
        anchor.open()
    }

    @objc private func reportProblem(_ sender: Any?) {
        if let url = URL(string: "https://github.com/ufal/Korpora/issues") { NSWorkspace.shared.open(url) }
    }
}
