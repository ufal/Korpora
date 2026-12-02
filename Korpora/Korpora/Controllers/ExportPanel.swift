import Cocoa
import UniformTypeIdentifiers

/// File > Export… (⌘E) in every window of results: concordance, frequencies, collocations. Each implements
/// `exportResults(_:)`, so the one menu item reaches whichever window is key (the responder chain), and is disabled
/// where there is nothing to export. Export writes a copy in another format; Save keeps the concordance document
/// itself (docs/project-plan.md, "Save and Export").
@objc protocol ResultsExporting {
    func exportResults(_ sender: Any?)
}

extension ConcordanceExportFormat: CaseIterable {
    static var allCases: [ConcordanceExportFormat] { [.commaSeparated, .tabSeparated] }

    var title: String {
        switch self {
        case .commaSeparated: "CSV (Comma-Separated)"
        case .tabSeparated: "Tab-Separated Text"
        }
    }

    var contentType: UTType {
        switch self {
        case .commaSeparated: .commaSeparatedText
        case .tabSeparated: .tabSeparatedText
        }
    }

    /// For remembering the last choice.
    var key: String {
        switch self {
        case .commaSeparated: "csv"
        case .tabSeparated: "tsv"
        }
    }
}

/// The save panel of File > Export…: where, and in which format (a Format pop-up that sets the name's extension),
/// plus, for a concordance, whether to include the inline attributes.
@MainActor
enum ExportPanel {
    struct Choice {
        let url: URL
        let format: ConcordanceExportFormat
        let includeInlineAttributes: Bool
    }

    static let formatDefaultsKey = "ExportFormat"

    /// The format chosen last time (CSV the first time).
    static var lastFormat: ConcordanceExportFormat {
        get {
            let key = UserDefaults.standard.string(forKey: formatDefaultsKey)
            return ConcordanceExportFormat.allCases.first { $0.key == key } ?? .commaSeparated
        }
        set { UserDefaults.standard.set(newValue.key, forKey: formatDefaultsKey) }
    }

    /// Asks where to save and in which format, then calls `completion` (not when cancelled).
    /// `inlineAttributes`: the checkbox's first state, or nil for no checkbox.
    static func run(in window: NSWindow?, suggestedName: String, inlineAttributes: Bool? = nil,
                    completion: @escaping (Choice) -> Void) {
        let panel = NSSavePanel()
        let accessory = ExportAccessoryView(panel: panel, format: lastFormat, inlineAttributes: inlineAttributes)
        panel.accessoryView = accessory
        panel.nameFieldStringValue = suggestedName
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            lastFormat = accessory.format
            completion(Choice(url: url, format: accessory.format, includeInlineAttributes: accessory.includeInlineAttributes))
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    /// Asks, then writes `text(format)` in one go (the tables of results are small enough).
    static func run(in window: NSWindow?, suggestedName: String, text: @escaping (ConcordanceExportFormat) -> String) {
        run(in: window, suggestedName: suggestedName) { choice in
            do {
                try text(choice.format).write(to: choice.url, atomically: true, encoding: .utf8)
            } catch {
                if let window { NSAlert(error: error).beginSheetModal(for: window) } else { NSAlert(error: error).runModal() }
            }
        }
    }
}

/// The Format pop-up (and for a concordance the Include Inline Attributes checkbox) under the save panel.
final class ExportAccessoryView: NSView {
    private weak var panel: NSSavePanel?
    let formatPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let inlineCheckbox = NSButton(checkboxWithTitle: "Include Inline Attributes", target: nil, action: nil)

    var format: ConcordanceExportFormat {
        ConcordanceExportFormat.allCases[max(formatPopUp.indexOfSelectedItem, 0)]
    }
    var includeInlineAttributes: Bool { !inlineCheckbox.isHidden && inlineCheckbox.state == .on }

    init(panel: NSSavePanel, format: ConcordanceExportFormat, inlineAttributes: Bool?) {
        self.panel = panel
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: "Format:")
        formatPopUp.addItems(withTitles: ConcordanceExportFormat.allCases.map(\.title))
        formatPopUp.selectItem(at: ConcordanceExportFormat.allCases.firstIndex(of: format) ?? 0)
        formatPopUp.target = self
        formatPopUp.action = #selector(formatChanged(_:))
        inlineCheckbox.state = inlineAttributes == true ? .on : .off
        inlineCheckbox.isHidden = inlineAttributes == nil

        let formatRow = NSStackView(views: [label, formatPopUp])
        formatRow.spacing = 8
        let stack = NSStackView(views: [formatRow, inlineCheckbox])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        panel.allowedContentTypes = [format.contentType]
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The panel changes the name's extension to the format's.
    @objc private func formatChanged(_ sender: Any?) {
        panel?.allowedContentTypes = [format.contentType]
    }
}

extension ConcordanceViewController: ResultsExporting {}
extension FrequencyViewController: ResultsExporting {}
