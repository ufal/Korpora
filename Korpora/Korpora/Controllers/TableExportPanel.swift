import Cocoa

/// The save panel of File > Export Table… for the windows of results that are a table (frequencies, collocations).
@MainActor
enum TableExportPanel {
    /// Asks where to save, then writes `text(format)` - CSV for a `.csv` name, tab-separated otherwise.
    static func run(in window: NSWindow?, suggestedName: String, text: @escaping (ConcordanceExportFormat) -> String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.nameFieldStringValue = "\(suggestedName).csv"
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let format = TableExporter.format(forPathExtension: url.pathExtension)
            do {
                try text(format).write(to: url, atomically: true, encoding: .utf8)
            } catch {
                if let window { NSAlert(error: error).beginSheetModal(for: window) } else { NSAlert(error: error).runModal() }
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }
}
