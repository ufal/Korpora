import Cocoa

/// Installed as `NSDocumentController.shared` (see `main.swift`). The default
/// `NSDocumentController` behavior already suffices for creating a new
/// `ConcordanceDocument` (it's the only declared document type) - the
/// "ask for a corpus + CQL query first" sheet is triggered from
/// `ConcordanceDocument.makeWindowControllers()` instead, since AppKit's
/// automatic untitled-document-at-launch path calls
/// `openUntitledDocumentAndDisplay(false)` and shows the window itself
/// through a separate path, not through this override.
///
/// CoNLL-U files are declared as a document type so that they can be dropped on the app icon, but they are not
/// documents: they start the corpus import instead (`ConlluDrop`).
final class KorporaDocumentController: NSDocumentController {
    /// Where a new concordance is shown (docs/windows-and-tabs.md).
    enum Placement { case window, tab }

    /// Set by New Window and New Tab for the document they make; `ConcordanceDocument.showWindows()` takes it.
    /// AppKit makes and shows the document inside `newDocument(_:)`, so it is nil again once that returns. nil: the
    /// system's tab preference decides (a document opened from a file, the one AppKit opens at launch).
    private(set) var placement: Placement?

    /// File > New Window (⌘N): a new concordance in a window of its own.
    @objc func newWindow(_ sender: Any?) {
        placement = .window
        newDocument(sender)
        placement = nil
    }

    /// File > New Tab (⌘T), and the tab bar's + button: a new concordance in a tab of the front concordance window,
    /// or in a window if there is none.
    @objc func newTab(_ sender: Any?) {
        placement = .tab
        newDocument(sender)
        placement = nil
    }

    /// A concordance the user asked for (⌘N, File > New): the first-launch cleanup of empty ones leaves it alone.
    override func newDocument(_ sender: Any?) {
        MainActor.assumeIsolated { LaunchRestoration.userRequestedNew = true }
        super.newDocument(sender)
    }

    override func openDocument(
        withContentsOf url: URL, display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void
    ) {
        guard ConlluDrop.isConllu(url) else {
            super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: completionHandler)
            return
        }
        ConlluDrop.add(url)
        completionHandler(nil, false, nil)
    }
}
